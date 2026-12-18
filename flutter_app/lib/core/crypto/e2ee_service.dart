import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'message_envelope.dart';

/// Client-side end-to-end encryption.
///  * identity key pair: X25519 (private key stays in Keystore/Keychain)
///  * per-peer key: HKDF-SHA256(X25519 shared secret)
///  * messages: AES-256-GCM with random 96-bit nonce
/// The server only ever receives `ct` + `iv` (relay rows) or a sealed body
/// (`e2ee:v1:...` in a message row) — never readable text.
class E2eeService {
  E2eeService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final _x25519 = X25519();
  final _aes = AesGcm.with256bits();
  final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final _envelope = MessageEnvelope();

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

  /// True when this device already holds an identity key. A device that has
  /// none cannot read any sealed message, old or new.
  Future<bool> hasIdentity() async {
    final priv = await _storage.read(key: _privKey);
    return priv != null && priv.isNotEmpty;
  }

  Future<Uint8List?> _seed() async {
    final priv = await _storage.read(key: _privKey);
    if (priv == null || priv.isEmpty) return null;
    try {
      final bytes = base64Decode(priv);
      return bytes.length == 32 ? bytes : null;
    } catch (_) {
      return null;
    }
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

  // ───────────────────────── sealed message rows ─────────────────────────

  /// True when this device can seal and open message bodies at all.
  Future<bool> get canSeal => hasIdentity();

  /// `e2ee:v1:...` for the peer's published identity key. Throws when this
  /// device has no identity key yet: the caller must never fall back to
  /// writing readable text.
  Future<String> sealBody(String peerPublicB64, EnvelopePayload payload) async {
    final seed = await _seed();
    if (seed == null) throw StateError('Identity key missing');
    return _envelope.seal(
      payload.encode(),
      mySeed: seed,
      peerPublic: base64Decode(peerPublicB64),
    );
  }

  /// Null when the body is not sealed for this device (wrong key, tampered,
  /// or sealed before this identity existed).
  Future<EnvelopePayload?> openBody(String peerPublicB64, String body) async {
    if (!isSealedBody(body)) return null;
    final seed = await _seed();
    if (seed == null) return null;
    try {
      final clear = await _envelope.open(
        body,
        mySeed: seed,
        peerPublic: base64Decode(peerPublicB64),
      );
      if (clear == null) return null;
      return EnvelopePayload.parse(clear);
    } catch (_) {
      return null;
    }
  }

  // ───────────────────────── sealed attachments ─────────────────────────

  Uint8List newFileKey() => randomKey();

  /// Encrypts [source] into [target]. Memory stays at one chunk.
  Future<File> sealFile(
    File source,
    Uint8List key,
    File target, {
    void Function(int done)? onProgress,
  }) async {
    await _envelope.encryptFile(source, key, target, onProgress: onProgress);
    return target;
  }

  /// Null when the bytes are not this file's ciphertext.
  Future<Uint8List?> openFileBytes(Uint8List sealed, Uint8List key) =>
      _envelope.decryptBytes(sealed, key);
}

class EncryptedPayload {
  const EncryptedPayload({required this.ct, required this.iv});
  final String ct;
  final String iv;
}
