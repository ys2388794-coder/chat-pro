import 'dart:io';
import 'dart:typed_data';

import 'package:chat_pro/core/storage/attachment_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AttachmentCrypto crypto;
  late Uint8List key;

  setUp(() async {
    crypto = AttachmentCrypto();
    key = await crypto.newContentKey();
  });

  Uint8List pattern(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = (i * 31 + 7) & 0xff;
    }
    return bytes;
  }

  group('AttachmentCrypto content keys', () {
    test('a content key is 32 bytes and never repeats', () async {
      final a = await crypto.newContentKey();
      final b = await crypto.newContentKey();
      expect(a.length, AttachmentCrypto.contentKeyLength);
      expect(a, isNot(equals(b)));
    });

    test('a short key is refused instead of being stretched', () {
      expect(
        () => crypto.encryptBytes([1, 2, 3], contentKey: List<int>.filled(16, 0)),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });
  });

  group('AttachmentCrypto byte round trips', () {
    for (final size in <int>[
      0,
      1,
      17,
      AttachmentCrypto.chunkSize - 1,
      AttachmentCrypto.chunkSize,
      AttachmentCrypto.chunkSize + 1,
      AttachmentCrypto.chunkSize * 3 + 7,
    ]) {
      test('round trips $size bytes', () async {
        final plain = pattern(size);
        final sealed = await crypto.encryptBytes(plain, contentKey: key);
        expect(AttachmentCrypto.looksSealed(sealed), isTrue);
        final opened = await crypto.decryptBytes(sealed, contentKey: key);
        expect(opened.length, size);
        expect(opened, equals(plain));
      });
    }

    test('an empty attachment still carries an authentication tag', () async {
      final sealed = await crypto.encryptBytes(const [], contentKey: key);
      expect(sealed.length, AttachmentCrypto.headerLength + AttachmentCrypto.tagLength);
    });

    test('ciphertext does not contain the plaintext', () async {
      final plain = Uint8List.fromList(
        List<int>.generate(200, (i) => 0x41 + (i % 26)),
      );
      final sealed = await crypto.encryptBytes(plain, contentKey: key);
      final haystack = sealed.sublist(AttachmentCrypto.headerLength);
      var found = false;
      for (var i = 0; i + 32 <= haystack.length; i++) {
        var match = true;
        for (var j = 0; j < 32; j++) {
          if (haystack[i + j] != plain[j]) {
            match = false;
            break;
          }
        }
        if (match) found = true;
      }
      expect(found, isFalse);
    });

    test('the same plaintext seals differently every time', () async {
      final plain = pattern(100);
      final first = await crypto.encryptBytes(plain, contentKey: key);
      final second = await crypto.encryptBytes(plain, contentKey: key);
      expect(first, isNot(equals(second)));
    });
  });

  group('AttachmentCrypto rejects tampering', () {
    test('a wrong content key fails authentication', () async {
      final sealed = await crypto.encryptBytes(pattern(300), contentKey: key);
      final other = await crypto.newContentKey();
      await expectLater(
        crypto.decryptBytes(sealed, contentKey: other),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });

    test('a flipped ciphertext byte fails', () async {
      final sealed = await crypto.encryptBytes(pattern(300), contentKey: key);
      final copy = Uint8List.fromList(sealed);
      copy[AttachmentCrypto.headerLength + 4] ^= 0x01;
      await expectLater(
        crypto.decryptBytes(copy, contentKey: key),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });

    test('a truncated attachment fails instead of returning short bytes', () async {
      final sealed = await crypto.encryptBytes(pattern(300), contentKey: key);
      final short = Uint8List.sublistView(sealed, 0, sealed.length - 5);
      await expectLater(
        crypto.decryptBytes(short, contentKey: key),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });

    test('swapping two chunks fails', () async {
      final sealed = await crypto.encryptBytes(
        pattern(AttachmentCrypto.chunkSize * 2),
        contentKey: key,
      );
      final copy = Uint8List.fromList(sealed);
      const stride = AttachmentCrypto.chunkSize + AttachmentCrypto.tagLength;
      final first = Uint8List.fromList(
        copy.sublist(AttachmentCrypto.headerLength, AttachmentCrypto.headerLength + stride),
      );
      final second = Uint8List.fromList(
        copy.sublist(
          AttachmentCrypto.headerLength + stride,
          AttachmentCrypto.headerLength + stride * 2,
        ),
      );
      copy.setRange(AttachmentCrypto.headerLength, AttachmentCrypto.headerLength + stride, second);
      copy.setRange(
        AttachmentCrypto.headerLength + stride,
        AttachmentCrypto.headerLength + stride * 2,
        first,
      );
      await expectLater(
        crypto.decryptBytes(copy, contentKey: key),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });

    test('a tampered declared length fails', () async {
      final sealed = await crypto.encryptBytes(pattern(300), contentKey: key);
      final copy = Uint8List.fromList(sealed);
      // One byte further into the length field than the real value.
      copy[AttachmentCrypto.headerLength - 1] = 0x01;
      await expectLater(
        crypto.decryptBytes(copy, contentKey: key),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });

    test('a file that is not in this format is refused', () async {
      await expectLater(
        crypto.decryptBytes(List<int>.filled(64, 0), contentKey: key),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });
  });

  group('AttachmentCrypto file round trips', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('attachment-crypto-test');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('a 5-chunk file round trips through disk', () async {
      final plain = pattern(AttachmentCrypto.chunkSize * 5 + 123);
      final source = File('${dir.path}/source.bin');
      await source.writeAsBytes(plain);
      final sealed = File('${dir.path}/sealed.bin');
      final restored = File('${dir.path}/restored.bin');

      final written = await crypto.encryptFile(
        source: source,
        target: sealed,
        contentKey: key,
      );
      expect(await sealed.length(), written);
      expect(written, greaterThan(plain.length));

      final read = await crypto.decryptFile(
        source: sealed,
        target: restored,
        contentKey: key,
      );
      expect(read, plain.length);
      expect(await restored.readAsBytes(), equals(plain));
    });

    test('an empty file round trips through disk', () async {
      final source = File('${dir.path}/empty.bin');
      await source.writeAsBytes(const []);
      final sealed = File('${dir.path}/empty.sealed');
      final restored = File('${dir.path}/empty.restored');

      await crypto.encryptFile(source: source, target: sealed, contentKey: key);
      await crypto.decryptFile(source: sealed, target: restored, contentKey: key);
      expect(await restored.length(), 0);
    });

    test('a file with trailing bytes is refused', () async {
      final source = File('${dir.path}/source.bin');
      await source.writeAsBytes(pattern(200));
      final sealed = File('${dir.path}/sealed.bin');
      await crypto.encryptFile(source: source, target: sealed, contentKey: key);
      await sealed.writeAsBytes(await sealed.readAsBytes(), mode: FileMode.append);

      await expectLater(
        crypto.decryptFile(
          source: sealed,
          target: File('${dir.path}/out.bin'),
          contentKey: key,
        ),
        throwsA(isA<AttachmentCryptoException>()),
      );
    });
  });
}
