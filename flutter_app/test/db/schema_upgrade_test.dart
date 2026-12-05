// The v1 to v2 upgrade runs on a database someone already has, so it is tested
// that way: a real file, real rows, downgraded to the v1 shape, then opened by
// the current app.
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

  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('schema_upgrade');
    path = '${dir.path}/chat_pro_v41.sqlite';
  });

  tearDown(() => dir.deleteSync(recursive: true));

  /// Turns the file back into the v1 shape: no mute column, version 1.
  void makeItV1() {
    final raw = sqlite3.open(path);
    try {
      raw
        ..execute('ALTER TABLE conversations DROP COLUMN muted_until;')
        ..execute('PRAGMA user_version = 1;');
    } finally {
      raw.dispose();
    }
  }

  int userVersion() {
    final raw = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return raw.select('PRAGMA user_version;').first.values.first as int;
    } finally {
      raw.dispose();
    }
  }

  test('a v1 database keeps its history and gains the mute column', () async {
    var db = AppDatabase(NativeDatabase(File(path)));
    await db.into(db.conversations).insert(ConversationsCompanion.insert(
          id: 'peer-a',
          ownerUid: 'uid-me',
          title: 'A',
        ));
    await db.into(db.messages).insert(MessagesCompanion.insert(
          id: 'm1',
          ownerUid: 'uid-me',
          conversationId: 'peer-a',
          senderUid: 'peer-a',
          body: 'kept through the upgrade',
          createdAt: DateTime.now(),
        ));
    await db.close();

    makeItV1();
    expect(userVersion(), 1);

    db = AppDatabase(NativeDatabase(File(path)));
    final conv = await (db.select(db.conversations)
          ..where((t) => t.id.equals('peer-a')))
        .getSingle();
    expect(conv.title, 'A');
    expect(conv.mutedUntil, isNull);
    expect(await db.select(db.messages).get(), hasLength(1));

    await db.chatsDao.muteConversation(
      'uid-me',
      'peer-a',
      DateTime.now().add(const Duration(hours: 8)),
    );
    expect(await db.chatsDao.mutedConversations('uid-me'), hasLength(1));
    await db.close();

    expect(userVersion(), 2);
  });
}
