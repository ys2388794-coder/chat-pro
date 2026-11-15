import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../crypto/e2ee_service.dart';
import '../db/app_database.dart';

/// Zero-Cost Firestore Temporary Relay & Metadata Repository.
/// - Messages live in local SQLite; Firestore `relay/{uid}/inbox` is strictly a transient
///   delivery queue deleted immediately upon recipient acknowledgement.
/// - Tracks daily Firestore operations to enforce Spark Plan free-tier safety (80% soft guard).
class RelayRepository {
  RelayRepository({
    required FirebaseFirestore firestore,
    required AppDatabase db,
    required E2eeService e2ee,
  })  : _fs = firestore,
        _db = db,
        _e2ee = e2ee;

  final FirebaseFirestore _fs;
  final AppDatabase _db;
  final E2eeService _e2ee;
  final _uuid = const Uuid();

  StreamSubscription<QuerySnapshot>>? _inboxSub;
  static const int _dailyWriteSoftCap = 16000; // 80% of 20,000 Spark daily writes

  // ─────────────────────────── QUOTA GUARD ───────────────────────────

  Future<void> _recordOp(String kind, [int count = 1]) async {
    final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final key = 'fs_ops_${kind}_$day';
    final current = int.tryParse(await _db.settingsDao.getString(key) ?? '0') ?? 0;
    await _db.settingsDao.setString(key, '${current + count}');
  }

  Future> getTodayQuotaUsage() async {
    final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final reads = int.tryParse(await _db.settingsDao.getString('fs_ops_read_$day') ?? '0') ?? 0;
    final writes = int.tryParse(await _db.settingsDao.getString('fs_ops_write_$day') ?? '0') ?? 0;
    final deletes = int.tryParse(await _db.settingsDao.getString('fs_ops_delete_$day') ?? '0') ?? 0;
    return {'reads': reads, 'writes': writes, 'deletes': deletes};
  }

  Future<bool> isNearWriteQuota() async {
    final usage = await getTodayQuotaUsage();
    return (usage['writes'] ?? 0) >= _dailyWriteSoftCap;
  }

  // ─────────────────────────── USER DIRECTORY & SEARCH ───────────────────────────

  Future<void> publishUserStub({
    required String uid,
    required String username,
    required String displayName,
    required String identityKey,
    String avatar = '🦊',
  }) async {
    final cleanUser = username.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
    final batch = _fs.batch();
    final userRef = _fs.collection('users').doc(uid);
    final handleRef = _fs.collection('usernames').doc(cleanUser);

    batch.set(
      userRef,
      {
        'username': cleanUser,
        'displayName': displayName.trim(),
        'identityKey': identityKey,
        'avatar': avatar,
        'createdAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(handleRef, {'uid': uid}, SetOptions(merge: true));
    await batch.commit();
    await _recordOp('write', 2);
  }

  Future<bool> isUsernameAvailable(String username) async {
    final clean = username.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
    final doc = await _fs.collection('usernames').doc(clean).get();
    await _recordOp('read');
    return !doc.exists;
  }

  /// Prefix search on `usernames` (capped at 10 docs per Firestore rules).
  Future<List>> searchUsersByHandle(String query, String myUid) async {
    final clean = query.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
    if (clean.isEmpty) return [];

    final snap = await _fs
        .collection('usernames')
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: clean)
        .where(FieldPath.documentId, isLessThan: '$clean\uf8ff')
        .limit(10)
        .get();
    await _recordOp('read', snap.docs.length);

    final results = >[];
    for (final d in snap.docs) {
      final uid = d.data()['uid'] as String?;
      if (uid == null || uid == myUid) continue;
      final profile = await fetchAndCachePeerProfile(myUid, uid);
      if (profile != null) results.add(profile);
    }
    return results;
  }

  Future?> fetchAndCachePeerProfile(String myUid, String peerUid, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = await _db.contactsDao.getContact(myUid, peerUid);
      if (cached != null && DateTime.now().difference(cached.cachedAt).inHours < 24) {
        return {
          'uid': cached.peerUid,
          'username': cached.username,
          'displayName': cached.displayName,
          'avatar': cached.avatar,
          'identityKey': cached.identityKey,
          'mood': cached.mood,
          'bio': cached.bio,
        };
      }
    }

    final doc = await _fs.collection('users').doc(peerUid).get();
    await _recordOp('read');
    if (!doc.exists || doc.data() == null) return null;
    final data = doc.data()!;

    await _db.contactsDao.upsertContact(
      ContactsCompanion(
        ownerUid: Value(myUid),
        peerUid: Value(peerUid),
        username: Value(data['username'] as String? ?? 'user'),
        displayName: Value(data['displayName'] as String? ?? 'User'),
        avatar: Value(data['avatar'] as String? ?? '🦊'),
        identityKey: Value(data['identityKey'] as String? ?? ''),
        cachedAt: Value(DateTime.now()),
      ),
    );

    return {
      'uid': peerUid,
      ...data,
    };
  }

