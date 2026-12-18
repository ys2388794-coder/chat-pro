import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/app_database.dart';
import '../network/relay_repository.dart';
import '../supabase/supabase_service.dart';

/// A direct (1-on-1) Supabase conversation that the signed-in user belongs to.
class RemoteDirectConversation {
  const RemoteDirectConversation({
    required this.conversationId,
    required this.peerUid,
    this.lastMessageAt,
  });

  final String conversationId;
  final String peerUid;
  final DateTime? lastMessageAt;
}

/// Everything the sync service needs from the backend. A narrow interface so
/// tests can drive the service with a fake and no network.
abstract class ConversationSyncRemote {
  /// The user's direct conversations, newest first.
  Future<List<RemoteDirectConversation>> fetchDirectConversations(String myUid);

  /// The direct conversation [conversationId] if [myUid] is a member of it and
  /// it has exactly one other member; otherwise null (not mine, not direct).
  Future<RemoteDirectConversation?> fetchDirectConversation(
    String myUid,
    String conversationId,
  );

  /// Most recent [limit] messages of a conversation, oldest first.
  Future<List<Map<String, dynamic>>> fetchRecentMessages(
    String conversationId, {
    int limit = 50,
  });

  /// Calls [onInsert] for every new row in `public.messages` the server lets
  /// this client see. Completes with a function that cancels the subscription.
  /// May throw (backend not ready, offline); the service retries on refresh.
  Future<void Function()> subscribeToMessages(
    void Function(Map<String, dynamic> row) onInsert,
  );
}

typedef PeerProfileLoader = Future<Map<String, dynamic>?> Function(
  String myUid,
  String peerUid,
);

/// Keeps the local Drift chat list in step with Supabase for the active
/// account, independent of which screen is open.
///
/// Why this exists: the chat list reads only Drift. Before this service, a
/// Supabase message created a local conversation row only while the sender's
/// chat screen was open (`ChatScreen._initRemoteSync`), so a second user never
/// saw the conversation until they opened it themselves.
///
/// What it does for the active account:
///  * backfill on start (and every [refreshInterval]): list my direct
///    conversations, load the peer profile for new ones, pull recent messages
///    into Drift;
///  * live: one Realtime subscription on `messages` inserts. For a message in a
///    conversation that has no local row, look the conversation up, create the
///    row (title and avatar from the peer profile), then store the message.
///
/// Scope: direct conversations only. Groups and communities are not touched.
///
/// Row-level security is what limits the Realtime stream to conversations the
/// user belongs to. Without per-user RLS the server sends every user's
/// messages to every client; this service still drops rows for conversations
/// the user is not a member of (membership lookup), but the data has already
/// crossed the wire. Ship the RLS change first or together.
class ConversationSyncService {
  ConversationSyncService({
    required AppDatabase db,
    required ConversationSyncRemote remote,
    required PeerProfileLoader fetchProfile,
    this.refreshInterval = const Duration(minutes: 5),
    this.newConversationFetchLimit = 50,
    this.knownConversationFetchLimit = 20,
  })  : _db = db,
        _remote = remote,
        _fetchProfile = fetchProfile;

  final AppDatabase _db;
  final ConversationSyncRemote _remote;
  final PeerProfileLoader _fetchProfile;
  final Duration refreshInterval;
  final int newConversationFetchLimit;
  final int knownConversationFetchLimit;

  /// Set by the chat screen while a peer's chat is on screen so messages that
  /// arrive in it are not counted as unread.
  String? openChatPeerUid;

  String? _myUid;
  int _generation = 0;
  Timer? _timer;
  void Function()? _cancelLive;
  Future<void> _queue = Future<void>.value();

  final Map<String, String> _peerByConversation = {};
  final Set<String> _notMine = {};

  /// Completes when everything queued so far has been processed (for tests).
  Future<void> get idle => _queue;

  static String conversationCursorKey(String myUid) => 'conv_sync_cursor_$myUid';

  /// Starts syncing for [myUid]. Safe to call again with the same uid.
  /// Completes after the subscription is open and the first backfill is done.
  Future<void> start(String myUid) async {
    if (_myUid == myUid) return;
    stop();
    final gen = ++_generation;
    _myUid = myUid;

    _timer = Timer.periodic(refreshInterval, (_) {
      if (gen != _generation) return;
      _enqueue(gen, () => _backfill(gen, myUid));
    });

    await _enqueue(gen, () => _backfill(gen, myUid));
  }

