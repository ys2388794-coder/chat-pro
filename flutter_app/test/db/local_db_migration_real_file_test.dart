// Starts from a database file that already exists, not from an empty one.
//
// The point of these tests is the failure path: whatever goes wrong while
// encrypting the local store, the file someone already had must still open
// with everything in it.
import 'dart:ffi';
import 'dart:io';

import 'package:chat_pro/core/db/local_db_security.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

class _RealFiles implements LocalDbFiles {
  const _RealFiles();

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<void> deleteIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> rename(String from, String to) async {
    await File(from).rename(to);
  }
}

class _FailingCipher implements LocalDbCipher {
  const _FailingCipher();

  @override
  Future<void> copyEncrypted({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  }) async {
    // What a half-finished copy looks like: a file on disk, no valid database.
    await File(encryptedPath).writeAsString('partial');
    throw StateError('no space left on device');
  }
}

class _CopyingCipher implements LocalDbCipher {
  const _CopyingCipher();

  @override
  Future<void> copyEncrypted({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  }) async {
    await File(plaintextPath).copy(encryptedPath);
  }
}

void main() {
  setUpAll(() {
    // On a plain Linux test runner the unversioned library link is sometimes
    // absent even though the versioned one is installed.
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
  late String plain;
  late String enc;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('local_db_migration');
    plain = '${dir.path}/chat_pro_v41.sqlite';
    enc = '${dir.path}/chat_pro_v41_enc.sqlite';

    // A real database with real history in it.
    final db = sqlite3.open(plain);
    db
      ..execute('CREATE TABLE messages (id TEXT PRIMARY KEY, body TEXT)')
      ..execute("INSERT INTO messages (id, body) VALUES ('m1', 'hello')")
      ..execute("INSERT INTO messages (id, body) VALUES ('m2', 'still here')");
    db.dispose();
  });

  tearDown(() => dir.deleteSync(recursive: true));

  int rowsIn(String path) {
    final db = sqlite3.open(path);
    try {
      final result = db.select('SELECT count(*) AS c FROM messages');
      return result.first['c'] as int;
    } finally {
      db.dispose();
    }
  }

  test('a failed migration leaves the existing database readable', () async {
    final migrator = LocalDbMigrator(
      files: const _RealFiles(),
      cipher: const _FailingCipher(),
    );

    await expectLater(
      migrator.migrate(plaintextPath: plain, encryptedPath: enc, key: "x'00'"),
      throwsA(isA<LocalDbUnavailable>()),
    );

    expect(File(plain).existsSync(), isTrue);
    expect(File(enc).existsSync(), isFalse);
    expect(rowsIn(plain), 2);
  });

  test('a successful migration keeps every row in the set-aside copy',
      () async {
    final migrator = LocalDbMigrator(
      files: const _RealFiles(),
      cipher: const _CopyingCipher(),
    );

    await migrator.migrate(
      plaintextPath: plain,
      encryptedPath: enc,
      key: "x'00'",
    );

    expect(File(plain).existsSync(), isFalse);
    expect(rowsIn('$plain${LocalDbMigrator.backupSuffix}'), 2);
  });

  test('the opening plan sees a real plaintext file as needing migration',
      () async {
    expect(
      LocalDbPlan.decide(LocalDbState(
        plaintextExists: File(plain).existsSync(),
        encryptedExists: File(enc).existsSync(),
        keyAvailable: true,
      )),
      LocalDbOpenMode.migratePlaintext,
    );
  });
}
