import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/user_friendly_error.dart';
import 'supabase_service.dart';

/// Reads one page of group messages starting at [from].
typedef GroupPage = Future<List<Map<String, dynamic>>> Function(
  int from,
  int count,
);

/// A send the server refused for a reason that retrying will not fix.
///
/// The case today is a direct message that reaches the server with no
/// recipient: the database raises `direct_message_needs_recipient`, and the
/// same payload fails the same way every time. Callers should show it and
/// stop, not queue the message for another attempt.
class MessageRejectedException extends UserFacingException {
  const MessageRejectedException()
      : super(
          english: 'This message was not sent. Open the chat and try again.',
          arabic: 'لم تُرسل الرسالة. افتح المحادثة وحاول مرة أخرى.',
        );
}

/// Direct (1-on-1) conversations on Supabase Postgres:
/// `conversations` + `conversation_members` + `messages`.
///
/// The server is a delivery queue, not a history store. A row lives in
/// `messages` only until the receiving device has committed it to its own
/// store and acknowledged it (`ack_message`), after which the server purges
/// it. History therefore comes from the local Drift store; the network is
/// used for two things only: handing a new message over, and draining what
/// was handed to this device.
///
/// Opening a chat still creates/fetches the direct conversation and both
/// membership rows, so a peer has somewhere to address a message.
class SupabaseChatService {
  SupabaseChatService(this._supabase);

  final SupabaseService _supabase;

  SupabaseClient get _client => _supabase.client;

  /// Conversation kind per conversation id (`direct`, `group`, `community`).
  final Map<String, String> _kindCache = {};

  /// The other member of a direct conversation, keyed by conversation id.
  final Map<String, String> _peerCache = {};

  /// Remembers a peer the caller already knows, so a send does not pay a
  /// membership round trip for it.
  void rememberPeer(String conversationId, String peerUid) {
    if (conversationId.isEmpty || peerUid.isEmpty) return;
    _peerCache[conversationId] = peerUid;
  }