  /// Stops syncing (sign-out or account switch). Local data is kept.
  void stop() {
    _generation++;
    _myUid = null;
    _timer?.cancel();
    _timer = null;
    _cancelLive?.call();
    _cancelLive = null;
    _peerByConversation.clear();
    _notMine.clear();
  }

  void dispose() => stop();

  /// Runs one backfill now (used by tests and on app resume).
  Future<void> refresh() {
    final me = _myUid;
    if (me == null) return Future<void>.value();
    final gen = _generation;
    return _enqueue(gen, () => _backfill(gen, me));
  }

  // ── internals ────────────────────────────────────────────────────────────

  /// Serialises all work so a live row and a backfill never race on the same
  /// conversation. Never throws.
  Future<void> _enqueue(int gen, Future<void> Function() job) {
    final next = _queue.then((_) async {
      if (gen != _generation) return;
      try {
        await job();
      } catch (e, st) {
        debugPrint('ConversationSync job failed: $e');
        SupabaseService.reportFailure(e, st, step: 'conversationSync', userId: _myUid);
      }
    });
    _queue = next;
    return next;
  }

  /// Opens the Realtime subscription if it is not open yet. Called before every
  /// backfill, so a failure at startup (backend not initialised, offline) is
  /// retried on the next refresh.
  Future<void> _ensureLive(int gen, String me) async {
    if (_cancelLive != null || gen != _generation) return;
    try {
      final cancel = await _remote.subscribeToMessages((row) {
        if (gen != _generation) return;
        _enqueue(gen, () => _ingestLive(gen, me, row));
      });
      if (gen != _generation) {
        unawaited(Future<void>.sync(cancel));
        return;
      }
      _cancelLive = () => unawaited(Future<void>.sync(cancel));
    } catch (e) {
      debugPrint('ConversationSync: live subscription unavailable: $e');
    }
  }

  Future<void> _backfill(int gen, String me) async {
    await _ensureLive(gen, me);
    final cursorKey = conversationCursorKey(me);
    final rawCursor = await _db.settingsDao.getString(cursorKey);
    final cursor = rawCursor == null ? null : DateTime.tryParse(rawCursor)?.toLocal();
    final startedAt = DateTime.now().toUtc();

    final conversations = await _remote.fetchDirectConversations(me);
    var complete = true;

    for (final conv in conversations) {
      if (gen != _generation) return;
      _peerByConversation[conv.conversationId] = conv.peerUid;
      _notMine.remove(conv.conversationId);

      final local = await _db.chatsDao.getConversation(me, conv.peerUid);
      final limit = local == null ? newConversationFetchLimit : knownConversationFetchLimit;
      try {
        final rows = await _remote.fetchRecentMessages(conv.conversationId, limit: limit);
        for (final row in rows) {
          if (gen != _generation) return;
          // A message counts as unread only if it is newer than the previous
          // successful sync. The very first sync on a device (no cursor)
          // never marks history as unread.
          final countUnread = cursor != null && _createdAt(row).isAfter(cursor);
          await _store(gen, me, conv.peerUid, row, countUnread: countUnread);
        }
      } catch (e, st) {
        complete = false;
        SupabaseService.reportFailure(
          e, st,
          step: 'conversationSync.backfill',
          userId: me,
          conversationId: conv.conversationId,
        );
      }
    }

    if (complete && gen == _generation) {
      await _db.settingsDao.setString(cursorKey, startedAt.toIso8601String());
    }
  }

  Future<void> _ingestLive(int gen, String me, Map<String, dynamic> row) async {
    final convId = row['conversation_id'] as String?;
    final id = row['id'] as String?;
    if (convId == null || id == null) return;

    final peerUid = await _resolvePeer(me, convId);
    if (peerUid == null) return;
    await _store(gen, me, peerUid, row, countUnread: true);
  }

