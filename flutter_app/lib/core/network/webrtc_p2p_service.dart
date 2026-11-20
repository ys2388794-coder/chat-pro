import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../supabase/supabase_service.dart';

/// WebRTC P2P service using public STUN servers and Supabase signaling
/// (`call_signals` rows delivered over Supabase Realtime).
class WebRtcP2pService {
  WebRtcP2pService({required SupabaseService supabase}) : _supabase = supabase;

  final SupabaseService _supabase;
  final _uuid = const Uuid();

  static const _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ]
  };

  static const int _chunkSize = 16 * 1024;

  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, RTCDataChannel> _channels = {};
  final Map<String, _IncomingFileBuffer> _incomingFiles = {};

  RealtimeChannel? _signalChannel;

  final _p2pEventController = StreamController<P2pEvent>.broadcast();
  Stream<P2pEvent> get events => _p2pEventController.stream;

  MediaStream? _localScreenStream;
  MediaStream? get localScreenStream => _localScreenStream;

  final Map<String, MediaStream> _localCallStreams = {};
  final Map<String, Map<String, dynamic>> _pendingCallOffers = {};
  final Map<String, bool> _pendingCallVideo = {};

  MediaStream? localCallStream(String peerUid) => _localCallStreams[peerUid];

  void startSignaling(String myUid) {
    stopSignaling();
    unawaited(_startSignaling(myUid));
  }

  Future<void> _startSignaling(String myUid) async {
    try {
      await _supabase.ensureInitialized();
      final client = _supabase.client;

      final backlog = await client
          .from('call_signals')
          .select()
          .eq('to_id', myUid)
          .order('created_at')
          .limit(100);
      for (final row in backlog as List<dynamic>) {
        await _processSignalRecord(myUid, Map<String, dynamic>.from(row as Map));
      }

      _signalChannel = client.channel('call-signals-$myUid')
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'call_signals',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'to_id',
            value: myUid,
          ),
          callback: (payload) {
            unawaited(_processSignalRecord(myUid, payload.newRecord));
          },
        )
        ..subscribe();
    } catch (error) {
      debugPrint('Call signaling unavailable: $error');
    }
  }

  Future<void> _processSignalRecord(String myUid, Map<String, dynamic> data) async {
    final recordId = data['id'] as String?;
    final fromUid = data['from_id'] as String?;
    final kind = data['kind'] as String?;
    final payloadStr = data['payload'] as String?;
    if (recordId != null && _supabase.isReady) {
      try {
        await _supabase.client.from('call_signals').delete().eq('id', recordId);
      } catch (_) {}
    }
    if (fromUid == null || kind == null || payloadStr == null) return;
    try {
      final payload = jsonDecode(payloadStr) as Map<String, dynamic>;
      await _handleSignal(myUid, fromUid, kind, payload);
    } catch (_) {
      // Ignore malformed signals.
    }
  }

  Future<void> _sendSignal(
    String myUid,
    String toUid,
    String kind,
    Map<String, dynamic> payload,
  ) async {
    await _supabase.ensureInitialized();
    await _supabase.client.from('call_signals').insert({
      'from_id': myUid,
      'to_id': toUid,
      'kind': kind,
      'payload': jsonEncode(payload),
    });
    // Ring the callee's device even when the app is closed (OneSignal).
    if (kind == 'offer' && payload['call'] == true) {
      unawaited(_supabase.notifyPeerPush(
        peerUid: toUid,
        kind: 'call',
        senderId: myUid,
        callType: payload['video'] == true ? 'video' : 'voice',
      ));
    }
  }

  Future<void> _handleSignal(
    String myUid,
    String fromUid,
    String kind,
    Map<String, dynamic> payload,
  ) async {
    switch (kind) {
      case 'offer':
        if (payload['call'] == true) {
          // Real voice/video call: ring first; the CallScreen answers.
          _pendingCallOffers[fromUid] = payload;
          _pendingCallVideo[fromUid] = payload['video'] == true;
          _p2pEventController.add(
            P2pIncomingCallEvent(peerUid: fromUid, video: payload['video'] == true),
          );
          return;
        }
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

    pc.onDataChannel = (channel) => _attachDataChannel(peerUid, channel);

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

  Future<bool> connectToPeer(String myUid, String peerUid) async {
    if (_channels[peerUid]?.state == RTCDataChannelState.RTCDataChannelOpen) return true;

    final pc = await _ensurePeerConnection(myUid, peerUid);
    final dc = await pc.createDataChannel(
      'chatpro-data',
      RTCDataChannelInit()..ordered = true,
    );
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

  Future<void> sendControlPacket(String peerUid, Map<String, dynamic> packet) async {
    final channel = _channels[peerUid];
    if (channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('Peer $peerUid not connected via WebRTC.');
    }
    await channel.send(RTCDataChannelMessage(jsonEncode(packet)));
  }

  Future<String> sendFileOverP2p({
    required String myUid,
    required String peerUid,
    required File file,
    required String mediaType,
    int maxViews = 0,
    void Function(double progress)? onProgress,
  }) async {
    await connectToPeer(myUid, peerUid);
    final channel = _channels[peerUid];
    if (channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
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
        final readLength = remaining < _chunkSize ? remaining : _chunkSize;
        final chunk = await raf.read(readLength);
        await channel.send(
          RTCDataChannelMessage.fromBinary(Uint8List.fromList(chunk)),
        );
        sentBytes += chunk.length;
        onProgress?.call(sentBytes / totalBytes);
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
      final buffer = _incomingFiles.remove(peerUid);
      if (buffer != null) {
        await buffer.sink.flush();
        await buffer.sink.close();
        _p2pEventController.add(
          P2pFileReceivedEvent(
            peerUid: peerUid,
            transferId: buffer.transferId,
            filePath: buffer.file.path,
            fileName: p.basename(buffer.file.path),
            mediaType: buffer.mediaType,
            maxViews: buffer.maxViews,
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
    final buffer = _incomingFiles[peerUid];
    if (buffer == null) return;

    buffer.sink.add(bytes);
    buffer.receivedBytes += bytes.length;
    if (buffer.totalBytes > 0) {
      _p2pEventController.add(
        P2pTransferProgressEvent(
          peerUid: peerUid,
          transferId: buffer.transferId,
          progress: (buffer.receivedBytes / buffer.totalBytes).clamp(0.0, 1.0),
        ),
      );
    }
  }

  /// Starts an outgoing voice/video call: captures local media, adds the
  /// tracks to the peer connection and sends a 'call' offer over
  /// `call_signals`. The remote stream arrives as [P2pScreenStreamEvent].
  Future<MediaStream> startMediaCall(
    String myUid,
    String peerUid, {
    required bool video,
  }) async {
    final pc = await _ensurePeerConnection(myUid, peerUid);
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
            }
          : false,
    });
    _localCallStreams[peerUid] = stream;
    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await _sendSignal(myUid, peerUid, 'offer', {
      'sdp': offer.sdp,
      'type': offer.type,
      'call': true,
      'video': video,
    });
    return stream;
  }

  /// Answers a pending incoming call offer (see [P2pIncomingCallEvent]).
  Future<MediaStream> answerMediaCall(
    String myUid,
    String peerUid, {
    required bool video,
  }) async {
    final payload = _pendingCallOffers.remove(peerUid);
    if (payload == null) throw StateError('No pending call offer from $peerUid');
    final pc = await _ensurePeerConnection(myUid, peerUid);
    await pc.setRemoteDescription(
      RTCSessionDescription(payload['sdp'] as String, payload['type'] as String),
    );
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
            }
          : false,
    });
    _localCallStreams[peerUid] = stream;
    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await _sendSignal(myUid, peerUid, 'answer', {
      'sdp': answer.sdp,
      'type': answer.type,
    });
    return stream;
  }

  bool hasPendingCall(String peerUid) => _pendingCallOffers.containsKey(peerUid);
  bool pendingCallVideo(String peerUid) => _pendingCallVideo[peerUid] ?? false;

  /// Mute/unmute the local microphone for an active call.
  void setMicrophoneEnabled(String peerUid, bool enabled) {
    final stream = _localCallStreams[peerUid];
    if (stream == null) return;
    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
  }

  /// Switches between front/back cameras during a video call.
  Future<void> switchCamera(String peerUid) async {
    final stream = _localCallStreams[peerUid];
    if (stream == null) return;
    for (final track in stream.getVideoTracks()) {
      await Helper.switchCamera(track);
    }
  }

  /// Ends a media call: stops local tracks, signals 'bye', closes the peer.
  Future<void> endMediaCall(String myUid, String peerUid) async {
    final stream = _localCallStreams.remove(peerUid);
    if (stream != null) {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    }
    _pendingCallOffers.remove(peerUid);
    try {
      await _sendSignal(myUid, peerUid, 'bye', {});
    } catch (_) {}
    await closePeer(peerUid);
  }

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
    // Renegotiate without the screen tracks (the call itself continues).
    final pc = _peers[peerUid];
    if (pc != null) {
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _sendSignal(myUid, peerUid, 'offer', {
        'sdp': offer.sdp,
        'type': offer.type,
        'call': true,
        'video': true,
      });
    }
  }

  Future<void> closePeer(String peerUid) async {
    await _channels.remove(peerUid)?.close();
    await _peers.remove(peerUid)?.close();
  }

  void stopSignaling() {
    final channel = _signalChannel;
    _signalChannel = null;
    if (channel != null && _supabase.isReady) {
      unawaited(_supabase.client.removeChannel(channel));
    }
  }

  Future<void> dispose() async {
    stopSignaling();
    for (final channel in _channels.values) {
      await channel.close();
    }
    for (final peer in _peers.values) {
      await peer.close();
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

class P2pIncomingCallEvent extends P2pEvent {
  const P2pIncomingCallEvent({required super.peerUid, required this.video});
  final bool video;
}

final webRtcP2pServiceProvider = Provider<WebRtcP2pService>((ref) {
  final service = WebRtcP2pService(supabase: ref.watch(supabaseServiceProvider));
  ref.onDispose(service.dispose);
  return service;
});
