import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Client-side end-to-end encryption.
///  * identity key pair: X25519 (private key stays in Keystore/Keychain)
///  * per-peer key: HKDF-SHA256(X25519 shared secret)
///  * messages: AES-256-GCM with random 96-bit nonce
/// The server (Firestore) only ever receives `ct` + `iv`.
class E2eeService {
  E2eeService({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final _x25519 = X25519();
  final _aes = AesGcm.with256bits();
  final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static const _privKey = 'identity_private_v1';

  /// Creates the identity key on first launch. Returns the base64 PUBLIC key
  /// to publish in `users/{uid}.identityKey`.
  Future<String> ensureIdentity() async {
    var priv = await _storage.read(key: _privKey);
    if (priv == null) {
      final pair = await _x25519.newKeyPair();
      final bytes = await pair.extractPrivateKeyBytes();
      priv = base64Encode(bytes);
      await _storage.write(key: _privKey, value: priv);
    }
    final pair = await _x25519.newKeyPairFromSeed(base64Decode(priv));
    final pub = await pair.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  Future<SecretKey> _sessionKey(String peerPublicB64) async {
    final priv = await _storage.read(key: _privKey);
    if (priv == null) throw StateError('Identity key missing');
    final mine = await _x25519.newKeyPairFromSeed(base64Decode(priv));
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(base64Decode(peerPublicB64), type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(secretKey: shared, info: utf8.encode('chatpro-v1'), nonce: const <int>[]);
  }

  Future<EncryptedPayload> encrypt(String plaintext, String peerPublicB64) async {
    final key = await _sessionKey(peerPublicB64);
    final box = await _aes.encrypt(utf8.encode(plaintext), secretKey: key);
    return EncryptedPayload(
      ct: base64Encode([...box.cipherText, ...box.mac.bytes]),
      iv: base64Encode(box.nonce),
    );
  }

  Future<String> decrypt(EncryptedPayload p, String peerPublicB64) async {
    final key = await _sessionKey(peerPublicB64);
    final all = base64Decode(p.ct);
    final cipher = all.sublist(0, all.length - 16);
    final mac = Mac(all.sublist(all.length - 16));
    final clear = await _aes.decrypt(SecretBox(cipher, nonce: base64Decode(p.iv), mac: mac), secretKey: key);
    return utf8.decode(clear);
  }
}

class EncryptedPayload {
  const EncryptedPayload({required this.ct, required this.iv});
  final String ct;
  final String iv;
}