  static bool isUuid(String value) => RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);

  /// The row inserted for one message.
  ///
  /// [toId] is the other member of a direct conversation. The delivery-queue
  /// policy rejects a direct insert without it, which is why [sendMessage]
  /// resolves it before inserting. Group and community messages have no
  /// single recipient, so they are inserted without one.
  static Map<String, dynamic> buildMessageInsert({
    required String conversationId,
    required String senderId,
    required String type,
    required String body,
    String? toId,
    String? mediaUrl,
    String? fileName,
    int? fileSizeBytes,
    int? durationMs,
    String? replyToId,
    Map<String, dynamic>? metadata,
  }) {
    return {
      'conversation_id': conversationId,
      'sender_id': senderId,
      if (toId != null && toId.isNotEmpty) 'to_id': toId,
      'type': type,
      'body': body,
      if (mediaUrl != null) 'media_key': mediaUrl,
      if (fileName != null) 'file_name': fileName,
      if (fileSizeBytes != null) 'file_size_bytes': fileSizeBytes,
      if (durationMs != null) 'duration_ms': durationMs,
      if (replyToId != null && isUuid(replyToId)) 'reply_to_id': replyToId,
      if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
    };
  }

  /// The single recipient of a direct conversation, or null for a group or
  /// community conversation (which carry no `to_id`).
  ///
  /// An [explicit] uid from the caller wins and is remembered. Otherwise the
  /// conversation kind and its members are read once per conversation and
  /// cached, so only the first send pays for the lookup.
  Future<String?> recipientFor({
    required String conversationId,
    required String myUid,
    String? explicit,
  }) async {
    if (explicit != null && explicit.isNotEmpty && explicit != myUid) {
      rememberPeer(conversationId, explicit);
      return explicit;
    }
    final cached = _peerCache[conversationId];
    if (cached != null && cached.isNotEmpty && cached != myUid) return cached;

    var kind = _kindCache[conversationId];
    if (kind == null) {
      final conv = await _client
          .from('conversations')
          .select('kind')
          .eq('id', conversationId)
          .maybeSingle();
      kind = (conv?['kind'] as String?) ?? '';
      // An unknown conversation is left to the insert to reject: guessing a
      // recipient would address the message to the wrong person.
      if (kind.isEmpty) return null;
      _kindCache[conversationId] = kind;
    }
    if (kind != 'direct') return null;

    final rows = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', conversationId);
    final peer = pickPeer(rows as List, myUid);
    if (peer != null) _peerCache[conversationId] = peer;
    return peer;
  }

  /// True when [error] is the server refusing a direct message that carries
  /// no recipient. Postgres names the check `direct_message_needs_recipient`.
  static bool isMissingRecipient(Object error) =>
      error.toString().contains('direct_message_needs_recipient');

  /// The other member in a membership row list, or null when there is none.
  ///
  /// Never returns [myUid]: addressing a message to yourself would put it in
  /// your own queue and never reach the peer.
  static String? pickPeer(List<dynamic> members, String myUid) {
    for (final row in members) {
      if (row is! Map) continue;
      final uid = row['user_id'] as String?;
      if (uid != null && uid.isNotEmpty && uid != myUid) return uid;
    }
    return null;
  }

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
          if (conv != null && conv['kind'] == 'direct') {
            // Known here for free: a send can address the row without a
            // second membership read.
            _kindCache[convId] = 'direct';
            rememberPeer(convId, peerUid);
            return convId;
          }
        }
      }

      final created = await _client
          .from('conversations')
          .insert({'kind': 'direct', 'created_by': myUid, 'title': ''})
          .select('id')
          .single();
      final convId = created['id'] as String;
      _kindCache[convId] = 'direct';
      rememberPeer(convId, peerUid);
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

  /// Reads the delivery queue for one conversation: the rows addressed to
  /// [myUid] that this device has not acknowledged yet, oldest first.
  ///
  /// This is not a history read. The server deletes a row as soon as it is
  /// acknowledged, so anything still here is undelivered; history comes from
  /// the local store. Pass a larger [limit] or drain again to take more than
  /// one page.
  Future<List<Map<String, dynamic>>> fetchUndelivered({
    required String conversationId,
    required String myUid,
    int limit = 100,
  }) async {
    await _supabase.ensureInitialized();
    try {
      final rows = await _client
          .from('messages')
          .select()
          .eq('conversation_id', conversationId)
          .eq('to_id', myUid)
          .order('created_at', ascending: true)
          .limit(limit);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'fetchUndelivered',
        userId: myUid,
        conversationId: conversationId,
      );
      throw BackendUnavailableException('Supabase fetchUndelivered failed: $e');
    }
  }

  /// The old history read. Kept so callers that have not moved to the local
  /// store still compile; it answers with the undelivered queue for [myUid],
  /// and with nothing at all when the caller has no uid to address the queue
  /// with. New code calls [fetchUndelivered] to deliver and reads history from
  /// the Drift store.
  Future<List<Map<String, dynamic>>> fetchMessages(
    String conversationId, {
    int limit = 100,
    String? myUid,
  }) async {
    if (myUid == null || myUid.isEmpty) {
      debugPrint(
        'fetchMessages($conversationId): no uid, so no delivery queue to '
        'read; history is served by the local store.',
      );
      return const [];
    }
    return fetchUndelivered(
      conversationId: conversationId,
      myUid: myUid,
      limit: limit,
    );
  }

  /// Catches a group thread up from the server.
  ///
  /// A group row has no `to_id`, so it has no per-recipient queue entry and
  /// nothing to acknowledge. Groups are read by conversation and by time
  /// instead: rows newer than [after], oldest first. Pass the `created_at` of
  /// the newest row the device already holds, which is the server's own clock,
  /// so a second catch-up does not re-read what is already stored.
  ///
  /// Direct chats do not use this; their rows are addressed to a device and
  /// drained through [fetchUndelivered].
  Future<List<Map<String, dynamic>>> fetchGroupSince({
    required String conversationId,
    DateTime? after,
    int pageSize = 200,
    int maxPages = 5,
  }) async {
    await _supabase.ensureInitialized();
    try {
      return await walkPages(
        (from, count) async {
          final filter = _client
              .from('messages')
              .select()
              .eq('conversation_id', conversationId);
          final scoped = after == null
              ? filter
              : filter.gt('created_at', after.toUtc().toIso8601String());
          // Paged by offset rather than by the last created_at, so two
          // messages sharing a timestamp cannot make one of them invisible.
          final rows = await scoped
              .order('created_at', ascending: true)
              .range(from, from + count - 1);
          return (rows as List)
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList();
        },
        pageSize: pageSize,
        maxPages: maxPages,
      );
    } catch (e, st) {
      SupabaseService.reportFailure(
        e, st,
        step: 'fetchGroupSince',
        conversationId: conversationId,
      );
      throw BackendUnavailableException('Supabase fetchGroupSince failed: $e');
    }
  }

  /// Reads pages until a short page arrives, capped at [maxPages].
  ///
  /// A busy group comes back a full page at a time, so one round trip is not
  /// enough; an endless one would hold the screen, hence the cap. Static so
  /// the rule can be tested without a live client.
  static Future<List<Map<String, dynamic>>> walkPages(
    GroupPage fetchPage, {
    int pageSize = 200,
    int maxPages = 5,
  }) async {
    final collected = <Map<String, dynamic>>[];
    for (var page = 0; page < maxPages; page++) {
      final rows = await fetchPage(collected.length, pageSize);
      collected.addAll(rows);
      if (rows.length < pageSize) break;
    }
    return collected;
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
  ///
  /// INSERT only, deliberately. The server purges a row when the receiving
  /// device acknowledges it, so a DELETE subscription would delete the local
  /// copy of a message the device has just stored. Updates are not
  /// subscribed either: a message body never changes after it is queued.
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

  /// Inserts a message into the delivery queue and bumps the conversation's
  /// last_message_at.
  ///
  /// A direct message is addressed with `to_id`, the other member; the policy
  /// rejects a direct insert that has none. Pass [toId] when the caller knows
  /// the peer, otherwise it is resolved from the conversation's members.
  Future<Map<String, dynamic>> sendMessage({
    required String conversationId,
    required String senderId,
    required String type,
    required String body,
    String? toId,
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
      final toIdResolved = await recipientFor(
        conversationId: conversationId,
        myUid: senderId,
        explicit: toId,
      );
      final inserted = await _client
          .from('messages')
          .insert(buildMessageInsert(
            conversationId: conversationId,
            senderId: senderId,
            toId: toIdResolved,
            type: type,
            body: body,
            mediaUrl: mediaUrl,
            fileName: fileName,
            fileSizeBytes: fileSizeBytes,
            durationMs: durationMs,
            replyToId: replyToId,
            metadata: metadata,
          ))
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
      if (isMissingRecipient(e)) {
        // A permanent refusal, not a transient one: the row has nobody to go
        // to, so an unchanged retry fails identically.
        throw const MessageRejectedException();
      }
      throw BackendUnavailableException('Supabase sendMessage failed: $e');
    }
  }
}

final supabaseChatServiceProvider = Provider<SupabaseChatService>((ref) {
  return SupabaseChatService(ref.watch(supabaseServiceProvider));
});
