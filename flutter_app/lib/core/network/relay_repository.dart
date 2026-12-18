import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../auth/user_friendly_error.dart';
import '../crypto/e2ee_service.dart';
import '../db/app_database.dart';
import '../supabase/supabase_service.dart';
import 'relay_retry_policy.dart';

/// Supabase-backed relay + directory repository.
///
/// Profiles/usernames live in Postgres (`profiles`), encrypted message
/// envelopes in `relay_messages` (delivered via Supabase Realtime and
/// deleted after local processing). The server only ever sees ciphertext.
class RelayRepository {
  RelayRepository({
    required SupabaseService supabase,
    required AppDatabase db,
    required E2eeService e2ee,
  })  : _supabase = supabase,
        _db = db,
        _e2ee = e2ee;

  final SupabaseService _supabase;
  final AppDatabase _db;
  final E2eeService _e2ee;
  final _uuid = const Uuid();

  RealtimeChannel? _inboxChannel;

  /// Envelopes that arrived but could not be stored yet, keyed by record id:
  /// the retry timer, the payload to retry with, and the attempts made.
  final Map<String, Timer> _retryTimers = {};
  final Map<String, Map<String, dynamic>> _retryPayloads = {};
  final Map<String, int> _retryAttempts = {};

  /// Envelopes being processed right now, so the backlog pass and a Realtime
  /// event for the same row cannot write it twice.
  final Set<String> _processing = {};

  SupabaseClient get _client => _supabase.client;

  Future<void> _recordOp(String kind, [int count = 1]) async {
    final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final key = 'fs_ops_${kind}_$day';
    final current = int.tryParse(await _db.settingsDao.getString(key) ?? '0') ?? 0;
    await _db.settingsDao.setString(key, '${current + count}');
  }

  Future<Map<String, int>> getTodayQuotaUsage() async {
    final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    return {
      'reads': int.tryParse(await _db.settingsDao.getString('fs_ops_read_$day') ?? '0') ?? 0,
      'writes': int.tryParse(await _db.settingsDao.getString('fs_ops_write_$day') ?? '0') ?? 0,
      'deletes': int.tryParse(await _db.settingsDao.getString('fs_ops_delete_$day') ?? '0') ?? 0,
    };
  }

  Future<bool> isNearWriteQuota() async {
    final usage = await getTodayQuotaUsage();
    return (usage['writes'] ?? 0) >= 16000;
  }

  /// Publishes the E2EE identity key and display fields on the signed-in
  /// user's own profile row. `uid` must be the current Supabase user.
  Future<void> publishUserStub({
    required String uid,
    required String username,
    required String displayName,
    required String identityKey,
    String avatar = '🦊',
  }) async {
    await _supabase.updateMyProfile(
      displayName: displayName.trim(),
      avatarUrl: avatar,
      identityKey: identityKey,
    );
    await _recordOp('write');
  }

  Future<bool> isUsernameAvailable(String username) async {
    await _supabase.ensureInitialized();
    final clean = username.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
    final rows = await _client.from('profiles').select('id').eq('username', clean).limit(1);
    await _recordOp('read');
    return (rows as List).isEmpty;
  }

  /// Directory search across username, display name and email (ILIKE,
  /// contains match), excluding the current user. Powers both the Chats
  /// search bar and the Find Friends screen.
  Future<List<Map<String, dynamic>>> searchUsersByHandle(
    String query,
    String myUid,
  ) async {
    await _supabase.ensureInitialized();
    final clean = query.trim().replaceAll(RegExp(r'^@'), '');
    if (clean.isEmpty) return [];

    final escaped = clean.replaceAll('%', '').replaceAll('_', '');
    // No email column: profiles no longer stores addresses, and the directory
    // must not be searchable by them. `findUserByEmail` handles an exact
    // address, rate limited and without returning the address.
    final rows = await _client
        .from('profiles')
        .select('id, username, display_name, avatar_url, identity_key, bio')
        .or('username.ilike.%$escaped%,display_name.ilike.%$escaped%')
        .limit(15);
    await _recordOp('read', (rows as List).length);

    final results = <Map<String, dynamic>>[];
    for (final row in rows as List<dynamic>) {
      final data = Map<String, dynamic>.from(row as Map);
      final uid = data['id'] as String?;
      if (uid == null || uid == myUid) continue;
      results.add({
        'uid': uid,
        'username': data['username'] ?? 'user',
        'displayName': data['display_name'] ?? 'User',
        'avatar': data['avatar_url'] ?? '🦊',
        'identityKey': data['identity_key'] ?? '',
        'bio': data['bio'] ?? '',
      });
      unawaited(_cacheProfile(myUid, results.last));
    }
    return results;
  }

