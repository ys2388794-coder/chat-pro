import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/app_database.dart';
import '../supabase/supabase_service.dart';

/// Keeps the local conversation list in step with the server.
///
/// A direct conversation is shared state: the row in `conversations` and the
/// two rows in `conversation_members` belong to both people, not to the phone
/// that created them. The list each person sees is the local `conversations`
/// table, so until this service existed a chat opened on one phone was
/// invisible on the other one until that person happened to open the same
/// thread by hand.
///
/// Two paths fill that gap:
///   * [syncNow] pulls every direct conversation the signed-in user is a
///     member of and writes the local rows that are missing. It runs when the
///     app starts and on pull-to-refresh.
///   * A Realtime listener on `conversation_members` fires the moment the
///     other person starts a chat. While that conversation has no message yet
///     it is only a pending shell, so the service watches that conversation's
///     `messages` until the first message lands and then writes the local row.
///
/// A conversation with no message at all is never written locally: opening a
/// chat screen must not put an empty row in the other person's list.
class ConversationSyncService {
  ConversationSyncService({
    required SupabaseService supabase,
    required AppDatabase db,
  })  : _supabase = supabase,
        _db = db;

  final SupabaseService _supabase;
  final AppDatabase _db;

  RealtimeChannel? _membersChannel;
  final Map<String, RealtimeChannel> _pendingChannels = {};

  /// conversation id -> the other member's uid, resolved once per run.
  final Map<String, String> _peerByConversation = {};

  String? _uid;
  bool _syncing = false;

  /// Creates the local rows for every direct conversation this user is a
  /// member of. Returns how many rows were created. Never throws: a sync that
  /// cannot reach the backend leaves the list exactly as it was.
  Future<int> syncNow(String uid) async {
    if (_syncing) return 0;
    _syncing = true;
    try {
      await _supabase.ensureInitialized();
      final client = _supabase.client;

      final memberships = await client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', uid);
      final ids = <String>{};
      for (final row in memberships as List) {
        final id = (row as Map)['conversation_id'] as String?;
        if (id != null) ids.add(id);
      }
      if (ids.isEmpty) return 0;

      // Most recently active first, so a device that has been away for a
      // while fills the top of the list even if the pull is cut short.
      final conversations = await client
          .from('conversations')
          .select('id, kind')
          .inFilter('id', ids.toList())
          .order('last_message_at', ascending: false)
          .limit(80);

      var created = 0;
      for (final row in conversations as List) {
        final conv = Map<String, dynamic>.from(row as Map);
        if (conv['kind'] != 'direct') continue;
        final id = conv['id'] as String?;
        if (id == null) continue;
        if (await _applyDirectConversation(uid, id)) created++;
      }
      return created;
    } catch (error, stackTrace) {
      SupabaseService.reportFailure(
        error,
        stackTrace,
        step: 'conversationSync',
      );
      return 0;
    } finally {
      _syncing = false;
    }
  }

  /// Starts the listener for [uid] and runs one pull. Safe to call again for
  /// the same user; a different user replaces the previous listener.
  void start(String uid) {
    if (_uid == uid && _membersChannel != null) return;
    stop();
    _uid = uid;
    unawaited(_start(uid));
  }

  Future<void> _start(String uid) async {
    try {
      await _supabase.ensureInitialized();
      if (_uid != uid) return;
      _subscribeMembers(uid);
      await syncNow(uid);
    } catch (error, stackTrace) {
      debugPrint('Conversation sync unavailable: $error');
      SupabaseService.reportFailure(
        error,
        stackTrace,
        step: 'conversationSyncStart',
      );
    }
  }