  Future<String?> _resolvePeer(String me, String conversationId) async {
    final cached = _peerByConversation[conversationId];
    if (cached != null) return cached;
    if (_notMine.contains(conversationId)) return null;

    final conv = await _remote.fetchDirectConversation(me, conversationId);
    if (conv == null) {
      if (_notMine.length > 2000) _notMine.clear();
      _notMine.add(conversationId);
      return null;
    }
    _peerByConversation[conversationId] = conv.peerUid;
    return conv.peerUid;
  }

  DateTime _createdAt(Map<String, dynamic> row) =>
      DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();

  static String previewFor(Map<String, dynamic> row) {
    final body = row['body'] as String? ?? '';
    return switch (row['type'] as String? ?? 'text') {
      'image' => '📷 Photo',
      'video' => '🎬 Video',
      'voice' => '🎤 Voice message',
      'file' => '📎 File',
      _ => body,
    };
  }

  /// Stores one remote message and creates/updates the local conversation row.
  /// Mirrors `ChatScreen._storeRemoteRow` so both paths write identical rows.
  Future<void> _store(
    int gen,
    String me,
    String peerUid,
    Map<String, dynamic> row, {
    required bool countUnread,
  }) async {
    if (gen != _generation) return;
    final id = row['id'] as String?;
    if (id == null) return;

    final account = await _db.accountsDao.getActiveAccount();
    if (account == null || account.uid != me) return; // account switched meanwhile

    // Already stored (by this service, the chat screen, or a prior sync):
    // keep the local copy (it may carry delivery state) and do not recount.
    final stored = await (_db.select(_db.messages)
          ..where((t) => t.ownerUid.equals(me) & t.id.equals(id)))
        .getSingleOrNull();
    if (stored != null) return;

    final existing = await _db.chatsDao.getConversation(me, peerUid);
    var contact = await _db.contactsDao.getContact(me, peerUid);
    String? profileName;
    String? profileAvatar;
    if (existing == null || contact == null) {
      // Also caches the contact row (identity key etc.) used when replying.
      final profile = await _loadProfile(me, peerUid);
      profileName = profile?['displayName'] as String?;
      profileAvatar = profile?['avatar'] as String?;
      contact = await _db.contactsDao.getContact(me, peerUid);
    }
    final peerName = contact?.privateNickname ?? contact?.displayName ?? profileName;
    final peerAvatar = contact?.avatar ?? profileAvatar;

    final senderUid = row['sender_id'] as String? ?? '';
    final isMe = senderUid == me;
    final created = _createdAt(row);
    final unread = countUnread && !isMe && openChatPeerUid != peerUid;

    final prevAt = existing?.lastMessageAt;
    final isNewest = prevAt == null || !created.isBefore(prevAt);

    await _db.transaction(() async {
      await _db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(id),
          ownerUid: Value(me),
          conversationId: Value(peerUid),
          senderUid: Value(senderUid),
          senderName: Value(isMe ? account.displayName : (peerName ?? '')),
          type: Value(row['type'] as String? ?? 'text'),
          body: Value(row['body'] as String? ?? ''),
          fileName: Value(row['file_name'] as String?),
          fileSizeBytes: Value((row['file_size_bytes'] as num?)?.toInt()),
          durationMs: Value((row['duration_ms'] as num?)?.toInt()),
          metadataJson: Value(jsonEncode({'mediaUrl': row['media_key'] as String?})),
          replyToId: Value(row['reply_to_id'] as String?),
          deliveryStatus: Value(isMe ? 'sent' : 'delivered'),
          createdAt: Value(created),
        ),
      );
      await _db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(peerUid),
          ownerUid: Value(me),
          kind: const Value('direct'),
          title: Value(existing?.title ?? peerName ?? 'Chat'),
          avatar: Value(existing?.avatar ?? peerAvatar ?? '💬'),
          lastMessagePreview:
              Value(isNewest ? previewFor(row) : (existing?.lastMessagePreview ?? '')),
          lastMessageAt: Value(isNewest ? created : prevAt),
          unreadCount: Value((existing?.unreadCount ?? 0) + (unread ? 1 : 0)),
          isPinned: Value(existing?.isPinned ?? false),
          isLocked: Value(existing?.isLocked ?? false),
          isMuted: Value(existing?.isMuted ?? false),
        ),
      );
    });

    // Same key ChatScreen writes: lets archive/mute mirror into Supabase.
    final convId = row['conversation_id'] as String?;
    if (convId != null) {
      await _db.settingsDao.setString('remote_conv_$peerUid', convId);
    }
  }

  Future<Map<String, dynamic>?> _loadProfile(String me, String peerUid) async {
    try {
      return await _fetchProfile(me, peerUid);
    } catch (_) {
      return null; // offline or profile missing: fall back to title 'Chat'
    }
  }
}

