import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/core/backup/backup_crypto.dart';
import 'package:chat_pro/core/backup/backup_format.dart';

Uint8List _database() =>
    Uint8List.fromList(List<int>.generate(9000, (i) => (i * 7) % 251));

BackupContainer _container() => BackupContainer(
      header: BackupHeader(
        createdAt: DateTime.utc(2026, 12, 18, 19, 0),
        identityPrivateKey: base64Encode(List<int>.generate(32, (i) => i)),
        identityPublicKey: base64Encode(List<int>.generate(32, (i) => 255 - i)),
        databaseSha256: 'abc',
        databaseBytes: _database().length,
        appVersion: '4.1.1+42',
      ),
      database: _database(),
    );

void main() {
  group('backup container', () {
    test('round-trips header and database', () {
      final encoded = _container().encode();
      final decoded = BackupContainer.decode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.database, _database());
      expect(decoded.header.createdAt, DateTime.utc(2026, 12, 18, 19, 0));
      expect(decoded.header.identityPrivateKey.isNotEmpty, isTrue);
      expect(decoded.header.appVersion, '4.1.1+42');
    });

    test('refuses a foreign file', () {
      final bytes = _container().encode();
      bytes[0] = 0x58;
      expect(BackupContainer.decode(bytes), isNull);
    });

    test('refuses a truncated file', () {
      final bytes = _container().encode();
      expect(BackupContainer.decode(Uint8List.sublistView(bytes, 0, bytes.length - 100)), isNull);
    });

    test('refuses a header that claims a different size', () {
      final container = _container();
      final lying = BackupContainer(
        header: BackupHeader(
          createdAt: container.header.createdAt,
          identityPrivateKey: container.header.identityPrivateKey,
          identityPublicKey: container.header.identityPublicKey,
          databaseSha256: container.header.databaseSha256,
          databaseBytes: container.database.length + 1,
        ),
        database: container.database,
      ).encode();
      expect(BackupContainer.decode(lying), isNull);
    });
  });

  group('backup encryption', () {
    final crypto = BackupCrypto();
    const passphrase = 'correct horse battery staple';

    test('opens what it sealed', () async {
      final payload = _container().encode();
      final sealed = await crypto.seal(payload, passphrase);
      expect(sealed.sublist(0, backupEnvelopeMagic.length), backupEnvelopeMagic);
      final opened = await crypto.open(sealed, passphrase);
      expect(opened, isNotNull);
      expect(BackupContainer.decode(opened!)?.database, _database());
    });

    test('a wrong passphrase opens nothing', () async {
      final sealed = await crypto.seal(_container().encode(), passphrase);
      expect(await crypto.open(sealed, 'wrong passphrase'), isNull);
    });

    test('a tampered file opens nothing', () async {
      final sealed = await crypto.seal(_container().encode(), passphrase);
      sealed[sealed.length - 20] ^= 0x01;
      expect(await crypto.open(sealed, passphrase), isNull);
    });

    test('the same payload seals differently every time', () async {
      final payload = _container().encode();
      final first = await crypto.seal(payload, passphrase);
      final second = await crypto.seal(payload, passphrase);
      expect(first.sublist(0, 40), isNot(second.sublist(0, 40)));
    });
  });
}