  /// Exact email lookup through the `find_user_by_email` database function:
  /// signed in, exact match only, at most 20 lookups an hour, and the result
  /// never contains an email address.
  Future<List<Map<String, dynamic>>> findUserByEmail(String email, String myUid) async {
    await _supabase.ensureInitialized();
    final clean = email.trim();
    if (clean.isEmpty || !clean.contains('@')) return [];
    List<dynamic> rows;
    try {
      final res = await _client.rpc('find_user_by_email', params: {'p_email': clean});
      rows = res is List ? res : const [];
    } on PostgrestException catch (e) {
      if (e.message.contains('rate_limited')) {
        throw const UserFacingException(
          english: 'Too many email lookups. Try again in an hour.',
          arabic: 'محاولات بحث كثيرة بالبريد. حاول بعد ساعة.',
        );
      }
      rethrow;
    }
    final results = <Map<String, dynamic>>[];
    for (final row in rows) {
      final data = Map<String, dynamic>.from(row as Map);
      final uid = data['id'] as String?;
      if (uid == null || uid == myUid) continue;
      results.add({
        'uid': uid,
        'username': data['username'] ?? 'user',
        'displayName': data['display_name'] ?? 'User',
        'avatar': data['avatar_url'] ?? '🦊',
        'identityKey': '',
        'bio': '',
      });
      unawaited(_cacheProfile(myUid, results.last));
    }
    return results;
  }

  /// Lists recent public profiles (Find Friends default view).
  Future<List<Map<String, dynamic>>> listDiscoverableUsers(String myUid, {int limit = 30}) async {
    await _supabase.ensureInitialized();
    final rows = await _client
        .from('profiles')
        .select('id, username, display_name, avatar_url, identity_key, bio')
        .order('last_seen', ascending: false)
        .limit(limit + 1);
    final results = <Map<String, dynamic>>[];
    for (final row in rows as List<dynamic>) {
      final data = Map<String, dynamic>.from(row as Map);
      final uid = data['id'] as String?;
      if (uid == null || uid == myUid) continue;
      results.add({
        'uid': uid,
        'username': data['username'] ?? 'user',
        'displayName': data['display_name'] ?? 'User',
        'avatar': data['avatar_url'] ?? '🦊',
        'identityKey': data['identity_key'] ?? '',
        'bio': data['bio'] ?? '',
      });
      unawaited(_cacheProfile(myUid, results.last));
      if (results.length >= limit) break;
    }
    return results;
  }

