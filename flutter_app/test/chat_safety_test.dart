import 'package:chat_pro/core/db/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app-only safety batch: the read-receipts switch, and the star/forward
/// groundwork it sits on.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('read receipts are on until the user turns them off', () async {
    expect(readReceiptsEnabled(null), isTrue);
    expect(readReceiptsEnabled(''), isTrue);
    expect(readReceiptsEnabled('true'), isTrue);
    expect(readReceiptsEnabled('false'), isFalse);

    // The switch stores the value the reader above understands.
    await db.settingsDao.setString(readReceiptsKey, 'false');
    expect(
      readReceiptsEnabled(await db.settingsDao.getString(readReceiptsKey)),
      isFalse,
    );
    await db.settingsDao.setString(readReceiptsKey, 'true');
    expect(
      readReceiptsEnabled(await db.settingsDao.getString(readReceiptsKey)),
      isTrue,
    );
  });

  test('a receipt flips the message it names to read, and nothing else',
      () async {
    await db.messagesDao.insertMessage(
      MessagesCompanion.insert(
        id: 'm1',
        ownerUid: 'u1',
        conversationId: 'peer',
        senderUid: 'u1',
        body: 'أهلاً',
        deliveryStatus: const Value('delivered'),
        createdAt: DateTime(2026, 12, 19, 20),
      ),
    );
    await db.messagesDao.insertMessage(
      MessagesCompanion.insert(
        id: 'm2',
        ownerUid: 'u1',
        conversationId: 'peer',
        senderUid: 'u1',
        body: 'تاني',
        deliveryStatus: const Value('delivered'),
        createdAt: DateTime(2026, 12, 19, 20, 1),
      ),
    );

    await db.messagesDao.setDeliveryStatus('u1', 'm1', 'read');

    expect((await db.messagesDao.getMessage('u1', 'm1'))!.deliveryStatus, 'read');
    expect(
      (await db.messagesDao.getMessage('u1', 'm2'))!.deliveryStatus,
      'delivered',
    );
  });

  test('the starred list holds only what the user starred', () async {
    for (final id in ['a', 'b']) {
      await db.messagesDao.insertMessage(
        MessagesCompanion.insert(
          id: id,
          ownerUid: 'u1',
          conversationId: 'peer',
          senderUid: 'peer',
          body: 'رسالة $id',
          createdAt: DateTime(2026, 12, 19, 20),
        ),
      );
    }
    await db.messagesDao.toggleStar('u1', 'b', true);

    final starred = await db.messagesDao.watchStarredMessages('u1').first;
    expect(starred.map((m) => m.id), ['b']);
    // The row keeps its conversation, which is what opens the thread on it.
    expect(starred.single.conversationId, 'peer');
  });
}
