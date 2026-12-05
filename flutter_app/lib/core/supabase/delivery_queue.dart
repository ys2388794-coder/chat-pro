import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'supabase_chat_service.dart';
import 'supabase_service.dart';

/// One call to the server's `ack_message(p_message_id)` function.
typedef AckCall = Future<bool> Function(String messageId);

/// Reads the undelivered rows for one conversation, oldest first.
typedef UndeliveredFetch = Future<List<Map<String, dynamic>>> Function(
  String conversationId,
  String myUid,
  int limit,
);

/// Writes one delivered row into the device's own store.
///
/// The future must complete only after the write is committed: the queue
/// acknowledges a row the moment this returns, and the server deletes it.
typedef DeliveredStore = Future<void> Function(Map<String, dynamic> row);

/// Server-side acknowledgement of one delivered message.
///
/// The server is a delivery queue: once the device has committed a row to its
/// own store it calls `ack_message(p_message_id)`, and the server purges the
/// row. Both answers are terminal. `true` means the row was deleted, `false`
/// means there was nothing left to delete (already acknowledged, or not
/// addressed to this device). Neither is retried. Only a transport failure
/// leaves the row in the queue, for the next drain.
class DeliveryAck {
  DeliveryAck(this._call);

  /// Wired to the `ack_message` RPC.
  factory DeliveryAck.supabase(SupabaseService supabase) {
    return DeliveryAck((messageId) async {
      await supabase.ensureInitialized();
      final result = await supabase.client.rpc(
        'ack_message',
        params: {'p_message_id': messageId},
      );
      // A Postgres boolean comes back as bool; anything else is treated as
      // "nothing to delete", which is terminal in the same way.
      return result == true;
    });
  }

  final AckCall _call;

  /// Confirms that [messageId] is stored on this device.
  ///
  /// Returns the server's answer: true when the row was deleted, false when
  /// there was nothing left to delete. Callers treat both as done.
  Future<bool> confirm(String messageId) => _call(messageId);
}

/// What one drain did.
class DeliveryDrainResult {
  const DeliveryDrainResult({
    required this.fetched,
    required this.stored,
    required this.acked,
    required this.failed,
  });

  const DeliveryDrainResult.empty()
      : fetched = 0,
        stored = 0,
        acked = 0,
        failed = 0;

  /// Rows the server handed over.
  final int fetched;

  /// Rows committed to the local store.
  final int stored;

  /// Rows acknowledged, whether the server deleted them or answered false.
  final int acked;

  /// Rows that could not be stored or acknowledged. They stay in the queue
  /// and are picked up by the next drain.
  final int failed;

  bool get isEmpty => fetched == 0;

  /// Every fetched row is on the device and out of the queue.
  bool get complete => fetched > 0 && failed == 0;

  @override
  String toString() =>
      'DeliveryDrainResult(fetched: $fetched, stored: $stored, '
      'acked: $acked, failed: $failed)';
}

/// Drains the server-side delivery queue into the device's store.
///
/// Order is the whole point: a row is written locally first and acknowledged
/// second. An acknowledged row is deleted on the server, so acknowledging
/// before the local commit would lose the message. When the local write
/// throws, the row is left in the queue untouched.
class DeliveryQueue {
  DeliveryQueue({required UndeliveredFetch fetch, required DeliveryAck ack})
      : _fetch = fetch,
        _ack = ack;

  final UndeliveredFetch _fetch;
  final DeliveryAck _ack;

  /// Rows this session has already settled. A row the server answered false
  /// for is terminal too, so it is not acknowledged again if it ever comes
  /// back in a later drain.
  final Set<String> _confirmed = {};

  /// Delivers everything waiting in [conversationId] for [myUid].
  Future<DeliveryDrainResult> drain({
    required String conversationId,
    required String myUid,
    required DeliveredStore store,
    int limit = 100,
  }) async {
    final rows = await _fetch(conversationId, myUid, limit);
    if (rows.isEmpty) return const DeliveryDrainResult.empty();

    var stored = 0;
    var acked = 0;
    var failed = 0;
    for (final row in rows) {
      final id = row['id'];
      if (id is! String || !SupabaseChatService.isUuid(id)) {
        // A row with no usable id cannot be acknowledged or de-duplicated.
        failed++;
        continue;
      }
      if (_confirmed.contains(id)) continue;
      try {
        await store(row);
      } catch (_) {
        // Not stored, so not acknowledged: the row stays in the queue.
        failed++;
        continue;
      }
      stored++;
      try {
        await _ack.confirm(id);
        // true and false are both terminal; only a throw is not.
        _confirmed.add(id);
        acked++;
      } catch (_) {
        // The row is on the device but still in the queue. The next drain
        // fetches it again and the store is idempotent.
        failed++;
      }
    }
    return DeliveryDrainResult(
      fetched: rows.length,
      stored: stored,
      acked: acked,
      failed: failed,
    );
  }
}

final deliveryAckProvider = Provider<DeliveryAck>((ref) {
  return DeliveryAck.supabase(ref.watch(supabaseServiceProvider));
});

final deliveryQueueProvider = Provider<DeliveryQueue>((ref) {
  final chat = ref.watch(supabaseChatServiceProvider);
  return DeliveryQueue(
    fetch: (conversationId, myUid, limit) => chat.fetchUndelivered(
      conversationId: conversationId,
      myUid: myUid,
      limit: limit,
    ),
    ack: ref.watch(deliveryAckProvider),
  );
});
