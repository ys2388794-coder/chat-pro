import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Zero-Cost WebRTC P2P Service using Google's free public STUN servers
/// and transient Firestore signaling (`signals/{uid}/inbox`).
/// Handles:
///  1. Direct P2P encrypted text/typing/presence (0 Firestore message ops when online).
///  2. Chunked (16 KB) binary transfer for large videos, APKs, ZIPs, PDFs, voice & circular video notes.
///  3. Real-time Screen Sharing via `navigator.mediaDevices.getDisplayMedia`.
class WebRtcP2pService {
  WebRtcP2pService({required FirebaseFirestore firestore}) : _fs = firestore;

  final FirebaseFirestore _fs;
  final _uuid = const Uuid();

  static const _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ]
  };

  static const int _chunkSize = 16 * 1024; // 16 KB chunks for reliable SCTP data channels

  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, RTCDataChannel> _channels = {};
  final Map<String, _IncomingFileBuffer> _incomingFiles = {};

  StreamSubscription<QuerySnapshot>>? _signalSub;

  final _p2pEventController = StreamController<P2pEvent>.broadcast();
  Stream<P2pEvent> get events => _p2pEventController.stream;

  MediaStream? _localScreenStream;
  MediaStream? get localScreenStream => _localScreenStream;

  // ─────────────────────────── SIGNALING LISTENER ───────────────────────────

  void startSignaling(String myUid) {
    stopSignaling();
    _signalSub = _fs
        .collection('signals')
        .doc(myUid)
        .collection('inbox')
        .orderBy('ts')
        .snapshots()
        .listen((snap) async {
      if (snap.docs.isEmpty) return;
      final batch = _fs.batch();

      for (final doc in snap.docs) {
        final data = doc.data();
        final fromUid = data['from'] as String?;
        final kind = data['kind'] as String?;
        final payloadStr = data['payload'] as String?;
        batch.delete(doc.reference);

        if (fromUid == null || kind == null || payloadStr == null) continue;
        try {
          final payload = jsonDecode(payloadStr) as Map<String, dynamic>;
          await _handleSignal(myUid, fromUid, kind, payload);
        } catch (_) {
          // Ignore malformed signal
        }
      }
      await batch.commit();
    });
  }

  Future<void> _sendSignal(String myUid, String toUid, String kind, Map<String, dynamic> payload) async {
    await _fs.collection('signals').doc(toUid).collection('inbox').add({
      'from': myUid,
      'kind': kind,
      'payload': jsonEncode(payload),
      'ts': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _handleSignal(
    String myUid,
    String fromUid,
    String kind,
    Map<String, dynamic> payload,
  ) async {
    switch (kind) {
      case 'offer':
        final pc = await _ensurePeerConnection(myUid, fromUid);
        await pc.setRemoteDescription(
          RTCSessionDescription(payload['sdp'] as String, payload['type'] as String),
        );
        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await _sendSignal(myUid, fromUid, 'answer', {
          'sdp': answer.sdp,
          'type': answer.type,
        });
        break;

      case 'answer':
        final pc = _peers[fromUid];
        if (pc != null) {
          await pc.setRemoteDescription(
            RTCSessionDescription(payload['sdp'] as String, payload['type'] as String),
          );
        }
        break;

      case 'ice':
        final pc = _peers[fromUid];
        if (pc != null) {
          await pc.addCandidate(
            RTCIceCandidate(
              payload['candidate'] as String?,
              payload['sdpMid'] as String?,
              payload['sdpMLineIndex'] as int?,
            ),
          );
        }
        break;

      case 'bye':
        await closePeer(fromUid);
        break;
    }
  }

  Future<RTCPeerConnection> _ensurePeerConnection(String myUid, String peerUid) async {
    if (_peers.containsKey(peerUid)) return _peers[peerUid]!;

    final pc = await createPeerConnection(_iceServers);
    _peers[peerUid] = pc;

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null) {
        _sendSignal(myUid, peerUid, 'ice', {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        });
      }
    };

    pc.onDataChannel = (channel) {
      _attachDataChannel(peerUid, channel);
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _p2pEventController.add(
          P2pScreenStreamEvent(peerUid: peerUid, stream: event.streams.first),
        );
      }
    };

    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _channels.remove(peerUid);
        _p2pEventController.add(P2pConnectionEvent(peerUid: peerUid, connected: false));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _p2pEventController.add(P2pConnectionEvent(peerUid: peerUid, connected: true));
      }
    };

    return pc;
  }

  void _attachDataChannel(String peerUid, RTCDataChannel channel) {
    _channels[peerUid] = channel;
    channel.onDataChannelState = (state) {
      final isOpen = state == RTCDataChannelState.RTCDataChannelOpen;
      _p2pEventController.add(P2pConnectionEvent(peerUid: peerUid, connected: isOpen));
    };

    channel.onMessage = (RTCDataChannelMessage msg) async {
      if (msg.isBinary) {
        await _handleBinaryChunk(peerUid, msg.binary);
      } else {
        await _handleControlJson(peerUid, msg.text);
      }
    };
  }

  /// Initiates a P2P connection and data channel with [peerUid].
  Future<bool> connectToPeer(String myUid, String peerUid) async {
    if (_channels[peerUid]?.state == RTCDataChannelState.RTCDataChannelOpen) {
      return true;
    }
    final pc = await _ensurePeerConnection(myUid, peerUid);
    final dc = await pc.createDataChannel('chatpro-data', RTCDataChannelInit()..ordered = true);
    _attachDataChannel(peerUid, dc);

    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _sendSignal(myUid, peerUid, 'offer', {
      'sdp': offer.sdp,
      'type': offer.type,
    });
    return true;
  }

  bool isPeerConnected(String peerUid) =>
      _channels[peerUid]?.state == RTCDataChannelState.RTCDataChannelOpen;

  // ─────────────────────────── P2P CONTROL & FILE CHUNKING ───────────────────────────

  Future<void> sendControlPacket(String peerUid, Map<String, dynamic> packet) async {
    final ch = _channels[peerUid];
    if (ch == null || ch.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('Peer $peerUid not connected via WebRTC.');
    }
    await ch.send(RTCDataChannelMessage(jsonEncode(packet)));
  }

  /// Streams any file (APK, ZIP, PDF, long MP4 video, voice note) in 16 KB chunks over WebRTC.
  Future<String> sendFileOverP2p({
    required String myUid,
    required String peerUid,
    required File file,
    required String mediaType, // file | video | image | voice | video_note
    int maxViews = 0,
    void Function(double progress)? onProgress,
  }) async {
    await connectToPeer(myUid, peerUid);
    final ch = _channels[peerUid];
    if (ch == null || ch.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('WebRTC channel not open yet. Wait for peer connection.');
    }

    final transferId = _uuid.v4();
    final totalBytes = await file.length();
    final fileName = p.basename(file.path);

    await sendControlPacket(peerUid, {
      'kind': 'file_header',
      'transferId': transferId,
      'fileName': fileName,
      'totalBytes': totalBytes,
      'mediaType': mediaType,
      'maxViews': maxViews,
    });

    final raf = await file.open();
    var sentBytes = 0;
    try {
      while (sentBytes < totalBytes) {
        final remaining = totalBytes - sentBytes;
        final readLen = remaining < _chunkSize ? remaining : _chunkSize;
        final chunk = await raf.read(readLen);
        await ch.send(RTCDataChannelMessage.fromBinary(Uint8List.fromList(chunk)));
        sentBytes += chunk.length;
        onProgress?.call(sentBytes / totalBytes);
        // Yield briefly every 256 KB to prevent SCTP buffer saturation on low-end devices
        if (sentBytes % (256 * 1024) == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
    } finally {
      await raf.close();
    }

    await sendControlPacket(peerUid, {
      'kind': 'file_complete',
      'transferId': transferId,
    });

    return transferId;
  }

  Future<void> _handleControlJson(String peerUid, String raw) async {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final kind = map['kind'] as String?;

    if (kind == 'file_header') {
      final dir = await getApplicationDocumentsDirectory();
      final mediaDir = Directory(p.join(dir.path, 'received_media'));
      if (!await mediaDir.exists()) await mediaDir.create(recursive: true);

      final transferId = map['transferId'] as String;
      final safeName = '${transferId}_${p.basename(map['fileName'] as String? ?? 'file.bin')}';
      final outFile = File(p.join(mediaDir.path, safeName));
      final sink = outFile.openWrite();

      _incomingFiles[peerUid] = _IncomingFileBuffer(
        transferId: transferId,
        file: outFile,
        sink: sink,
        totalBytes: map['totalBytes'] as int? ?? 0,
        mediaType: map['mediaType'] as String? ?? 'file',
        maxViews: map['maxViews'] as int? ?? 0,
      );
    } else if (kind == 'file_complete') {
      final buf = _incomingFiles.remove(peerUid);
      if (buf != null) {
        await buf.sink.flush();
        await buf.sink.close();
        _p2pEventController.add(
          P2pFileReceivedEvent(
            peerUid: peerUid,
            transferId: buf.transferId,
            filePath: buf.file.path,
            fileName: p.basename(buf.file.path),
            mediaType: buf.mediaType,
            maxViews: buf.maxViews,
          ),
        );
      }
    } else if (kind == 'typing') {
      _p2pEventController.add(
        P2pTypingEvent(peerUid: peerUid, isTyping: map['isTyping'] as bool? ?? false),
      );
    } else if (kind == 'direct_message') {
      _p2pEventController.add(
        P2pDirectMessageEvent(peerUid: peerUid, payload: map),
      );
    }
  }

  Future<void> _handleBinaryChunk(String peerUid, Uint8List bytes) async {
    final buf = _incomingFiles[peerUid];
    if (buf == null) return;
    buf.sink.add(bytes);
    buf.receivedBytes += bytes.length;
    if (buf.totalBytes > 0) {
      _p2pEventController.add(
        P2pTransferProgressEvent(
          peerUid: peerUid,
          transferId: buf.transferId,
          progress: (buf.receivedBytes / buf.totalBytes).clamp(0.0, 1.0),
        ),
      );
    }
  }

  // ─────────────────────────── REAL-TIME SCREEN SHARING ───────────────────────────

  Future<MediaStream> startScreenShare(String myUid, String peerUid) async {
    final pc = await _ensurePeerConnection(myUid, peerUid);
    final stream = await navigator.mediaDevices.getDisplayMedia({
      'video': true,
      'audio': false,
    });
    _localScreenStream = stream;
    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _sendSignal(myUid, peerUid, 'offer', {
      'sdp': offer.sdp,
      'type': offer.type,
    });
    return stream;
  }

  Future<void> stopScreenShare(String myUid, String peerUid) async {
    if (_localScreenStream != null) {
      for (final track in _localScreenStream!.getTracks()) {
        await track.stop();
      }
      await _localScreenStream!.dispose();
      _localScreenStream = null;
    }
    await _sendSignal(myUid, peerUid, 'bye', {});
  }

  Future<void> closePeer(String peerUid) async {
    await _channels.remove(peerUid)?.close();
    await _peers.remove(peerUid)?.close();
  }

  void stopSignaling() {
    _signalSub?.cancel();
    _signalSub = null;
  }

  Future<void> dispose() async {
    stopSignaling();
    for (final ch in _channels.values) {
      await ch.close();
    }
    for (final pc in _peers.values) {
      await pc.close();
    }
    _channels.clear();
    _peers.clear();
    await _p2pEventController.close();
  }
}

class _IncomingFileBuffer {
  _IncomingFileBuffer({
    required this.transferId,
    required this.file,
    required this.sink,
    required this.totalBytes,
    required this.mediaType,
    required this.maxViews,
  });

  final String transferId;
  final File file;
  final IOSink sink;
  final int totalBytes;
  final String mediaType;
  final int maxViews;
  int receivedBytes = 0;
}

sealed class P2pEvent {
  const P2pEvent({required this.peerUid});
  final String peerUid;
}

class P2pConnectionEvent extends P2pEvent {
  const P2pConnectionEvent({required super.peerUid, required this.connected});
  final bool connected;
}

class P2pTypingEvent extends P2pEvent {
  const P2pTypingEvent({required super.peerUid, required this.isTyping});
  final bool isTyping;
}

class P2pDirectMessageEvent extends P2pEvent {
  const P2pDirectMessageEvent({required super.peerUid, required this.payload});
  final Map<String, dynamic> payload;
}

class P2pTransferProgressEvent extends P2pEvent {
  const P2pTransferProgressEvent({
    required super.peerUid,
    required this.transferId,
    required this.progress,
  });
  final String transferId;
  final double progress;
}

class P2pFileReceivedEvent extends P2pEvent {
  const P2pFileReceivedEvent({
    required super.peerUid,
    required this.transferId,
    required this.filePath,
    required this.fileName,
    required this.mediaType,
    required this.maxViews,
  });
  final String transferId;
  final String filePath;
  final String fileName;
  final String mediaType;
  final int maxViews;
}

class P2pScreenStreamEvent extends P2pEvent {
  const P2pScreenStreamEvent({required super.peerUid, required this.stream});
  final MediaStream stream;
}

final webRtcP2pServiceProvider = Provider<WebRtcP2pService>((ref) {
  final service = WebRtcP2pService(firestore: FirebaseFirestore.instance);
  ref.onDispose(service.dispose);
  return service;
});
