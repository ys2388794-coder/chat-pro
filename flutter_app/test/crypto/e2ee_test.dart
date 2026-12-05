import 'package:chat_pro/core/crypto/e2ee.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('E2EE session', () {
    test('two accounts derive the same key and the same safety number',
        () async {
      final alice = await E2eeSession.generateIdentity();
      final bob = await E2eeSession.generateIdentity();
      final alicePub = await E2eeSession.publicKeyBytes(alice);
      final bobPub = await E2eeSession.publicKeyBytes(bob);

      final aliceSession = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-1',
      );
      final bobSession = await E2eeSession.establish(
        myKeyPair: bob,
        peerPublicKey: alicePub,
        conversationId: 'conv-1',
      );

      expect(aliceSession.safetyNumber, bobSession.safetyNumber);
      expect(aliceSession.safetyNumber.split(' ').length, 12);
      expect(
        aliceSession.safetyNumber.replaceAll(' ', '').length,
        60,
      );
    });

    test('a message encrypted by one side decrypts on the other', () async {
      final alice = await E2eeSession.generateIdentity();
      final bob = await E2eeSession.generateIdentity();
      final alicePub = await E2eeSession.publicKeyBytes(alice);
      final bobPub = await E2eeSession.publicKeyBytes(bob);

      final a = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-1',
      );
      final b = await E2eeSession.establish(
        myKeyPair: bob,
        peerPublicKey: alicePub,
        conversationId: 'conv-1',
      );

      const plaintext = 'see you at 9, bring the keys';
      final envelope = await a.encrypt(plaintext);
      expect(envelope.startsWith('dt1:'), isTrue);
      expect(envelope.contains(plaintext), isFalse);
      expect(E2eeSession.isEncrypted(envelope), isTrue);
      expect(await b.decrypt(envelope), plaintext);
    });

    test('a tampered body fails authentication instead of decrypting',
        () async {
      final alice = await E2eeSession.generateIdentity();
      final bob = await E2eeSession.generateIdentity();
      final alicePub = await E2eeSession.publicKeyBytes(alice);
      final bobPub = await E2eeSession.publicKeyBytes(bob);
      final a = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-1',
      );
      final b = await E2eeSession.establish(
        myKeyPair: bob,
        peerPublicKey: alicePub,
        conversationId: 'conv-1',
      );

      final envelope = await a.encrypt('transfer 100');
      final parts = envelope.split(':');
      final tampered = [
        parts[0],
        parts[1],
        parts[2].replaceRange(0, 1, parts[2][0] == 'A' ? 'B' : 'A'),
        parts[3],
      ].join(':');
      expect(() => b.decrypt(tampered), throwsA(isA<E2eeException>()));
    });

    test('a third party gets a different safety number and cannot decrypt',
        () async {
      final alice = await E2eeSession.generateIdentity();
      final bob = await E2eeSession.generateIdentity();
      final mallory = await E2eeSession.generateIdentity();
      final alicePub = await E2eeSession.publicKeyBytes(alice);
      final bobPub = await E2eeSession.publicKeyBytes(bob);
      final malloryPub = await E2eeSession.publicKeyBytes(mallory);

      final aToB = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-1',
      );
      final aToM = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: malloryPub,
        conversationId: 'conv-1',
      );
      expect(aToB.safetyNumber, isNot(aToM.safetyNumber));

      final mToA = await E2eeSession.establish(
        myKeyPair: mallory,
        peerPublicKey: alicePub,
        conversationId: 'conv-1',
      );
      final envelope = await aToB.encrypt('private');
      expect(() => mToA.decrypt(envelope), throwsA(isA<E2eeException>()));
    });

    test('the same pair gets a different key per conversation', () async {
      final alice = await E2eeSession.generateIdentity();
      final bob = await E2eeSession.generateIdentity();
      final bobPub = await E2eeSession.publicKeyBytes(bob);

      final one = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-1',
      );
      final two = await E2eeSession.establish(
        myKeyPair: alice,
        peerPublicKey: bobPub,
        conversationId: 'conv-2',
      );
      final envelope = await one.encrypt('hello');
      expect(() => two.decrypt(envelope), throwsA(isA<E2eeException>()));
    });
  });
}
