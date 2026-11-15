import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';

/// Coordinates local SQLite persistence, E2EE Firestore relay, WebRTC P2P binary transfers,
/// chat streaks, scheduled message queue processing, and live location sharing.
class ChatService {
  ChatService({
    required AppDatabase db,
    required RelayRepository relay,
    required WebRtcP2pService p2p,
  })  : _db = db,
        _relay = relay,
        _p2p = p2p {
    _p2pSub = _p2p.events.listen(_handleP2pEvent);
    _schedulerTimer = Timer.periodic(const Duration(seconds: 15), (_) => processDueScheduledMessages());
  }

  final AppDatabase _db;
  final RelayRepository _relay;
  final WebRtcP2pService _p2p;
  final _uuid = const Uuid();

  StreamSubscription<P2pEvent>? _p2pSub;
  Timer? _schedulerTimer;

  // ─────────────────────────── @MENTIONS PARSER ───────────────────────────

  List<String> extractMentions(String text) {
    final matches = RegExp(r'@([a-z0-9_.]{3,24})', caseSensitive: false).allMatches(text);
    return matches.map((m) => m.group(1)!.toLowerCase()).toSet().toList();
  }

  // ─────────────────────────── SEND TEXT / STICKER / GIF / LOCATION ───────────────────────────

  Future<void> sendTextMessage({
    required String myUid,
    required String myName,
    required String peerUid,
    required String body,
    String msgType = 'text',
    String? replyToId,
    Map<String, dynamic> meta = const {},
  }) async {
    final clean = body.trim();
    if (clean.isEmpty) return;

    final peer = await _db.contactsDao.getContact(myUid, peerUid);
    if (peer != null && peer.isBlocked) {
      throw StateError('Unblock this user before sending messages.');
    }

    final msgId = _uuid.v4();
    final now = DateTime.now();
    final mentions = extractMentions(clean);

    await _db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(msgId),
        ownerUid: Value(myUid),
        conversationId: Value(peerUid),
        senderUid: Value(myUid),
        senderName: Value(myName),
        type: Value(msgType),
        body: Value(clean),
        metadataJson: Value(jsonEncode(meta)),
        replyToId: Value(replyToId),
        mentionsJson: Value(jsonEncode(mentions)),
        deliveryStatus: const Value('pending'),
        createdAt: Value(now),
      ),
    );

    await _updateConversationSummary(
      myUid: myUid,
      peerUid: peerUid,
      peerTitle: peer?.privateNickname ?? peer?.displayName ?? 'Chat',
      peerAvatar: peer?.avatar ?? '🦊',
      preview: msgType == 'location' ? '📍 Live Location' : clean,
      timestamp: now,
    );

    await _db.contactsDao.recordDailyActivity(myUid, peerUid, now);

    // Prefer 0-cost WebRTC P2P data channel if peer is currently connected
    if (_p2p.isPeerConnected(peerUid)) {
      await _p2p.sendControlPacket(peerUid, {
        'kind': 'direct_message',
        'id': msgId,
        'msgType': msgType,
        'body': clean,
        'replyToId': replyToId,
        'mentions': mentions,
        'meta': meta,
      });
      await _markMessageSent(myUid, msgId);
      return;
    }

    // Fallback to transient E2EE Firestore relay
    final peerKey = peer?.identityKey ??
        (await _relay.fetchAndCachePeerProfile(myUid, peerUid))?['identityKey'] as String? ??
        '';
    if (peerKey.isEmpty) {
      throw StateError('Recipient encryption key unavailable.');
    }

    await _relay.sendEncryptedRelayMessage(
      myUid: myUid,
      peerUid: peerUid,
      peerPublicKey: peerKey,
      relayType: msgType == 'sticker' ? 'sticker' : 'text',
      customMessageId: msgId,
      payload: {
        'msgType': msgType,
        'body': clean,
        'replyToId': replyToId,
        'mentions': mentions,
        'meta': meta,
      },
    );

    await _markMessageSent(myUid, msgId);
  }

  // ─────────────────────────── SEND MEDIA / VOICE / VIDEO NOTE / FILES ───────────────────────────

  Future<void> sendMediaOrFile({
    required String myUid,
    required String myName,
    required String peerUid,
    required File sourceFile,
    required String mediaType, // voice | video_note | image | video | file
    int maxViews = 0,
    int? durationMs,
    void Function(double progress)? onProgress,
  }) async {
    final peer = await _db.contactsDao.getContact(myUid, peerUid);
    if (peer != null && peer.isBlocked) {
      throw StateError('Unblock this user before sending files.');
    }

    // Copy file into app's local vault so it persists reliably
    final docsDir = await getApplicationDocumentsDirectory();
    final vaultDir = Directory(p.join(docsDir.path, 'sent_media'));
    if (!await vaultDir.exists()) await vaultDir.create(recursive: true);

    final msgId = _uuid.v4();
    final fileName = p.basename(sourceFile.path);
    final savedFile = await sourceFile.copy(p.join(vaultDir.path, '${msgId}_$fileName'));
    final fileSize = await savedFile.length();
    final now = DateTime.now();

    await _db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(msgId),
        ownerUid: Value(myUid),
        conversationId: Value(peerUid),
        senderUid: Value(myUid),
        senderName: Value(myName),
        type: Value(mediaType),
        body: Value(fileName),
        localFilePath: Value(savedFile.path),
        fileName: Value(fileName),
        fileSizeBytes: Value(fileSize),
        durationMs: Value(durationMs),
        maxViews: Value(maxViews),
        deliveryStatus: const Value('pending'),
        createdAt: Value(now),
      ),
    );

    await _updateConversationSummary(
      myUid: myUid,
      peerUid: peerUid,
      peerTitle: peer?.privateNickname ?? peer?.displayName ?? 'Chat',
      peerAvatar: peer?.avatar ?? '🦊',
      preview: _mediaPreviewLabel(mediaType, fileName),
      timestamp: now,
    );

    await _db.contactsDao.recordDailyActivity(myUid, peerUid, now);

    // Attempt WebRTC P2P binary transfer; if peer offline, send 1 KB E2EE file_offer via relay
    try {
      await _p2p.sendFileOverP2p(
        myUid: myUid,
        peerUid: peerUid,
        file: savedFile,
        mediaType: mediaType,
        maxViews: maxViews,
        onProgress: onProgress,
      );
      await _markMessageSent(myUid, msgId);
    } catch (_) {
      final peerKey = peer?.identityKey ??
          (await _relay.fetchAndCachePeerProfile(myUid, peerUid))?['identityKey'] as String? ??
          '';
      if (peerKey.isNotEmpty) {
        await _relay.sendEncryptedRelayMessage(
          myUid: myUid,
          peerUid: peerUid,
          peerPublicKey: peerKey,
          relayType: 'file_offer',
          customMessageId: msgId,
          payload: {
            'msgType': mediaType,
            'body': '📎 $fileName (${(fileSize / 1024).toStringAsFixed(1)} KB) — Open chat together to transfer P2P',
            'fileName': fileName,
            'fileSizeBytes': fileSize,
            'durationMs': durationMs,
            'maxViews': maxViews,
          },
        );
      }
    }
  }

  // ─────────────────────────── LIVE LOCATION ───────────────────────────

  Future<void> sendCurrentLocation({
    required String myUid,
    required String myName,
    required String peerUid,
    int liveMinutes = 15,
  }) async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw StateError('Location permission is required to share live location.');
    }

    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    final expiresAt = DateTime.now().add(Duration(minutes: liveMinutes)).toIso8601String();

    await sendTextMessage(
      myUid: myUid,
      myName: myName,
      peerUid: peerUid,
      msgType: 'location',
      body: 'Live Location (${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)})',
      meta: {
        'lat': pos.latitude,
        'lng': pos.longitude,
        'accuracy': pos.accuracy,
        'liveMinutes': liveMinutes,
        'expiresAt': expiresAt,
      },
    );
  }

  // ─────────────────────────── SCHEDULED MESSAGES ───────────────────────────

  Future<void> scheduleMessage({
    required String myUid,
    required String peerUid,
    required String body,
    required DateTime scheduledFor,
  }) async {
    await _db.messagesDao.enqueueScheduled(
      ScheduledMessagesCompanion(
        id: Value(_uuid.v4()),
        ownerUid: Value(myUid),
        conversationId: Value(peerUid),
        recipientUid: Value(peerUid),
        type: const Value('text'),
        body: Value(body.trim()),
        scheduledFor: Value(scheduledFor),
        status: const Value('queued'),
      ),
    );
  }

  Future<void> processDueScheduledMessages() async {
    final active = await _db.accountsDao.getActiveAccount();
    if (active == null) return;

    final dueList = await _db.messagesDao.getDueScheduled(active.uid);
    for (final item in dueList) {
      try {
        await sendTextMessage(
          myUid: active.uid,
          myName: active.displayName,
          peerUid: item.recipientUid,
          body: item.body,
        );
        await _db.messagesDao.markScheduledStatus(item.id, 'sent');
      } catch (_) {
        await _db.messagesDao.markScheduledStatus(item.id, 'failed');
      }
    }
  }

  // ─────────────────────────── INCOMING P2P EVENTS ───────────────────────────

  Future<void> _handleP2pEvent(P2pEvent event) async {
    final active = await _db.accountsDao.getActiveAccount();
    if (active == null) return;
    final myUid = active.uid;

    if (event is P2pDirectMessageEvent) {
      final p = event.payload;
      final peer = await _db.contactsDao.getContact(myUid, event.peerUid);
      final now = DateTime.now();
      final msgId = p['id'] as String? ?? _uuid.v4();
      final msgType = p['msgType'] as String? ?? 'text';
      final body = p['body'] as String? ?? '';

      await _db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(msgId),
          ownerUid: Value(myUid),
          conversationId: Value(event.peerUid),
          senderUid: Value(event.peerUid),
          senderName: Value(peer?.displayName ?? 'Peer'),
          type: Value(msgType),
          body: Value(body),
          metadataJson: Value(jsonEncode(p['meta'] ?? {})),
          replyToId: Value(p['replyToId'] as String?),
          mentionsJson: Value(jsonEncode(p['mentions'] ?? [])),
          deliveryStatus: const Value('delivered'),
          createdAt: Value(now),
        ),
      );

      await _updateConversationSummary(
        myUid: myUid,
        peerUid: event.peerUid,
        peerTitle: peer?.privateNickname ?? peer?.displayName ?? 'Peer',
        peerAvatar: peer?.avatar ?? '🦊',
        preview: body,
        timestamp: now,
        incrementUnread: true,
      );
      await _db.contactsDao.recordDailyActivity(myUid, event.peerUid, now);
    } else if (event is P2pFileReceivedEvent) {
      final peer = await _db.contactsDao.getContact(myUid, event.peerUid);
      final now = DateTime.now();
      final file = File(event.filePath);
      final size = await file.exists() ? await file.length() : 0;

      await _db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(event.transferId),
          ownerUid: Value(myUid),
          conversationId: Value(event.peerUid),
          senderUid: Value(event.peerUid),
          senderName: Value(peer?.displayName ?? 'Peer'),
          type: Value(event.mediaType),
          body: Value(event.fileName),
          localFilePath: Value(event.filePath),
          fileName: Value(event.fileName),
          fileSizeBytes: Value(size),
          maxViews: Value(event.maxViews),
          deliveryStatus: const Value('delivered'),
          createdAt: Value(now),
        ),
      );

      await _updateConversationSummary(
        myUid: myUid,
        peerUid: event.peerUid,
        peerTitle: peer?.privateNickname ?? peer?.displayName ?? 'Peer',
        peerAvatar: peer?.avatar ?? '🦊',
        preview: _mediaPreviewLabel(event.mediaType, event.fileName),
        timestamp: now,
        incrementUnread: true,
      );
      await _db.contactsDao.recordDailyActivity(myUid, event.peerUid, now);
    }
  }

  Future<void> _updateConversationSummary({
    required String myUid,
    required String peerUid,
    required String peerTitle,
    required String peerAvatar,
    required String preview,
    required DateTime timestamp,
    bool incrementUnread = false,
  }) async {
    final existing = await _db.chatsDao.getConversation(myUid, peerUid);
    await _db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(peerUid),
        ownerUid: Value(myUid),
        kind: const Value('direct'),
        title: Value(peerTitle),
        avatar: Value(peerAvatar),
        lastMessagePreview: Value(preview),
        lastMessageAt: Value(timestamp),
        unreadCount: Value(incrementUnread ? (existing?.unreadCount ?? 0) + 1 : (existing?.unreadCount ?? 0)),
        isPinned: Value(existing?.isPinned ?? false),
        isLocked: Value(existing?.isLocked ?? false),
      ),
    );
  }

  Future<void> _markMessageSent(String myUid, String msgId) async {
    await (_db.update(_db.messages)
          ..where((t) => t.ownerUid.equals(myUid) & t.id.equals(msgId)))
        .write(const MessagesCompanion(deliveryStatus: Value('sent')));
  }

  String _mediaPreviewLabel(String type, String fileName) {
    switch (type) {
      case 'voice':
        return '🎤 Voice message';
      case 'video_note':
        return '🎥 Circular video note';
      case 'image':
        return '📷 Photo';
      case 'video':
        return '🎬 Video';
      default:
        return '📎 $fileName';
    }
  }

  void dispose() {
    _p2pSub?.cancel();
    _schedulerTimer?.cancel();
  }
}

final chatServiceProvider = Provider<ChatService>((ref) {
  final service = ChatService(
    db: ref.watch(appDatabaseProvider),
    relay: ref.watch(relayRepositoryProvider),
    p2p: ref.watch(webRtcP2pServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});
