import 'package:chat_pro/core/crypto/safety_number.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<int>> _publicBytes(SimpleKeyPair pair) async =>
    (await pair.extractPublicKey()).bytes;

void main() {
  final x25519 = X25519();

  group('Safety number', () {
    test('both sides compute the same digits from the same two keys',
        () async {
      final alice = await x25519.newKeyPair();
      final bob = await x25519.newKeyPair();
      final alicePub = await _publicBytes(alice);
      final bobPub = await _publicBytes(bob);

      final fromAlice = await SafetyNumber.forPublicKeys(alicePub, bobPub);
      final fromBob = await SafetyNumber.forPublicKeys(bobPub, alicePub);

      expect(fromAlice, fromBob);
      expect(fromAlice.split(' ').length, 12);
      expect(fromAlice.replaceAll(' ', '').length, 60);
      expect(RegExp(r'^[0-9 ]+$').hasMatch(fromAlice), isTrue);
    });

    test('a substituted key changes the digits', () async {
      final alice = await x25519.newKeyPair();
      final bob = await x25519.newKeyPair();
      final mallory = await x25519.newKeyPair();

      final honest = await SafetyNumber.forPublicKeys(
        await _publicBytes(alice),
        await _publicBytes(bob),
      );
      final substituted = await SafetyNumber.forPublicKeys(
        await _publicBytes(alice),
        await _publicBytes(mallory),
      );

      expect(honest, isNot(substituted));
      expect(SafetyNumber.matches(honest, substituted), isFalse);
    });

    test('matches ignores grouping and spacing but not digits', () async {
      final alice = await x25519.newKeyPair();
      final bob = await x25519.newKeyPair();
      final digits = await SafetyNumber.forPublicKeys(
        await _publicBytes(alice),
        await _publicBytes(bob),
      );

      final ungrouped = digits.replaceAll(' ', '');
      expect(SafetyNumber.matches(digits, ungrouped), isTrue);
      expect(SafetyNumber.matches(digits, '$digits 0'), isFalse);
      expect(SafetyNumber.matches(digits, '00000'), isFalse);
    });

    test('the same keys always give the same digits', () async {
      final alice = await x25519.newKeyPair();
      final bob = await x25519.newKeyPair();
      final a = await _publicBytes(alice);
      final b = await _publicBytes(bob);
      final first = await SafetyNumber.forPublicKeys(a, b);
      final second = await SafetyNumber.forPublicKeys(a, b);
      expect(first, second);
    });
  });
}
