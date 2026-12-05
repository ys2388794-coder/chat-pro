import 'dart:convert';

import 'package:chat_pro/core/crypto/conversation_crypto.dart';
import 'package:chat_pro/core/crypto/message_body.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCipher implements MessageBodyCipher {
  @override
  Future<String> encrypt(String plaintext, String peerPublicKey) async =>
      '$peerPublicKey|${base64.encode(utf8.encode(plaintext))}';

  @override
  Future<String> decrypt(String payload, String peerPublicKey) async {
    final parts = payload.split('|');
    if (parts.first != peerPublicKey) throw StateError('wrong key');
    return utf8.decode(base64.decode(parts.last));
  }
}

void main() {
  group('ConversationCrypto', () {
    late int lookups;
    String? key;

    ConversationCrypto build() => ConversationCrypto(
          cipher: _FakeCipher(),
          peerKey: (myUid, peerUid) async {
            lookups++;
            return key;
          },
        );

    setUp(() {
      lookups = 0;
      key = 'PEERKEY';
    });

    test('seals outgoing text when the peer key is known', () async {
      final crypto = build();
      final stored = await crypto.seal(
        myUid: 'me',
        peerUid: 'peer',
        text: 'hello',
      );
      expect(MessageBodyCodec.isSealed(stored), isTrue);
      expect(stored.contains('hello'), isFalse);

      final opened = await crypto.open(
        myUid: 'peer',
        peerUid: 'me',
        stored: stored,
      );
      expect(opened.text, 'hello');
      expect(opened.encrypted, isTrue);
    });

    test('the peer key is resolved once and cached', () async {
      final crypto = build();
      for (var i = 0; i < 4; i++) {
        await crypto.seal(myUid: 'me', peerUid: 'peer', text: 'm$i');
      }
      expect(lookups, 1);
    });

    test('without a peer key the message is sent as plain text, not dropped',
        () async {
      key = null;
      final crypto = build();
      final stored = await crypto.seal(
        myUid: 'me',
        peerUid: 'peer',
        text: 'hello',
      );
      expect(stored, 'hello');
      expect(MessageBodyCodec.isSealed(stored), isFalse);
      expect(await crypto.canEncrypt('me', 'peer'), isFalse);
    });

    test('legacy plain-text rows still read', () async {
      final crypto = build();
      final opened = await crypto.open(
        myUid: 'me',
        peerUid: 'peer',
        stored: 'older message',
      );
      expect(opened.text, 'older message');
      expect(opened.encrypted, isFalse);
      expect(opened.failed, isFalse);
    });

    test('a sealed row with no key reports failure instead of crashing',
        () async {
      final crypto = build();
      final stored = await crypto.seal(
        myUid: 'me',
        peerUid: 'peer',
        text: 'secret',
      );
      key = null;
      final other = build();
      final opened = await other.open(
        myUid: 'me',
        peerUid: 'peer',
        stored: stored,
      );
      expect(opened.failed, isTrue);
    });
  });
}
