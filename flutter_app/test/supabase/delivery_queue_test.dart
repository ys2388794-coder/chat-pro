import 'package:chat_pro/core/supabase/delivery_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const conversationId = 'aaaaaaaa-0000-0000-0000-000000000001';
  const myUid = 'user-me';
  const firstId = '11111111-1111-1111-1111-111111111111';
  const secondId = '22222222-2222-2222-2222-222222222222';

  Map<String, dynamic> row(String id) => {'id': id, 'body': 'hi'};

  group('DeliveryQueue.drain', () {
    test('writes locally, then acknowledges, one row at a time', () async {
      final calls = <String>[];
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [row(firstId), row(secondId)],
        ack: DeliveryAck((id) async {
          calls.add('ack $id');
          return true;
        }),
      );

      final result = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (r) async => calls.add('store ${r['id']}'),
      );

      expect(calls, [
        'store $firstId',
        'ack $firstId',
        'store $secondId',
        'ack $secondId',
      ]);
      expect(result.fetched, 2);
      expect(result.stored, 2);
      expect(result.acked, 2);
      expect(result.failed, 0);
      expect(result.complete, isTrue);
    });

    test('does not acknowledge a row whose local write threw', () async {
      final acked = <String>[];
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [row(firstId)],
        ack: DeliveryAck((id) async {
          acked.add(id);
          return true;
        }),
      );

      final result = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async => throw StateError('disk full'),
      );

      expect(acked, isEmpty);
      expect(result.stored, 0);
      expect(result.acked, 0);
      expect(result.failed, 1);
      expect(result.complete, isFalse);
    });

    test('a false answer is terminal and is not retried', () async {
      var acks = 0;
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [row(firstId)],
        ack: DeliveryAck((_) async {
          acks++;
          return false;
        }),
      );

      final result = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
      );

      expect(acks, 1, reason: 'false means nothing left to delete, not retry');
      expect(result.acked, 1);
      expect(result.failed, 0);
      expect(result.complete, isTrue);
    });

    test('a false answer is not asked about again in a later drain', () async {
      var acks = 0;
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [row(firstId)],
        ack: DeliveryAck((_) async {
          acks++;
          return false;
        }),
      );

      await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
      );
      final second = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
      );

      expect(acks, 1);
      expect(second.acked, 0);
      expect(second.failed, 0);
    });

    test('a failed acknowledge leaves the row for the next drain', () async {
      var attempts = 0;
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [row(firstId)],
        ack: DeliveryAck((_) async {
          attempts++;
          throw StateError('offline');
        }),
      );

      final first = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
      );
      expect(first.stored, 1);
      expect(first.acked, 0);
      expect(first.failed, 1);

      final second = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
      );
      expect(attempts, 2);
      expect(second.stored, 1, reason: 'the store is idempotent by contract');
    });

    test('skips a row that has no usable id', () async {
      final stored = <Object?>[];
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => [
          {'id': 'not-a-uuid'},
          {'body': 'no id at all'},
        ],
        ack: DeliveryAck((_) async => true),
      );

      final result = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (r) async => stored.add(r['id']),
      );

      expect(stored, isEmpty);
      expect(result.fetched, 2);
      expect(result.failed, 2);
    });

    test('an empty queue does nothing', () async {
      var touched = false;
      final queue = DeliveryQueue(
        fetch: (_, _, _) async => const [],
        ack: DeliveryAck((_) async {
          touched = true;
          return true;
        }),
      );

      final result = await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async => touched = true,
      );

      expect(touched, isFalse);
      expect(result.isEmpty, isTrue);
      expect(result.complete, isFalse);
    });

    test('asks the queue for this conversation, this device, this limit',
        () async {
      late String seenConversation;
      late String seenUid;
      late int seenLimit;
      final queue = DeliveryQueue(
        fetch: (conversationId, myUid, limit) async {
          seenConversation = conversationId;
          seenUid = myUid;
          seenLimit = limit;
          return const [];
        },
        ack: DeliveryAck((_) async => true),
      );

      await queue.drain(
        conversationId: conversationId,
        myUid: myUid,
        store: (_) async {},
        limit: 25,
      );

      expect(seenConversation, conversationId);
      expect(seenUid, myUid);
      expect(seenLimit, 25);
    });
  });
}
