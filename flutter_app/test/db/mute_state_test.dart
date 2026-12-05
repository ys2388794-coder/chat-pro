// Mute state lives in one nullable timestamp on the conversation row, the same
// shape the server uses, so it survives a restart and cannot disagree with
// itself. These tests pin the three things a screen depends on: a timed mute
// ends on its own, unmute clears it, and the launch query returns only the
// conversations that are still muted.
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

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final id in ['peer-a', 'peer-b']) {
      await db.into(db.conversations).insert(ConversationsCompanion.insert(
            id: id,
            ownerUid: owner,
            title: id,
          ));
    }
  });

  tearDown(() => db.close());

  test('a muted conversation comes back from the launch query', () async {
    final until = DateTime.now().add(const Duration(hours: 8));
    await db.chatsDao.muteConversation(owner, 'peer-a', until);

    final muted = await db.chatsDao.mutedConversations(owner);

    expect(muted.keys, ['peer-a']);
    expect(muted['peer-a']!.difference(until).inSeconds.abs(), lessThan(2));
  });

  test('an expired mute is not muted any more', () async {
    await db.chatsDao.muteConversation(
      owner,
      'peer-a',
      DateTime.now().subtract(const Duration(minutes: 1)),
    );

    expect(await db.chatsDao.mutedConversations(owner), isEmpty);
  });

  test('unmuting clears the timestamp rather than leaving a stale one',
      () async {
    await db.chatsDao.muteConversation(
      owner,
      'peer-a',
      DateTime.now().add(const Duration(days: 7)),
    );
    await db.chatsDao.unmuteConversation(owner, 'peer-a');

    final row = await (db.select(db.conversations)
          ..where((t) => t.id.equals('peer-a')))
        .getSingle();
    expect(row.mutedUntil, isNull);
    expect(await db.chatsDao.mutedConversations(owner), isEmpty);
  });

  test('muting one conversation leaves the other alone', () async {
    await db.chatsDao.muteConversation(
      owner,
      'peer-a',
      DateTime.now().add(const Duration(hours: 8)),
    );

    final other = await (db.select(db.conversations)
          ..where((t) => t.id.equals('peer-b')))
        .getSingle();
    expect(other.mutedUntil, isNull);
  });

  test('a mute for another account does not leak into this one', () async {
    await db.into(db.conversations).insert(ConversationsCompanion.insert(
          id: 'peer-c',
          ownerUid: 'uid-other',
          title: 'c',
        ));
    await db.chatsDao.muteConversation(
      'uid-other',
      'peer-c',
      DateTime.now().add(const Duration(hours: 8)),
    );

    expect(await db.chatsDao.mutedConversations(owner), isEmpty);
    expect(await db.chatsDao.mutedConversations('uid-other'), hasLength(1));
  });
}
