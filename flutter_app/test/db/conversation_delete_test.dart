// Deleting history on the device is a real deletion now that the device is the
// source of truth, so these tests check that nothing is left behind and that a
// delete for one conversation cannot touch another.
import 'dart:ffi';
import 'dart:io';

import 'package:chat_pro/core/db/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  setUpAll(() {
    try {
      sqlite3.openInMemory().dispose();
    } on ArgumentError {
      for (final path in const [
        '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
        '/usr/lib/libsqlite3.so.0',
      ]) {
        if (File(path).existsSync()) {
          open.overrideFor(
            OperatingSystem.linux,
            () => DynamicLibrary.open(path),
          );
          break;
        }
      }
    }
  });

  late AppDatabase db;
  const owner = 'uid-me';

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<void> seed() async {
    await db.into(db.conversations).insert(ConversationsCompanion.insert(
          id: 'peer-a',
          ownerUid: owner,
          title: 'A',
        ));
    await db.into(db.conversations).insert(ConversationsCompanion.insert(
          id: 'peer-b',
          ownerUid: owner,
          title: 'B',
        ));
    for (final entry in {
      'm1': 'peer-a',
      'm2': 'peer-a',
      'm3': 'peer-b',
    }.entries) {
      await db.into(db.messages).insert(MessagesCompanion.insert(
            id: entry.key,
            ownerUid: owner,
            conversationId: entry.value,
            senderUid: 'peer-a',
            body: 'hello',
            createdAt: DateTime.now(),
          ));
    }
    await db.into(db.scheduledMessages).insert(
          ScheduledMessagesCompanion.insert(
            id: 's1',
            ownerUid: owner,
            conversationId: 'peer-a',
            recipientUid: 'peer-a',
            body: 'later',
            scheduledFor: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
  }

  test('deleting a conversation removes its messages and queued sends',
      () async {
    await seed();

    final removed = await db.chatsDao.deleteConversationWithHistory(owner, 'peer-a');

    expect(removed, 2);
    final left = await db.select(db.messages).get();
    expect(left.map((m) => m.id), ['m3']);
    final queued = await db.select(db.scheduledMessages).get();
    expect(queued, isEmpty);
    final convs = await db.select(db.conversations).get();
    expect(convs.map((c) => c.id), ['peer-b']);
  });

  test('a wipe leaves no local history for that account', () async {
    await seed();
    await db.into(db.conversations).insert(ConversationsCompanion.insert(
          id: 'peer-c',
          ownerUid: 'uid-other',
          title: 'C',
        ));
    await db.into(db.messages).insert(MessagesCompanion.insert(
          id: 'm9',
          ownerUid: 'uid-other',
          conversationId: 'peer-c',
          senderUid: 'peer-c',
          body: 'other account',
          createdAt: DateTime.now(),
        ));

    final removed = await db.chatsDao.wipeAccountHistory(owner);

    expect(removed, 3);
    expect(await db.select(db.messages).get(), hasLength(1));
    expect(await db.select(db.conversations).get(), hasLength(1));
    expect(await db.select(db.scheduledMessages).get(), isEmpty);
  });

  test('a wipe for an account with no history is a no-op', () async {
    expect(await db.chatsDao.wipeAccountHistory(owner), 0);
  });
}
