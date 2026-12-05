import 'dart:convert';

import 'package:chat_pro/core/crypto/message_body.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stand-in cipher: reversible, deterministic, and loud about which side it ran
/// on, so the codec's own decisions are what the tests measure.
class _FakeCipher implements MessageBodyCipher {
  int encrypts = 0;
  int decrypts = 0;
  bool failNext = false;

  @override
  Future<String> encrypt(String plaintext, String peerPublicKey) async {
    encrypts++;
    return '$peerPublicKey|${base64.encode(utf8.encode(plaintext))}';
  }

  @override
  Future<String> decrypt(String payload, String peerPublicKey) async {
    decrypts++;
    if (failNext) throw StateError('bad mac');
    final parts = payload.split('|');
    expect(parts.first, peerPublicKey);
    return utf8.decode(base64.decode(parts.last));
  }
}

void main() {
  group('Message body codec', () {
    test('a sealed body is not stored in the clear and opens back', () async {
      final cipher = _FakeCipher();
      final codec = MessageBodyCodec(cipher);

      final stored = await codec.seal('meet me at nine', 'PEERKEY');
      expect(stored.startsWith(MessageBodyCodec.prefix), isTrue);
      expect(stored.contains('meet me at nine'), isFalse);

      final opened = await codec.open(stored, 'PEERKEY');
      expect(opened.text, 'meet me at nine');
      expect(opened.encrypted, isTrue);
      expect(opened.failed, isFalse);
    });

    test('a legacy plain text body is returned untouched, never decrypted',
        () async {
      final cipher = _FakeCipher();
      final codec = MessageBodyCodec(cipher);

      final opened = await codec.open('older message', 'PEERKEY');
      expect(opened.text, 'older message');
      expect(opened.encrypted, isFalse);
      expect(cipher.decrypts, 0);
    });

    test('an empty body is stored as is', () async {
      final cipher = _FakeCipher();
      final codec = MessageBodyCodec(cipher);
      expect(await codec.seal('', 'PEERKEY'), '');
      expect(cipher.encrypts, 0);
    });

    test('a body that will not open reports failure instead of throwing',
        () async {
      final cipher = _FakeCipher();
      final codec = MessageBodyCodec(cipher);
      final stored = await codec.seal('secret', 'PEERKEY');

      cipher.failNext = true;
      final opened = await codec.open(stored, 'PEERKEY');
      expect(opened.failed, isTrue);
      expect(opened.text, isEmpty);
    });

    test('malformed envelopes fail closed', () async {
      final codec = MessageBodyCodec(_FakeCipher());
      final opened =
          await codec.open('${MessageBodyCodec.prefix}not-base64!!', 'PEERKEY');
      expect(opened.failed, isTrue);
    });
  });
}