  // ─────────────────────────── E2EE RELAY SEND & RECEIVE ───────────────────────────

  /// Encrypts payload with peer's X25519 key and drops ciphertext into Firestore relay queue.
  Future<String> sendEncryptedRelayMessage({
    required String myUid,
    required String peerUid,
    required String peerPublicKey,
    required String relayType, // text | file_offer | voice | sticker | system
    required Map<String, dynamic> payload,
    String? customMessageId,
  }) async {
    if (await isNearWriteQuota()) {
      throw StateError('Daily free Firestore write soft-limit reached. Connect via WebRTC P2P.');
    }

    final msgId = customMessageId ?? _uuid.v4();
    final jsonClear = jsonEncode({'id': msgId, ...payload});
    final encrypted = await _e2ee.encrypt(jsonClear, peerPublicKey);

    await _fs.collection('relay').doc(peerUid).collection('inbox').doc(msgId).set({
      'from': myUid,
      'ct': encrypted.ct,
      'iv': encrypted.iv,
      'type': relayType,
      'ts': FieldValue.serverTimestamp(),
    });
    await _recordOp('write');
    return msgId;
  }

  /// Starts a single lightweight snapshot listener for incoming ciphertext, stores locally,
  /// and batch-deletes acknowledged docs from Firestore to keep cloud storage at 0 bytes.
  void startInboxListener(String myUid) {
    stopInboxListener();
    _inboxSub = _fs
        .collection('relay')
        .doc(myUid)
        .collection('inbox')
        .orderBy('ts')
        .limit(100)
        .snapshots()
        .listen((snapshot) async {
      if (snapshot.docs.isEmpty) return;
      await _recordOp('read', snapshot.docs.length);

      final ackBatch = _fs.batch();
      var deletes = 0;

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final senderUid = data['from'] as String?;
        final ct = data['ct'] as String?;
        final iv = data['iv'] as String?;
        final relayType = data['type'] as String? ?? 'text';

        if (senderUid == null || ct == null || iv == null) {
          ackBatch.delete(doc.reference);
          deletes++;
          continue;
        }

        try {
          final peer = await fetchAndCachePeerProfile(myUid, senderUid);
          final peerKey = peer?['identityKey'] as String? ?? '';
          if (peerKey.isEmpty) continue;

          final clearStr = await _e2ee.decrypt(EncryptedPayload(ct: ct, iv: iv), peerKey);
          final decoded = jsonDecode(clearStr) as Map<String, dynamic>;
          final msgId = decoded['id'] as String? ?? doc.id;
          final msgType = decoded['msgType'] as String? ?? relayType;
          final body = decoded['body'] as String? ?? '';
          final now = DateTime.now();

          await _db.messagesDao.insertMessage(
            MessagesCompanion(
              id: Value(msgId),
              ownerUid: Value(myUid),
              conversationId: Value(senderUid),
              senderUid: Value(senderUid),
              senderName: Value(peer?['displayName'] as String? ?? ''),
              type: Value(msgType),
              body: Value(body),
              fileName: Value(decoded['fileName'] as String?),
              fileSizeBytes: Value(decoded['fileSizeBytes'] as int?),
              durationMs: Value(decoded['durationMs'] as int?),
              metadataJson: Value(jsonEncode(decoded['meta'] ?? {})),
              replyToId: Value(decoded['replyToId'] as String?),
              mentionsJson: Value(jsonEncode(decoded['mentions'] ?? [])),
              maxViews: Value(decoded['maxViews'] as int? ?? 0),
              deliveryStatus: const Value('delivered'),
              createdAt: Value(now),
            ),
          );

          final existingConv = await _db.chatsDao.getConversation(myUid, senderUid);
          await _db.chatsDao.upsertConversation(
            ConversationsCompanion(
              id: Value(senderUid),
              ownerUid: Value(myUid),
              kind: const Value('direct'),
              title: Value(peer?['displayName'] as String? ?? 'User'),
              avatar: Value(peer?['avatar'] as String? ?? '🦊'),
              lastMessagePreview: Value(_previewForType(msgType, body)),
              lastMessageAt: Value(now),
              unreadCount: Value((existingConv?.unreadCount ?? 0) + 1),
              isPinned: Value(existingConv?.isPinned ?? false),
              isLocked: Value(existingConv?.isLocked ?? false),
            ),
          );

          await _db.contactsDao.recordDailyActivity(myUid, senderUid, now);

          // Delete from Firestore relay immediately after persisting to local SQLite
          ackBatch.delete(doc.reference);
          deletes++;
        } catch (_) {
          // Retain doc until valid key sync or manual retry
        }
      }

      if (deletes > 0) {
        await ackBatch.commit();
        await _recordOp('delete', deletes);
      }
    });
  }

  String _previewForType(String type, String body) {
    switch (type) {
      case 'voice':
        return '🎤 Voice message';
      case 'video_note':
        return '🎥 Video note';
      case 'image':
        return '📷 Photo';
      case 'video':
        return '🎬 Video';
      case 'file':
      case 'file_offer':
        return '📎 File attachment';
      case 'location':
        return '📍 Live location';
      case 'sticker':
        return '💟 Sticker';
      case 'gif':
        return 'GIF';
      default:
        return body;
    }
  }

  // ─────────────────────────── BLOCK & REPORT ───────────────────────────

  Future<void> setBlockUser(String myUid, String targetUid, bool block) async {
    final ref = _fs.collection('blocks').doc(myUid).collection('list').doc(targetUid);
    if (block) {
      await ref.set({'blockedAt': FieldValue.serverTimestamp()});
      await _recordOp('write');
    } else {
      await ref.delete();
      await _recordOp('delete');
    }
    await _db.contactsDao.setBlocked(myUid, targetUid, block);
  }

  Future<void> submitReport({
    required String reporterUid,
    required String targetType, // user | group | community
    required String targetId,
    required String reason,
  }) async {
    await _fs.collection('reports').add({
      'reporter': reporterUid,
      'targetType': targetType,
      'targetId': targetId,
      'reason': reason.trim(),
      'ts': FieldValue.serverTimestamp(),
    });
    await _recordOp('write');
  }

  void stopInboxListener() {
    _inboxSub?.cancel();
    _inboxSub = null;
  }
}

final e2eeServiceProvider = Provider<E2eeService>((ref) => E2eeService());

final relayRepositoryProvider = Provider<RelayRepository>((ref) {
  final repo = RelayRepository(
    firestore: FirebaseFirestore.instance,
    db: ref.watch(appDatabaseProvider),
    e2ee: ref.watch(e2eeServiceProvider),
  );
  ref.onDispose(repo.stopInboxListener);
  return repo;
});