  Future<void> _cacheProfile(String myUid, Map<String, dynamic> profile) async {
    try {
      await _db.contactsDao.upsertContact(
        ContactsCompanion(
          ownerUid: Value(myUid),
          peerUid: Value(profile['uid'] as String),
          username: Value(profile['username'] as String? ?? 'user'),
          displayName: Value(profile['displayName'] as String? ?? 'User'),
          avatar: Value(profile['avatar'] as String? ?? '🦊'),
          identityKey: Value(profile['identityKey'] as String? ?? ''),
          cachedAt: Value(DateTime.now()),
        ),
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> fetchAndCachePeerProfile(
    String myUid,
    String peerUid, {
    bool forceRefresh = false,
  }) async {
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

    await _supabase.ensureInitialized();
    final data = await _client
        .from('profiles')
        .select(
          'id, username, display_name, avatar_url, identity_key, bio, details, last_seen',
        )
        .eq('id', peerUid)
        .maybeSingle();
    await _recordOp('read');
    if (data == null) return null;

    final profile = {
      'uid': peerUid,
      'username': data['username'] ?? 'user',
      'displayName': data['display_name'] ?? 'User',
      'avatar': data['avatar_url'] ?? '🦊',
      'identityKey': data['identity_key'] ?? '',
      'bio': data['bio'] ?? '',
      // Phone, work, education, location, social links and the peer's own
      // privacy switches. The contact info screen shows these rows.
      'details': data['details'] ?? const <String, dynamic>{},
      'lastSeen': data['last_seen'],
    };
    unawaited(_cacheProfile(myUid, profile));
    return profile;
  }

  /// Presence: profiles.last_seen older than 90 seconds counts as offline.
  Future<bool> isPeerOnline(String peerUid) async {
    final profile = await fetchAndCachePeerProfile('', peerUid, forceRefresh: true);
    final raw = profile?['lastSeen'] as String?;
    if (raw == null) return false;
    final seen = DateTime.tryParse(raw);
    return seen != null && DateTime.now().difference(seen).inSeconds < 90;
  }

  /// Encrypts a message and drops it in the recipient's Supabase relay inbox.
  Future<String> sendEncryptedRelayMessage({
    required String myUid,
    required String peerUid,
    required String peerPublicKey,
    required String relayType,
    required Map<String, dynamic> payload,
    String? customMessageId,
  }) async {
    await _supabase.ensureInitialized();
    final msgId = customMessageId ?? _uuid.v4();
    final jsonClear = jsonEncode({'id': msgId, ...payload});
    final encrypted = await _e2ee.encrypt(jsonClear, peerPublicKey);

    await _client.from('relay_messages').insert({
      'id': msgId,
      'to_id': peerUid,
      'from_id': myUid,
      'ct': encrypted.ct,
      'iv': encrypted.iv,
      'type': relayType,
    });
    await _recordOp('write');
    return msgId;
  }

  /// Listens (Realtime) for incoming relay envelopes, stores them locally,
  /// and deletes each envelope from the server after processing.
  void startInboxListener(String myUid) {
    stopInboxListener();
    unawaited(_startInboxListener(myUid));
  }

  Future<void> _startInboxListener(String myUid) async {
    try {
      await _supabase.ensureInitialized();

      final backlog = await _client
          .from('relay_messages')
          .select()
          .eq('to_id', myUid)
          .order('created_at')
          .limit(100);
      for (final row in backlog as List<dynamic>) {
        await _processRelayRecord(myUid, Map<String, dynamic>.from(row as Map));
      }

      _inboxChannel = _client.channel('relay-inbox-$myUid')
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'relay_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'to_id',
            value: myUid,
          ),
          callback: (payload) {
            unawaited(_processRelayRecord(myUid, payload.newRecord));
          },
        )
        ..subscribe();
    } catch (error) {
      debugPrint('Relay inbox listener unavailable: $error');
    }
  }

  Future<void> _processRelayRecord(
    String myUid,
    Map<String, dynamic> data, {
    bool forceRefresh = false,
  }) async {
    final recordId = data['id'] as String?;
    final senderUid = data['from_id'] as String?;
    final ciphertext = data['ct'] as String?;
    final iv = data['iv'] as String?;
    final relayType = data['type'] as String? ?? 'text';
    if (recordId == null) return;
    if (!_processing.add(recordId)) return;
    try {
      await _storeRelayRecord(
        myUid,
        recordId: recordId,
        senderUid: senderUid,
        ciphertext: ciphertext,
        iv: iv,
        relayType: relayType,
        forceRefresh: forceRefresh,
      );
    } finally {
      _processing.remove(recordId);
    }
  }

  Future<void> _storeRelayRecord(
    String myUid, {
    required String recordId,
    required String? senderUid,
    required String? ciphertext,
    required String? iv,
    required String relayType,
    required bool forceRefresh,
  }) async {
    Future<void> ack() async {
      try {
        await _client.from('relay_messages').delete().eq('id', recordId);
        await _recordOp('delete');
      } catch (_) {}
    }

    if (senderUid == null || ciphertext == null || iv == null) {
      await ack();
      return;
    }

    try {
      final peer = await fetchAndCachePeerProfile(
        myUid,
        senderUid,
        forceRefresh: forceRefresh,
      );
      final peerKey = peer?['identityKey'] as String? ?? '';
      if (peerKey.isEmpty) {
        // The sender's key is not here yet. Retry on a backoff instead of
        // waiting for the next app start; the envelope stays on the server.
        _scheduleRetry(myUid, recordId, {
          'id': recordId,
          'from_id': senderUid,
          'ct': ciphertext,
          'iv': iv,
          'type': relayType,
        });
        return;
      }

      final clearText = await _e2ee.decrypt(
        EncryptedPayload(ct: ciphertext, iv: iv),
        peerKey,
      );
      final decoded = jsonDecode(clearText) as Map<String, dynamic>;
      final messageId = decoded['id'] as String? ?? recordId;
      final messageType = decoded['msgType'] as String? ?? relayType;
      final body = decoded['body'] as String? ?? '';
      final now = DateTime.now();

      await _db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(messageId),
          ownerUid: Value(myUid),
          conversationId: Value(senderUid),
          senderUid: Value(senderUid),
          senderName: Value(peer?['displayName'] as String? ?? ''),
          type: Value(messageType),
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

      final existing = await _db.chatsDao.getConversation(myUid, senderUid);
      await _db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(senderUid),
          ownerUid: Value(myUid),
          kind: const Value('direct'),
          title: Value(peer?['displayName'] as String? ?? 'User'),
          avatar: Value(peer?['avatar'] as String? ?? '🦊'),
          lastMessagePreview: Value(_previewForType(messageType, body)),
          lastMessageAt: Value(now),
          unreadCount: Value((existing?.unreadCount ?? 0) + 1),
          isPinned: Value(existing?.isPinned ?? false),
          isLocked: Value(existing?.isLocked ?? false),
        ),
      );
      await _db.contactsDao.recordDailyActivity(myUid, senderUid, now);
      _clearRetry(recordId);
      await ack();
    } catch (_) {
      // Keep the envelope and retry: a failed decrypt or a half-written row is
      // worth another attempt, and the server copy is still there.
      _scheduleRetry(myUid, recordId, {
        'id': recordId,
        'from_id': senderUid,
        'ct': ciphertext,
        'iv': iv,
        'type': relayType,
      });
    }
  }

  /// Queues one more attempt for an envelope that could not be stored.
  void _scheduleRetry(String myUid, String recordId, Map<String, dynamic> data) {
    if (_retryTimers.containsKey(recordId)) return;
    final attempts = (_retryAttempts[recordId] ?? 0) + 1;
    if (!RelayRetryPolicy.shouldRetry(attempts)) {
      _clearRetry(recordId);
      return;
    }
    _retryAttempts[recordId] = attempts;
    _retryPayloads[recordId] = data;
    _retryTimers[recordId] = Timer(RelayRetryPolicy.delayAfter(attempts), () {
      _retryTimers.remove(recordId);
      final payload = _retryPayloads[recordId];
      if (payload == null) return;
      unawaited(_processRelayRecord(myUid, payload, forceRefresh: true));
    });
  }

  void _clearRetry(String recordId) {
    _retryTimers.remove(recordId)?.cancel();
    _retryPayloads.remove(recordId);
    _retryAttempts.remove(recordId);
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

  Future<void> setBlockUser(String myUid, String targetUid, bool block) async {
    await _supabase.ensureInitialized();
    if (block) {
      await _client.from('blocks').upsert({'owner_id': myUid, 'target_id': targetUid});
    } else {
      await _client.from('blocks').delete().eq('owner_id', myUid).eq('target_id', targetUid);
    }
    await _db.contactsDao.setBlocked(myUid, targetUid, block);
  }

  Future<void> submitReport({
    required String reporterUid,
    required String targetType,
    required String targetId,
    required String reason,
  }) async {
    await _supabase.ensureInitialized();
    await _client.from('reports').insert({
      'reporter_id': reporterUid,
      'target_type': targetType,
      'target_id': targetId,
      'reason': reason.trim(),
    });
    await _recordOp('write');
  }

  void stopInboxListener() {
    final channel = _inboxChannel;
    _inboxChannel = null;
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    _retryPayloads.clear();
    _retryAttempts.clear();
    _processing.clear();
    if (channel != null && _supabase.isReady) {
      unawaited(_supabase.client.removeChannel(channel));
    }
  }
}

final e2eeServiceProvider = Provider<E2eeService>((ref) => E2eeService());

final relayRepositoryProvider = Provider<RelayRepository>((ref) {
  final repository = RelayRepository(
    supabase: ref.watch(supabaseServiceProvider),
    db: ref.watch(appDatabaseProvider),
    e2ee: ref.watch(e2eeServiceProvider),
  );
  ref.onDispose(repository.stopInboxListener);
  return repository;
});
