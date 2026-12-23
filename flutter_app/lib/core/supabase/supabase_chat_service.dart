import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/user_friendly_error.dart';
import '../crypto/e2ee_service.dart';
import '../crypto/message_envelope.dart';
import '../network/relay_repository.dart' show e2eeServiceProvider;
import 'supabase_service.dart';

/// Direct (1-on-1) conversations on Supabase Postgres:
/// `conversations` + `conversation_members` + `messages`, with Realtime
/// delivery. Opening a chat creates/fetches the direct conversation and
/// both membership rows; sending inserts into `messages` and bumps
/// `conversations.last_message_at`.
class SupabaseChatService {
  SupabaseChatService(this._supabase, this._e2ee);

  final SupabaseService _supabase;
  final E2eeService _e2ee;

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

  /// Pushes one message to every other member of a conversation. Best-effort:
  /// a push failure never fails a send, and a big group cannot turn one send
  /// into an unbounded storm.
  Future<void> _notifyConversationMembers({
    required String conversationId,
    required String senderId,
    String? senderName,
    String? messageType,
  }) async {
    try {
      final rows = await _client
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', conversationId)
          .limit(pushFanOutCap + 1);
      final targets = groupPushTargets(
        memberUids: [
          for (final row in rows as List) (row as Map)['user_id'] as String,
        ],
        senderId: senderId,
      );
      for (final uid in targets) {
        unawaited(_supabase.notifyPeerPush(
          peerUid: uid,
          kind: 'message',
          senderId: senderId,
          senderName: senderName,
          messageType: messageType,
          conversationId: conversationId,
        ));
      }
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'notifyConversationMembers',
        userId: senderId,
        conversationId: conversationId,
      );
    }
  }

  /// How many members one send will push to. A group bigger than this still
  /// gets its messages; the extra members rely on the account-level sync.
  static const int pushFanOutCap = 50;

  /// Who to notify about a group message: every member but the sender, once
  /// each, capped. Pure so it can be tested without a network.
  static List<String> groupPushTargets({
    required Iterable<String> memberUids,
    required String senderId,
    int max = pushFanOutCap,
  }) {
    final seen = <String>{};
    final out = <String>[];
    for (final uid in memberUids) {
      if (uid.isEmpty || uid == senderId || !seen.add(uid)) continue;
      out.add(uid);
      if (out.length >= max) break;
    }
    return out;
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

    /// Direct chats: the recipient of this row. The queue policy on
    /// `messages` requires it, and it is what makes a direct row readable by
    /// exactly two people.
    String? toUid,

    /// The recipient's published X25519 key. When present the body is sealed
    /// to it and the row carries no readable text at all.
    String? peerPublicKey,

    /// Base64 32-byte key of the sealed attachment, carried inside the
    /// sealed body rather than in a column.
    String? fileKey,

    /// Storage object path of a sealed attachment (no public URL exists for
    /// ciphertext; the reader signs the path itself).
    String? mediaPath,
    /// Optional jsonb stored in messages.metadata, e.g. {'max_views': 1}.
    Map<String, dynamic>? metadata,
    // Opt-in only: the composer keeps this UUID across all attempts.
    String? attachmentId,
    String? attachmentPath,
    void Function()? checkAttachment,
  }) async {
    await _supabase.ensureInitialized();
    try {
      if (attachmentId != null && (attachmentPath == null ||
          !RegExp('^chats/${RegExp.escape(senderId)}/${RegExp.escape(attachmentId)}'
              r'(?:\.[a-z0-9]{1,12})?$').hasMatch(attachmentPath))) {
        throw ArgumentError('Invalid queued attachment path');
      }
      // public.messages is a delivery queue: a direct row must name its
      // recipient (messages_insert checks to_id). The push recipient is the
      // same person; toUid stays available for callers that want to be
      // explicit.
      final recipient = toUid ?? notifyPeerUid;
      // A direct chat seals the body: the text, the file name, the file key
      // and the reply target all travel inside the envelope, so the row holds
      // no readable content. Group rows stay plain until sender keys land;
      // nothing in the app claims otherwise for a group.
      final sealed = peerPublicKey != null && peerPublicKey.isNotEmpty;
      final storedBody = sealed
          ? await _e2ee.sealBody(
              peerPublicKey,
              EnvelopePayload(
                type: type,
                body: body,
                replyToId: replyToId,
                meta: metadata ?? const <String, dynamic>{},
                fileName: fileName,
                fileKey: fileKey,
              ),
            )
          : body;
      final payload = {
        if (attachmentId != null) 'id': attachmentId,
        'conversation_id': conversationId,
        'sender_id': senderId,
        if (recipient != null && recipient.isNotEmpty && recipient != senderId)
          'to_id': recipient,
        'type': type,
        'body': storedBody,
        if (attachmentId != null) ...{
          // Both columns are part of the same insert and recovery comparison.
          'media_path': attachmentPath,
          'media_key': attachmentPath,
        } else if (mediaPath != null) ...{
          'media_path': mediaPath,
          'media_key': mediaPath,
        } else if (mediaUrl != null) 'media_key': mediaUrl,
        if (!sealed && fileName != null) 'file_name': fileName,
        if (fileSizeBytes != null) 'file_size_bytes': fileSizeBytes,
        if (durationMs != null) 'duration_ms': durationMs,
        if (!sealed && replyToId != null && isUuid(replyToId)) 'reply_to_id': replyToId,
        if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
      };
      Future<Map<String, dynamic>?> recover() async {
        final row = await _client.from('messages').select()
            .eq('id', attachmentId!).maybeSingle();
        if (row == null) return null;
        // Compare only the structural columns. A sealed body is different on
        // every attempt (fresh nonce), so comparing it would turn a legitimate
        // retry into a fake collision.
        const stable = <String>{
          'conversation_id',
          'sender_id',
          'type',
          'to_id',
          'media_path',
          'media_key',
          'file_size_bytes',
          'duration_ms',
        };
        final meta = row['metadata'];
        if (payload.entries.any(
              (e) => stable.contains(e.key) && row[e.key] != e.value,
            ) ||
            (meta is Map ? meta['max_views'] : null) != metadata?['max_views']) {
          throw StateError('Attachment ID belongs to a different send');
        }
        return row;
      }

      // An earlier insert may have succeeded even if its response or the
      // conversation bump failed. Never upsert over another sender's row.
      Map<String, dynamic>? inserted;
      var fresh = false;
      if (attachmentId != null) {
        checkAttachment?.call();
        inserted = await recover();
        // The lookup can outlive a timed-out or disposed queue slot.
        checkAttachment?.call();
      }
      if (inserted == null) {
        try {
          inserted = await _client.from('messages').insert(payload).select().single();
          fresh = true;
        } on PostgrestException catch (e) {
          if (attachmentId == null || e.code != '23505') rethrow;
          inserted = await recover();
          if (inserted == null) rethrow;
        }
      }
      if (fresh) {
        final pushedTo =
            recipient != null && recipient.isNotEmpty && recipient != senderId
                ? recipient
                : null;
        if (pushedTo != null) {
          unawaited(_supabase.notifyPeerPush(
            peerUid: pushedTo,
            kind: 'message',
            senderId: senderId,
            senderName: senderName,
            messageType: type,
            conversationId: conversationId,
          ));
        } else {
          // A group row carries no recipient (`messages_queue_guard` rejects
          // one), so its recipients are the conversation's members. Without
          // this a group message reached nobody at all.
          unawaited(_notifyConversationMembers(
            conversationId: conversationId,
            senderId: senderId,
            senderName: senderName,
            messageType: type,
          ));
        }
      }
      await _client
          .from('conversations')
          .update({'last_message_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', conversationId);
      return Map<String, dynamic>.from(inserted);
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
  return SupabaseChatService(
    ref.watch(supabaseServiceProvider),
    ref.watch(e2eeServiceProvider),
  );
});