// ── Supabase implementation ────────────────────────────────────────────────

class SupabaseConversationSyncRemote implements ConversationSyncRemote {
  SupabaseConversationSyncRemote(this._supabase);

  final SupabaseService _supabase;

  SupabaseClient get _client => _supabase.client;

  @override
  Future<List<RemoteDirectConversation>> fetchDirectConversations(String myUid) async {
    await _supabase.ensureInitialized();
    final mine = await _client
        .from('conversation_members')
        .select('conversation_id')
        .eq('user_id', myUid);
    final ids = (mine as List)
        .map((r) => (r as Map)['conversation_id'] as String)
        .toList();
    if (ids.isEmpty) return const [];

    final convRows = await _client
        .from('conversations')
        .select('id, last_message_at')
        .inFilter('id', ids)
        .eq('kind', 'direct')
        .order('last_message_at', ascending: false)
        .limit(100);
    final convs = (convRows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
    if (convs.isEmpty) return const [];

    final directIds = convs.map((c) => c['id'] as String).toList();
    final peerRows = await _client
        .from('conversation_members')
        .select('conversation_id, user_id')
        .inFilter('conversation_id', directIds)
        .neq('user_id', myUid);
    final peerByConv = <String, String>{};
    for (final r in peerRows as List) {
      final m = r as Map;
      peerByConv.putIfAbsent(m['conversation_id'] as String, () => m['user_id'] as String);
    }

    return [
      for (final c in convs)
        if (peerByConv[c['id'] as String] != null)
          RemoteDirectConversation(
            conversationId: c['id'] as String,
            peerUid: peerByConv[c['id'] as String]!,
            lastMessageAt: DateTime.tryParse(c['last_message_at'] as String? ?? ''),
          ),
    ];
  }

  @override
  Future<RemoteDirectConversation?> fetchDirectConversation(
    String myUid,
    String conversationId,
  ) async {
    await _supabase.ensureInitialized();
    final members = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', conversationId);
    final uids = (members as List).map((r) => (r as Map)['user_id'] as String).toList();
    if (!uids.contains(myUid)) return null;

    final conv = await _client
        .from('conversations')
        .select('id, kind, last_message_at')
        .eq('id', conversationId)
        .maybeSingle();
    if (conv == null || conv['kind'] != 'direct') return null;

    final others = uids.where((u) => u != myUid).toList();
    if (others.length != 1) return null;
    return RemoteDirectConversation(
      conversationId: conversationId,
      peerUid: others.first,
      lastMessageAt: DateTime.tryParse(conv['last_message_at'] as String? ?? ''),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchRecentMessages(
    String conversationId, {
    int limit = 50,
  }) async {
    await _supabase.ensureInitialized();
    final rows = await _client
        .from('messages')
        .select()
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList()
        .reversed
        .toList();
  }

  @override
  Future<void Function()> subscribeToMessages(
    void Function(Map<String, dynamic> row) onInsert,
  ) async {
    await _supabase.ensureInitialized();
    // Unfiltered on purpose: Realtime filters a single column and a user has
    // many conversations. Row-level security decides which rows arrive.
    final channel = _client.channel('conversation-sync-${DateTime.now().microsecondsSinceEpoch}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'messages',
        callback: (payload) => onInsert(payload.newRecord),
      )
      ..subscribe();
    return () async {
      try {
        await _client.removeChannel(channel);
      } catch (_) {}
    };
  }
}

final conversationSyncServiceProvider = Provider<ConversationSyncService>((ref) {
  final service = ConversationSyncService(
    db: ref.watch(appDatabaseProvider),
    remote: SupabaseConversationSyncRemote(ref.watch(supabaseServiceProvider)),
    fetchProfile: (me, peer) =>
        ref.read(relayRepositoryProvider).fetchAndCachePeerProfile(me, peer),
  );
  ref.onDispose(service.dispose);
  return service;
});
