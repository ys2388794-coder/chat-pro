import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/user_friendly_error.dart';
import 'supabase_service.dart';

/// Direct (1-on-1) conversations on Supabase Postgres:
/// `conversations` + `conversation_members` + `messages`, with Realtime
/// delivery. Opening a chat creates/fetches the direct conversation and
/// both membership rows; sending inserts into `messages` and bumps
/// `conversations.last_message_at`.
class SupabaseChatService {
  SupabaseChatService(this._supabase);

  final SupabaseService _supabase;

  SupabaseClient get _client => _supabase.client;

  static bool isUuid(String value) => RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);

  /// Returns the direct conversation id for (me, peer), creating the
  /// conversation + both member rows when they don't exist yet.
  Future<String> ensureDirectConversation({
    required String myUid,
    required String peerUid,
  }) async {
    await _supabase.ensureInitialized();
    try {
      final myMemberships = await _client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', myUid);
      final myConvIds = (myMemberships as List)
          .map((r) => (r as Map)['conversation_id'] as String)
          .toList();

      if (myConvIds.isNotEmpty) {
        final peerMemberships = await _client
            .from('conversation_members')
            .select('conversation_id')
            .eq('user_id', peerUid)
            .inFilter('conversation_id', myConvIds);
        for (final row in peerMemberships as List) {
          final convId = (row as Map)['conversation_id'] as String;
          final conv = await _client
              .from('conversations')
              .select('id, kind')
              .eq('id', convId)
              .maybeSingle();
          if (conv != null && conv['kind'] == 'direct') return convId;
        }
      }

      final created = await _client
          .from('conversations')
          .insert({'kind': 'direct', 'created_by': myUid, 'title': ''})
          .select('id')
          .single();
      final convId = created['id'] as String;
      await _client.from('conversation_members').insert([
        {'conversation_id': convId, 'user_id': myUid, 'role': 'member'},
        {'conversation_id': convId, 'user_id': peerUid, 'role': 'member'},
      ]);
      return convId;
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'ensureDirectConversation',
        userId: myUid,
      );
      throw BackendUnavailableException(
          'Supabase ensureDirectConversation failed: $e');
    }
  }

  /// Loads the most recent [limit] messages, oldest → newest.
  Future<List<Map<String, dynamic>>> fetchMessages(
    String conversationId, {
    int limit = 100,
  }) async {
    await _supabase.ensureInitialized();
    try {
      final rows = await _client
          .from('messages')
          .select()
          .eq('conversation_id', conversationId)
          .order('created_at', ascending: false)
          .limit(limit);
      final list = (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      return list.reversed.toList();
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'fetchMessages',
        conversationId: conversationId,
      );
      throw BackendUnavailableException('Supabase fetchMessages failed: $e');
    }
  }

  /// Streams every newly inserted message row in [conversationId] as it
  /// lands via Supabase Realtime (Postgres changes). Backed by the same
  /// channel as [subscribeToMessages]; cancel the subscription to close.
  Stream<Map<String, dynamic>> watchMessages(String conversationId) {
    late StreamController<Map<String, dynamic>> controller;
    RealtimeChannel? channel;
    controller = StreamController<Map<String, dynamic>>(
      onListen: () {
        channel = subscribeToMessages(conversationId, (row) {
          if (!controller.isClosed) controller.add(row);
        });
      },
      onCancel: () async {
        final ch = channel;
        if (ch != null) await unsubscribe(ch);
      },
    );
    return controller.stream;
  }

  /// Subscribes to new messages in [conversationId] via Supabase Realtime.
  RealtimeChannel subscribeToMessages(
    String conversationId,
    void Function(Map<String, dynamic> row) onInsert,
  ) {
    final channel = _client.channel('conv-messages-$conversationId')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'conversation_id',
          value: conversationId,
        ),
        callback: (payload) => onInsert(payload.newRecord),
      )
      ..subscribe();
    return channel;
  }

  Future<void> unsubscribe(RealtimeChannel channel) async {
    try {
      await _client.removeChannel(channel);
    } catch (_) {}
  }

  /// Inserts a message and bumps the conversation's last_message_at.
  Future<Map<String, dynamic>> sendMessage({
    required String conversationId,
    required String senderId,
    required String type,
    required String body,
    String? mediaUrl,
    String? fileName,
    int? fileSizeBytes,
    int? durationMs,
    String? replyToId,
    String? notifyPeerUid,
    String? senderName,
    /// Optional jsonb stored in messages.metadata, e.g. {'max_views': 1}.
    Map<String, dynamic>? metadata,
  }) async {
    await _supabase.ensureInitialized();
    try {
      final inserted = await _client
          .from('messages')
          .insert({
            'conversation_id': conversationId,
            'sender_id': senderId,
            'type': type,
            'body': body,
            if (mediaUrl != null) 'media_key': mediaUrl,
            if (fileName != null) 'file_name': fileName,
            if (fileSizeBytes != null) 'file_size_bytes': fileSizeBytes,
            if (durationMs != null) 'duration_ms': durationMs,
            if (replyToId != null && isUuid(replyToId)) 'reply_to_id': replyToId,
            if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
          })
          .select()
          .single();
      if (notifyPeerUid != null && notifyPeerUid != senderId) {
        unawaited(_supabase.notifyPeerPush(
          peerUid: notifyPeerUid,
          kind: 'message',
          senderId: senderId,
          senderName: senderName,
          messageType: type,
          body: body,
          conversationId: conversationId,
        ));
      }
      await _client
          .from('conversations')
          .update({'last_message_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', conversationId);
      return Map<String, dynamic>.from(inserted as Map);
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'sendMessage',
        userId: senderId,
        conversationId: conversationId,
      );
      throw BackendUnavailableException('Supabase sendMessage failed: $e');
    }
  }
}

final supabaseChatServiceProvider = Provider<SupabaseChatService>((ref) {
  return SupabaseChatService(ref.watch(supabaseServiceProvider));
});
