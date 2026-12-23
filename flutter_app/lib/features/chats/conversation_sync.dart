import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/crypto/e2ee_service.dart';
import '../../core/crypto/message_envelope.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart'
    show e2eeServiceProvider, relayRepositoryProvider;
import '../../core/supabase/supabase_service.dart';
import 'attachment_upload.dart'
    show attachmentSealedUnreadable, chatObjectPath;

/// Account-level conversation sync.
///
/// Every other realtime path in this app is scoped to one open thread: the
/// thread subscribes to its own `messages` rows and imports its own history.
/// That leaves the account with no listener at all, so a conversation the
/// other person started never reaches this device until the user happens to
/// open that same thread himself, and a message that arrives while the app is
/// on the chat list is invisible until then.
///
/// This service closes that gap with three pieces, all app-side:
///
///  * [pull] asks the server for this account's conversations and writes them
///    into the local cache, so the list learns about a conversation that was
///    created on another phone;
///  * [start] opens one `messages` subscription for the whole account (RLS
///    scopes it to rows this user may read: his direct rows and his groups),
///    and one `conversation_members` subscription so a brand new conversation
///    shows up without the user starting one;
///  * the same subscription also refreshes on resume, because a device that
///    was asleep may have missed realtime events entirely.
///
/// The open thread keeps its own subscription. [ingestMessage] skips a row
/// whose conversation is on screen so the two paths never count it twice.
class ConversationSyncService {
  ConversationSyncService(
    this._db,
    this._supabase, {
    Future<Map<String, dynamic>?> Function(String myUid, String peerUid)?
        profileOf,
    E2eeService? e2ee,
    String? Function()? activeThreadOf,
  })  : _profileOf = profileOf,
        _e2ee = e2ee,
        _activeThreadOf = activeThreadOf;

  final AppDatabase _db;
  final SupabaseService _supabase;
  final Future<Map<String, dynamic>?> Function(String myUid, String peerUid)?
      _profileOf;
  final E2eeService? _e2ee;

  /// The conversation the user is looking at, when there is one.
  final String? Function()? _activeThreadOf;

  RealtimeChannel? _messagesChannel;
  RealtimeChannel? _membersChannel;
  AppLifecycleListener? _lifecycle;
  String? _uid;

  /// What a direct conversation is called until its name is known. Same word
  /// the rest of the app uses for a person it cannot name.
  static const String unknownNameLabel = 'مستخدم';

  /// What a group is called when the server has no title for it yet.
  static const String untitledGroupLabel = 'Group';

  /// What an unopenable message says in the list. Same wording the thread uses.
  static const String _sealedUnreadableLabel =
      '🔒 Encrypted message, its key is not on this device';

  bool get isRunning => _messagesChannel != null;