  void _subscribeMembers(String uid) {
    _membersChannel = _supabase.client.channel('conv-sync-members-$uid')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'conversation_members',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: uid,
        ),
        callback: (payload) {
          final conversationId = payload.newRecord['conversation_id'] as String?;
          if (conversationId == null) return;
          unawaited(_watchPendingConversation(uid, conversationId));
        },
      )
      ..subscribe();
  }

  /// A membership row appeared for this user: either they just created the
  /// chat themselves, or the other person did. In the second case the local
  /// row is written as soon as the conversation carries a message.
  Future<void> _watchPendingConversation(
    String uid,
    String conversationId,
  ) async {
    if (_uid != uid || _pendingChannels.containsKey(conversationId)) return;
    try {
      final peerUid =
          _peerByConversation[conversationId] ?? await _peerFor(uid, conversationId);
      if (peerUid == null || peerUid == uid) return;
      _peerByConversation[conversationId] = peerUid;
      // Already visible on this device: nothing to add.
      if (await _db.chatsDao.getConversation(uid, peerUid) != null) return;
      // The message may already have landed before this event was processed.
      if (await _applyDirectConversation(uid, conversationId)) return;

      final channel = _supabase.client.channel('conv-sync-$conversationId')
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            final senderUid = payload.newRecord['sender_id'] as String?;
            if (senderUid == uid) return;
            unawaited(_settlePending(uid, conversationId));
          },
        )
        ..subscribe();
      _pendingChannels[conversationId] = channel;
    } catch (error, stackTrace) {
      debugPrint('Conversation sync could not watch a new chat: $error');
      SupabaseService.reportFailure(
        error,
        stackTrace,
        step: 'conversationSyncWatch',
        userId: uid,
        conversationId: conversationId,
      );
    }
  }

  Future<void> _settlePending(String uid, String conversationId) async {
    if (!await _applyDirectConversation(uid, conversationId)) return;
    final channel = _pendingChannels.remove(conversationId);
    if (channel == null) return;
    try {
      await _supabase.client.removeChannel(channel);
    } catch (_) {}
  }

  /// Writes (or refreshes) the local row for one direct conversation.
  /// Returns true when a row was created for the first time.
  Future<bool> _applyDirectConversation(
    String uid,
    String conversationId,
  ) async {
    final peerUid = _peerByConversation[conversationId] ??
        await _peerFor(uid, conversationId);
    if (peerUid == null || peerUid == uid) return false;
    _peerByConversation[conversationId] = peerUid;

    final existing = await _db.chatsDao.getConversation(uid, peerUid);
    final lastMessage = await _newestMessage(conversationId);
    if (lastMessage == null) return false;
    final at = conversationTimeFrom(lastMessage['created_at']);
    if (at == null) return false;
    final known = existing?.lastMessageAt;
    if (existing != null && known != null && !at.isAfter(known)) return false;

    Map<String, dynamic>? profile;
    if (existing == null || existing.title.trim().isEmpty) {
      profile = await _profile(peerUid);
    }
    final unread = existing?.unreadCount ?? await _unreadFromPeer(conversationId, peerUid);

    await _db.chatsDao.upsertConversation(
      directConversationCompanion(
        ownerUid: uid,
        peerUid: peerUid,
        profile: profile,
        lastMessage: lastMessage,
        existing: existing,
        unreadCount: unread,
      ),
    );
    // Keep the local <-> server mapping the chat screen and the archive/mute
    // actions read, so opening the chat reuses this conversation.
    await _db.settingsDao.setString('remote_conv_$peerUid', conversationId);
    return existing == null;
  }

  Future<String?> _peerFor(String uid, String conversationId) async {
    try {
      final rows = await _supabase.client
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', conversationId)
          .neq('user_id', uid)
          .limit(1);
      for (final row in rows as List) {
        final id = (row as Map)['user_id'] as String?;
        if (id != null && id != uid) return id;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _newestMessage(String conversationId) async {
    try {
      final rows = await _supabase.client
          .from('messages')
          .select('id, sender_id, type, body, created_at')
          .eq('conversation_id', conversationId)
          .order('created_at', ascending: false)
          .limit(1);
      final list = rows as List;
      if (list.isEmpty) return null;
      return Map<String, dynamic>.from(list.first as Map);
    } catch (_) {
      return null;
    }
  }

  Future<int> _unreadFromPeer(String conversationId, String peerUid) async {
    try {
      final rows = await _supabase.client
          .from('messages')
          .select('id')
          .eq('conversation_id', conversationId)
          .eq('sender_id', peerUid)
          .limit(200);
      return (rows as List).length;
    } catch (_) {
      // The conversation is new to this device; one unread is the honest floor.
      return 1;
    }
  }

  Future<Map<String, dynamic>?> _profile(String peerUid) async {
    try {
      final row = await _supabase.client
          .from('profiles')
          .select('id, username, display_name, avatar_url')
          .eq('id', peerUid)
          .maybeSingle();
      if (row == null) return null;
      return Map<String, dynamic>.from(row);
    } catch (_) {
      return null;
    }
  }

  void stop() {
    final members = _membersChannel;
    _membersChannel = null;
    final pending = _pendingChannels.values.toList();
    _pendingChannels.clear();
    _peerByConversation.clear();
    _uid = null;
    if (!_supabase.isReady) return;
    final client = _supabase.client;
    if (members != null) unawaited(client.removeChannel(members));
    for (final channel in pending) {
      unawaited(client.removeChannel(channel));
    }
  }
}

/// The local row for a direct conversation, built from server data without
/// losing what this device already knows (pinned, locked, muted, a private
/// nickname).
@visibleForTesting
ConversationsCompanion directConversationCompanion({
  required String ownerUid,
  required String peerUid,
  required Map<String, dynamic>? profile,
  required Map<String, dynamic>? lastMessage,
  required Conversation? existing,
  required int unreadCount,
}) {
  final displayName = (profile?['display_name'] as String?)?.trim() ?? '';
  final avatar = (profile?['avatar_url'] as String?)?.trim() ?? '';
  final existingTitle = existing?.title.trim() ?? '';
  final existingAvatar = existing?.avatar.trim() ?? '';
  return ConversationsCompanion(
    id: Value(peerUid),
    ownerUid: Value(ownerUid),
    kind: const Value('direct'),
    title: Value(existingTitle.isNotEmpty
        ? existing!.title
        : (displayName.isNotEmpty ? displayName : 'Chat')),
    avatar: Value(existingAvatar.isNotEmpty
        ? existing!.avatar
        : (avatar.isNotEmpty ? avatar : '💬')),
    lastMessagePreview: Value(conversationPreviewFor(lastMessage)),
    lastMessageAt: Value(conversationTimeFrom(lastMessage?['created_at'])),
    unreadCount: Value(unreadCount),
    isPinned: Value(existing?.isPinned ?? false),
    isLocked: Value(existing?.isLocked ?? false),
    isMuted: Value(existing?.isMuted ?? false),
  );
}

/// The one-line preview the list shows for a server message row.
@visibleForTesting
String conversationPreviewFor(Map<String, dynamic>? row) {
  if (row == null) return '';
  final type = row['type'] as String? ?? 'text';
  final body = row['body'] as String? ?? '';
  final label = switch (type) {
    'voice' => '🎤 Voice message',
    'video_note' => '🎥 Video note',
    'image' => '📷 Photo',
    'video' => '🎬 Video',
    'file' || 'file_offer' => '📎 File attachment',
    'location' => '📍 Live location',
    'sticker' => '💟 Sticker',
    'gif' => 'GIF',
    _ => body,
  };
  return label.length > 90 ? '${label.substring(0, 90)}…' : label;
}

/// Server timestamps arrive as UTC ISO strings; the local table stores local
/// time, the same as every other write in the app.
@visibleForTesting
DateTime? conversationTimeFrom(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

final conversationSyncServiceProvider =
    Provider<ConversationSyncService>((ref) {
  final service = ConversationSyncService(
    supabase: ref.watch(supabaseServiceProvider),
    db: ref.watch(appDatabaseProvider),
  );
  ref.onDispose(service.stop);
  return service;
});
