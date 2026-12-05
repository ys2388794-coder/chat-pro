import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Real message encryption, not a badge.
///
/// Two accounts each generate an X25519 keypair. Their public keys are
/// exchanged through the server, and each side derives the same AES-GCM key
/// from the shared secret with HKDF. Message bodies are encrypted on the device
/// before upload, so the server stores ciphertext it cannot read.
///
/// The safety number is derived from both public keys, sorted so that both
/// sides compute the same digits. Comparing it out of band is what makes
/// verification mean something: if the digits match, no one substituted a key
/// in the middle.
///
/// Limits, deliberately not hidden: there is no key backup, no multi-device
/// sync and no forward secrecy ratchet. Losing the device loses the history.
/// Messages sent before a conversation had keys stay plaintext.
class E2eeSession {
  E2eeSession._(this.keyPair, this.sharedKey, this.safetyNumber);

  final SimpleKeyPair keyPair;
  final SecretKey sharedKey;
  final String safetyNumber;

  static final _x25519 = X25519();
  static final _aes = AesGcm.with256bits();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  /// Generates this device's identity keypair.
  static Future<SimpleKeyPair> generateIdentity() => _x25519.newKeyPair();

  /// The public half to publish, as bytes.
  static Future<Uint8List> publicKeyBytes(SimpleKeyPair keyPair) async {
    final publicKey = await keyPair.extractPublicKey();
    return Uint8List.fromList(publicKey.bytes);
  }

  /// Builds the session for a conversation from our private key and the peer's
  /// published public key.
  static Future<E2eeSession> establish({
    required SimpleKeyPair myKeyPair,
    required List<int> peerPublicKey,
    required String conversationId,
  }) async {
    final peerKey = SimplePublicKey(peerPublicKey, type: KeyPairType.x25519);
    final shared = await _x25519.sharedSecretKey(
      keyPair: myKeyPair,
      remotePublicKey: peerKey,
    );
    // The conversation id salts the derivation, so the same two accounts get a
    // different key in every conversation.
    final conversationKey = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode(conversationId),
      info: utf8.encode('chat-pro/message/v1'),
    );
    final mine = await publicKeyBytes(myKeyPair);
    return E2eeSession._(
      myKeyPair,
      conversationKey,
      await safetyNumberFor(mine, peerPublicKey),
    );
  }

  /// Encrypts one message body. The envelope carries the format version, the
  /// nonce, the ciphertext and the MAC, all base64.
  Future<String> encrypt(String plaintext) async {
    final nonce = _randomBytes(12);
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: sharedKey,
      nonce: nonce,
    );
    return [
      'dt1',
      base64.encode(box.nonce),
      base64.encode(box.cipherText),
      base64.encode(box.mac.bytes),
    ].join(':');
  }

  /// Decrypts a body. Throws [E2eeException] when the envelope is malformed or
  /// the MAC does not verify, which is what a tampered or foreign message looks
  /// like.
  Future<String> decrypt(String envelope) async {
    final parts = envelope.split(':');
    if (parts.length != 4 || parts.first != 'dt1') {
      throw const E2eeException('Unrecognised message envelope');
    }
    try {
      final box = SecretBox(
        base64.decode(parts[2]),
        nonce: base64.decode(parts[1]),
        mac: Mac(base64.decode(parts[3])),
      );
      final clear = await _aes.decrypt(box, secretKey: sharedKey);
      return utf8.decode(clear);
    } on SecretBoxAuthenticationError {
      throw const E2eeException('Message failed authentication');
    } on FormatException {
      throw const E2eeException('Unrecognised message envelope');
    }
  }

  /// True when [envelope] looks like a ciphertext this app produced, so callers
  /// can leave older plaintext bodies alone instead of trying to decrypt them.
  static bool isEncrypted(String body) =>
      body.startsWith('dt1:') && body.split(':').length == 4;

  /// 60 digits in 12 groups of 5, derived from both public keys.
  static Future<String> safetyNumberFor(
    List<int> myPublicKey,
    List<int> peerPublicKey,
  ) async {
    final a = List<int>.from(myPublicKey);
    final b = List<int>.from(peerPublicKey);
    // Sort so both sides derive identical digits regardless of who asks.
    final ordered = _compareBytes(a, b) <= 0 ? [a, b] : [b, a];
    final digest = await Sha256().hash([
      ...ordered[0],
      ...ordered[1],
    ]);
    final digits = StringBuffer();
    for (var i = 0; i < 30; i++) {
      digits.write(digest.bytes[i].toString().padLeft(3, '0'));
    }
    final raw = digits.toString();
    return [
      for (var i = 0; i < 12; i++) raw.substring(i * 5, i * 5 + 5),
    ].join(' ');
  }

  static int _compareBytes(List<int> a, List<int> b) {
    final n = math.min(a.length, b.length);
    for (var i = 0; i < n; i++) {
      if (a[i] != b[i]) return a[i] - b[i];
    }
    return a.length - b.length;
  }

  static Uint8List _randomBytes(int length) {
    final random = math.Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }
}

class E2eeException implements Exception {
  const E2eeException(this.message);

  final String message;

  @override
  String toString() => 'E2eeException: $message';
}