  /// Pulls the account's conversations once, then keeps listening.
  Future<void> start(String uid) async {
    if (uid.isEmpty) return;
    if (_uid != uid) {
      await stop();
      _uid = uid;
    }
    unawaited(pull(uid));
    if (_messagesChannel != null) return;
    try {
      final client = _supabase.client;
      _messagesChannel =
          client.channel('account-messages-$uid')
            ..onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'messages',
              // No filter: RLS already limits the stream to this user's own
              // direct rows and the groups he belongs to, and a group row
              // carries no recipient to filter on.
              callback: (payload) {
                unawaited(_onRow(uid, payload.newRecord));
              },
            )
            ..subscribe();
      _membersChannel =
          client.channel('account-conversations-$uid')
            ..onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'conversation_members',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'user_id',
                value: uid,
              ),
              callback: (_) => unawaited(pull(uid)),
            )
            ..subscribe();
      _lifecycle ??= AppLifecycleListener(
        onResume: () {
          final current = _uid;
          if (current != null) unawaited(pull(current));
        },
      );
    } catch (error, stackTrace) {
      debugPrint('conversation sync: could not start: $error\n$stackTrace');
    }
  }

  Future<void> stop() async {
    final messages = _messagesChannel;
    final members = _membersChannel;
    _messagesChannel = null;
    _membersChannel = null;
    _uid = null;
    for (final channel in [messages, members]) {
      if (channel == null) continue;
      try {
        await _supabase.client.removeChannel(channel);
      } catch (_) {}
    }
  }

  Future<void> _onRow(String uid, Map<String, dynamic> row) async {
    try {
      await ingestMessage(
        uid: uid,
        row: row,
        activeThreadId: _activeThreadOf?.call(),
        keyOf: _peerKeyOf,
      );
    } catch (error, stackTrace) {
      debugPrint('conversation sync: row skipped: $error\n$stackTrace');
    }
  }

  /// Reads this account's conversations from the server. Never throws: a pull
  /// that fails leaves the local cache exactly as it was.
  Future<SyncOutcome> pull(String uid) async {
    if (uid.isEmpty) return const SyncOutcome();
    try {
      await _supabase.ensureInitialized();
      if (!_supabase.isReady) return const SyncOutcome();
      final client = _supabase.client;
      final memberRows = await client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', uid);
      final remoteIds = [
        for (final row in memberRows as List)
          (row as Map)['conversation_id'] as String,
      ];
      if (remoteIds.isEmpty) return const SyncOutcome();
      final conversationRows = await client
          .from('conversations')
          .select('id, kind, title, last_message_at')
          .inFilter('id', remoteIds);
      final peerRows = await client
          .from('conversation_members')
          .select('conversation_id, user_id')
          .inFilter('conversation_id', remoteIds)
          .neq('user_id', uid);
      return await applySnapshot(
        uid: uid,
        conversationRows: [
          for (final row in conversationRows as List)
            Map<String, dynamic>.from(row as Map),
        ],
        peerRows: [
          for (final row in peerRows as List)
            Map<String, dynamic>.from(row as Map),
        ],
      );
    } catch (error, stackTrace) {
      debugPrint('conversation sync: pull failed: $error\n$stackTrace');
      return const SyncOutcome();
    }
  }

  /// Writes a server snapshot into the local cache. Split out of [pull] so the
  /// mapping is testable without a network.
  Future<SyncOutcome> applySnapshot({
    required String uid,
    required List<Map<String, dynamic>> conversationRows,
    required List<Map<String, dynamic>> peerRows,
  }) async {
    final peers = <String, String>{};
    for (final row in peerRows) {
      final conversationId = row['conversation_id'] as String?;
      final userId = row['user_id'] as String?;
      if (conversationId == null || userId == null) continue;
      peers.putIfAbsent(conversationId, () => userId);
    }
    var written = 0;
    var created = 0;
    for (final row in conversationRows) {
      final remoteId = row['id'] as String? ?? '';
      if (remoteId.isEmpty) continue;
      final kind = (row['kind'] as String?) ?? 'direct';
      // Communities keep their own screen and their own local ids.
      if (kind != 'direct' && kind != 'group') continue;
      final localId = localConversationId(
        kind: kind,
        remoteConversationId: remoteId,
        peerUid: peers[remoteId],
      );
      if (localId.isEmpty) continue;
      final existing = await _db.chatsDao.getConversation(uid, localId);
      final serverTitle = row['title'] as String? ?? '';
      var title = existing?.title ?? serverTitle;
      // A conversation that appeared before its profile was cached carries the
      // placeholder, not a name. Take the real name as soon as it arrives.
      final nameless = title.isEmpty || title == unknownNameLabel;
      if (kind == 'direct' && nameless) {
        final fetched = await _displayNameOf(uid, localId);
        title = fetched.isNotEmpty ? fetched : unknownNameLabel;
      } else if (kind == 'group' && title.isEmpty) {
        title = serverTitle.isNotEmpty ? serverTitle : untitledGroupLabel;
      }
      final remoteLastAt = _parseTime(row['last_message_at']);
      final localLastAt = existing?.lastMessageAt;
      final lastAt = remoteLastAt == null ||
              (localLastAt != null && localLastAt.isAfter(remoteLastAt))
          ? localLastAt
          : remoteLastAt;
      await _db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(localId),
          ownerUid: Value(uid),
          kind: Value(kind),
          title: Value(title.isEmpty ? localId : title),
          avatar: Value(existing?.avatar ?? ''),
          lastMessagePreview: Value(existing?.lastMessagePreview ?? ''),
          lastMessageAt: Value(lastAt),
          unreadCount: Value(existing?.unreadCount ?? 0),
          isPinned: Value(existing?.isPinned ?? false),
          isLocked: Value(existing?.isLocked ?? false),
          isMuted: Value(existing?.isMuted ?? false),
          metadataJson: Value(existing?.metadataJson ?? '{}'),
        ),
      );
      if (existing == null) {
        created++;
      } else {
        written++;
      }
      // The thread, the archive mirror and the mute mirror all find the
      // server row through this mapping.
      if (kind == 'direct') {
        await _db.settingsDao.setString('remote_conv_$localId', remoteId);
      }
    }
    return SyncOutcome(conversations: written + created, created: created);
  }

  /// `conversations.id` as this device names the conversation: a direct chat
  /// is keyed by the other person's uid, a group by `grp_<remote id>`.
  static String localConversationId({
    required String kind,
    required String remoteConversationId,
    String? peerUid,
  }) {
    if (kind == 'direct') return peerUid ?? '';
    if (kind == 'group') return 'grp_$remoteConversationId';
    return '';
  }

  /// Stores one `messages` row and touches its conversation. Returns false when
  /// the row was deliberately left alone (tombstone already applied, blocked
  /// sender, or the thread is open and handling its own rows).
  Future<bool> ingestMessage({
    required String uid,
    required Map<String, dynamic> row,
    Future<String?> Function(String peerUid)? keyOf,
    String? activeThreadId,
    bool countUnread = true,
  }) async {
    final id = row['id'] as String? ?? '';
    if (id.isEmpty || uid.isEmpty) return false;
    final senderUid = row['sender_id'] as String? ?? '';
    if (senderUid.isEmpty) return false;
    final isMe = senderUid == uid;
    final toId = row['to_id'] as String?;
    final isDirect = toId != null && toId.isNotEmpty;
    final remoteConversationId = row['conversation_id'] as String? ?? '';
    final localId = isDirect
        ? (isMe ? toId : senderUid)
        : localConversationId(
            kind: 'group',
            remoteConversationId: remoteConversationId,
          );
    if (localId.isEmpty) return false;
    // Defensive: the stream is already scoped by the row policies, and this
    // keeps it that way even if a policy later widens. A direct row is only
    // this user's if it is addressed to him or he wrote it.
    if (isDirect && !isMe && toId != uid) return false;
    // The open thread has its own subscription for this conversation and
    // already counts unread; a second write here would double it.
    if (activeThreadId != null && activeThreadId == localId) return false;

    // A row the sender deleted for everyone wins over anything held here.
    if (row['deleted_at'] != null) {
      await _db.messagesDao.markDeleted(uid, id);
      return false;
    }
    if (!isMe) {
      final contact = await _db.contactsDao.getContact(uid, senderUid);
      if (contact?.isBlocked ?? false) return false;
    }

    // A group row is this user's only if he is a member, and the only proof
    // this device holds is a conversation row that a pull created from
    // conversation_members. Ask the server once, then drop the row if the
    // membership still is not there.
    var existing = await _db.chatsDao.getConversation(uid, localId);
    if (existing == null && !isDirect) {
      await pull(uid);
      existing = await _db.chatsDao.getConversation(uid, localId);
      if (existing == null) return false;
    }

    Message? prior;
    try {
      prior = await _db.messagesDao.getMessage(uid, id);
    } catch (_) {}

    var type = row['type'] as String? ?? 'text';
    final stored = row['body'] as String? ?? '';
    var body = stored;
    var fileName = row['file_name'] as String?;
    var replyToId = row['reply_to_id'] as String?;
    String? fileKey;
    var unreadable = false;
    if (isSealedBody(stored)) {
      EnvelopePayload? opened;
      try {
        final peer = isMe ? (toId ?? '') : senderUid;
        final key = keyOf == null ? null : await keyOf(peer);
        opened = (key == null || key.isEmpty || _e2ee == null)
            ? null
            : await _e2ee.openBody(key, stored);
      } catch (_) {
        opened = null;
      }
      if (opened == null) {
        // Never overwrite a copy this device can already read.
        if (prior != null &&
            prior.body.isNotEmpty &&
            !attachmentSealedUnreadable(prior.metadataJson)) {
          return false;
        }
        unreadable = true;
        body = _sealedUnreadableLabel;
        fileName = null;
        replyToId = null;
      } else {
        type = opened.type.isEmpty ? type : opened.type;
        body = opened.body;
        fileName = opened.fileName ?? fileName;
        replyToId = opened.replyToId ?? replyToId;
        fileKey = opened.fileKey;
      }
    }

    final created =
        _parseTime(row['created_at'])?.toLocal() ?? DateTime.now();
    final media = <String, dynamic>{
      if (type == 'image' || type == 'file')
        'media_path': chatObjectPath(row['media_path'])
      else
        'mediaUrl': row['media_key'],
      if (fileKey != null) 'fileKey': fileKey,
      if (unreadable) 'sealed': true,
    };
    final rowMeta = row['metadata'];
    final maxViews = rowMeta is Map && rowMeta['max_views'] is int
        ? (rowMeta['max_views'] as int).clamp(0, 2).toInt()
        : 0;
    // Realtime can hand the same row back after it was opened.
    if (prior != null &&
        prior.maxViews > 0 &&
        prior.viewCount >= prior.maxViews) {
      return false;
    }

    final senderName = isMe
        ? null
        : (await _db.contactsDao.getContact(uid, senderUid))?.displayName;

    await _db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(id),
        ownerUid: Value(uid),
        conversationId: Value(localId),
        senderUid: Value(senderUid),
        senderName: Value(senderName ?? ''),
        type: Value(type),
        body: Value(body),
        fileName: Value(fileName),
        fileSizeBytes: Value(row['file_size_bytes'] as int?),
        durationMs: Value(row['duration_ms'] as int?),
        metadataJson: Value(jsonEncode(media)),
        replyToId: Value(replyToId),
        maxViews: Value(maxViews),
        deliveryStatus: Value(isMe ? 'sent' : 'delivered'),
        createdAt: Value(created),
      ),
    );

    final title = existing?.title ?? '';
    await _db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(localId),
        ownerUid: Value(uid),
        kind: Value(isDirect ? 'direct' : 'group'),
        title: Value(await _titleFor(uid, localId, isDirect, existing)),
        avatar: Value(existing?.avatar ?? ''),
        lastMessagePreview: Value(_previewFor(type, body)),
        lastMessageAt: Value(created),
        unreadCount: Value(countUnread && !isMe
            ? (existing?.unreadCount ?? 0) + 1
            : (existing?.unreadCount ?? 0)),
        isPinned: Value(existing?.isPinned ?? false),
        isLocked: Value(existing?.isLocked ?? false),
        isMuted: Value(existing?.isMuted ?? false),
      ),
    );
    if (isDirect && !isMe) {
      try {
        await _db.contactsDao.recordDailyActivity(uid, senderUid, created);
      } catch (_) {}
    }
    return true;
  }

  /// The public key a sealed body was written to, cached in contacts first.
  Future<String?> _peerKeyOf(String peerUid) async {
    if (peerUid.isEmpty) return null;
    final uid = _uid;
    if (uid == null) return null;
    final cached = await _db.contactsDao.getContact(uid, peerUid);
    if (cached != null && cached.identityKey.isNotEmpty) {
      return cached.identityKey;
    }
    final profileOf = _profileOf;
    if (profileOf == null) return null;
    final profile = await profileOf(uid, peerUid);
    final key = profile?['identityKey'] as String? ?? '';
    return key.isEmpty ? null : key;
  }

  /// The name a conversation is stored under. Never an internal id: a person
  /// reading his chat list cannot do anything with `8f3c...`.
  Future<String> _titleFor(
    String uid,
    String localId,
    bool isDirect,
    Conversation? existing,
  ) async {
    final current = existing?.title ?? '';
    if (current.isNotEmpty && current != unknownNameLabel) return current;
    if (!isDirect) return untitledGroupLabel;
    final name = await _displayNameOf(uid, localId);
    return name.isEmpty ? unknownNameLabel : name;
  }

  Future<String> _displayNameOf(String uid, String peerUid) async {
    final cached = await _db.contactsDao.getContact(uid, peerUid);
    final name = cached?.privateNickname ?? cached?.displayName ?? '';
    if (name.isNotEmpty) return name;
    final profileOf = _profileOf;
    if (profileOf == null) return '';
    try {
      final profile = await profileOf(uid, peerUid);
      return profile?['displayName'] as String? ?? '';
    } catch (_) {
      return '';
    }
  }

  /// The list preview, matching what the thread's own import writes.
  static String _previewFor(String type, String body) => switch (type) {
        'image' => '📷 Photo',
        'video' => '🎬 Video',
        'voice' => '🎤 Voice message',
        'file' => '📎 File',
        _ => body,
      };

  static DateTime? _parseTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;
}

/// What one pull did, for tests and for a status line.
class SyncOutcome {
  const SyncOutcome({this.conversations = 0, this.created = 0});

  final int conversations;
  final int created;
}

/// The conversation the user is looking at right now. The account-level
/// listener leaves that one alone; the thread's own subscription owns it.
final activeThreadProvider = StateProvider<String?>((ref) => null);

final conversationSyncProvider = Provider<ConversationSyncService>((ref) {
  return ConversationSyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(supabaseServiceProvider),
    profileOf: (myUid, peerUid) => ref
        .read(relayRepositoryProvider)
        .fetchAndCachePeerProfile(myUid, peerUid, forceRefresh: true),
    e2ee: ref.watch(e2eeServiceProvider),
    activeThreadOf: () => ref.read(activeThreadProvider),
  );
});
