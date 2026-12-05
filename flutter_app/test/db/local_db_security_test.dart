import 'package:chat_pro/core/db/local_db_security.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFiles implements LocalDbFiles {
  _FakeFiles({this.present = const {}});

  Set<String> present;
  final List<String> log = [];

  @override
  Future<bool> exists(String path) async => present.contains(path);

  @override
  Future<void> deleteIfExists(String path) async {
    log.add('delete:$path');
    present.remove(path);
  }

  @override
  Future<void> rename(String from, String to) async {
    log.add('rename:$from->$to');
    present.remove(from);
    present.add(to);
  }
}

class _FakeCipher implements LocalDbCipher {
  _FakeCipher({this.fail = false});

  bool fail;
  final List<String> calls = [];

  @override
  Future<void> copyEncrypted({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  }) async {
    calls.add('$plaintextPath|$encryptedPath|$key');
    if (fail) throw StateError('disk full');
  }
}

void main() {
  group('opening plan', () {
    test('a fresh install creates an encrypted database', () {
      expect(
        LocalDbPlan.decide(const LocalDbState(
          plaintextExists: false,
          encryptedExists: false,
          keyAvailable: true,
        )),
        LocalDbOpenMode.createEncrypted,
      );
    });

    test('an existing plaintext database with a key is migrated', () {
      expect(
        LocalDbPlan.decide(const LocalDbState(
          plaintextExists: true,
          encryptedExists: false,
          keyAvailable: true,
        )),
        LocalDbOpenMode.migratePlaintext,
      );
    });

    test('an existing plaintext database without a key still opens', () {
      expect(
        LocalDbPlan.decide(const LocalDbState(
          plaintextExists: true,
          encryptedExists: false,
          keyAvailable: false,
        )),
        LocalDbOpenMode.openPlaintextFallback,
      );
    });

    test('an encrypted database opens with its key', () {
      expect(
        LocalDbPlan.decide(const LocalDbState(
          plaintextExists: true,
          encryptedExists: true,
          keyAvailable: true,
        )),
        LocalDbOpenMode.openEncrypted,
      );
    });

    test('an encrypted database with no key stops instead of starting over',
        () {
      expect(
        () => LocalDbPlan.decide(const LocalDbState(
          plaintextExists: false,
          encryptedExists: true,
          keyAvailable: false,
        )),
        throwsA(isA<LocalDbUnavailable>()),
      );
    });

    test('no file and no key is an error, not a silent empty database', () {
      expect(
        () => LocalDbPlan.decide(const LocalDbState(
          plaintextExists: false,
          encryptedExists: false,
          keyAvailable: false,
        )),
        throwsA(isA<LocalDbUnavailable>()),
      );
    });

    test('only the fallback mode can open without a cipher', () {
      expect(LocalDbPlan.needsCipher(LocalDbOpenMode.openEncrypted), isTrue);
      expect(LocalDbPlan.needsCipher(LocalDbOpenMode.createEncrypted), isTrue);
      expect(LocalDbPlan.needsCipher(LocalDbOpenMode.migratePlaintext), isTrue);
      expect(
        LocalDbPlan.needsCipher(LocalDbOpenMode.openPlaintextFallback),
        isFalse,
      );
    });
  });

  group('migration', () {
    const plain = '/db/chat_pro_v41.sqlite';
    const enc = '/db/chat_pro_v41_enc.sqlite';

    test('a successful migration sets the plaintext file aside last', () async {
      final files = _FakeFiles(present: {plain});
      final cipher = _FakeCipher();
      final migrator = LocalDbMigrator(files: files, cipher: cipher);

      await migrator.migrate(plaintextPath: plain, encryptedPath: enc, key: 'k');

      expect(cipher.calls.single, '$plain|$enc|k');
      expect(files.log.last, 'rename:$plain->$plain.plaintext.bak');
      expect(files.present, contains('$plain.plaintext.bak'));
    });

    test('a failed migration leaves the plaintext file untouched', () async {
      final files = _FakeFiles(present: {plain});
      final cipher = _FakeCipher(fail: true);
      final migrator = LocalDbMigrator(files: files, cipher: cipher);

      await expectLater(
        migrator.migrate(plaintextPath: plain, encryptedPath: enc, key: 'k'),
        throwsA(isA<LocalDbUnavailable>()),
      );

      expect(files.present, contains(plain));
      expect(files.present, isNot(contains(enc)));
      expect(files.log.where((l) => l.startsWith('rename:')), isEmpty);
    });

    test('a partial encrypted file from an earlier attempt is removed first',
        () async {
      final files = _FakeFiles(present: {plain, enc});
      final cipher = _FakeCipher();
      final migrator = LocalDbMigrator(files: files, cipher: cipher);

      await migrator.migrate(plaintextPath: plain, encryptedPath: enc, key: 'k');

      expect(files.log.first, 'delete:$enc');
    });
  });
}
