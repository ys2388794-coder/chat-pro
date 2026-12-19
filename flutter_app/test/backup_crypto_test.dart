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


Uint8List _raw(List<Map<String, dynamic>> media, List<Uint8List> blobs) {
  final header = <String, dynamic>{
    ..._container().header.toJson(),
    if (media.isNotEmpty) 'media': media,
  };
  final headerBytes = utf8.encode(jsonEncode(header));
  final length = ByteData(4)..setUint32(0, headerBytes.length);
  final out = BytesBuilder(copy: false)
    ..add(backupMagic)
    ..add(length.buffer.asUint8List())
    ..add(headerBytes)
    ..add(_database());
  for (final blob in blobs) {
    out.add(blob);
  }
  return out.takeBytes();
}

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

  group('backup media', () {
    test('round-trips photos and voice notes next to the database', () {
      final photo = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final voice = Uint8List.fromList(<int>[9, 9, 9]);
      final encoded = BackupContainer(
        header: _container().header,
        database: _database(),
        media: <BackupMediaFile>[
          BackupMediaFile(path: 'sent_media/m1_photo.jpg', bytes: photo),
          BackupMediaFile(path: 'received_media/m2_voice.m4a', bytes: voice),
        ],
      ).encode();

      final decoded = BackupContainer.decode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.database, _database());
      expect(decoded.media.map((f) => f.path).toList(), <String>[
        'sent_media/m1_photo.jpg',
        'received_media/m2_voice.m4a',
      ]);
      expect(decoded.media.first.bytes, photo);
      expect(decoded.media.last.bytes, voice);
      expect(decoded.mediaBytes, 8);
    });

    test('a version 1 file still opens, with no media', () {
      final header = <String, dynamic>{
        ..._container().header.toJson(),
        'v': 1,
      };
      final headerBytes = utf8.encode(jsonEncode(header));
      final length = ByteData(4)..setUint32(0, headerBytes.length);
      final bytes = (BytesBuilder(copy: false)
            ..add(backupMagic)
            ..add(length.buffer.asUint8List())
            ..add(headerBytes)
            ..add(_database()))
          .takeBytes();

      final decoded = BackupContainer.decode(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.media, isEmpty);
    });

    test('refuses a media path that climbs out of the app folder', () {
      final blob = Uint8List.fromList(<int>[7, 7]);
      final bytes = _raw(
        <Map<String, dynamic>>[
          <String, dynamic>{'path': '../../evil.bin', 'bytes': blob.length},
        ],
        <Uint8List>[blob],
      );
      expect(BackupContainer.decode(bytes), isNull);
    });

    test('refuses a media block that is shorter than the header says', () {
      final blob = Uint8List.fromList(<int>[7, 7]);
      final bytes = _raw(
        <Map<String, dynamic>>[
          <String, dynamic>{'path': 'sent_media/a.jpg', 'bytes': blob.length + 5},
        ],
        <Uint8List>[blob],
      );
      expect(BackupContainer.decode(bytes), isNull);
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
