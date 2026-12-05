import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/relay_repository.dart';
import 'e2ee_service.dart';
import 'message_body.dart';

/// Adapts the app's existing [E2eeService] to the body codec's interface.
///
/// E2eeService already owns the identity key, the per-peer key derivation and
/// AES-256-GCM; this only packs its payload into one string so a message body
/// can be stored in a single column.
class E2eeServiceCipher implements MessageBodyCipher {
  E2eeServiceCipher(this._service);

  final E2eeService _service;

  @override
  Future<String> encrypt(String plaintext, String peerPublicKey) async {
    final payload = await _service.encrypt(plaintext, peerPublicKey);
    return '${payload.ct}|${payload.iv}';
  }

  @override
  Future<String> decrypt(String payload, String peerPublicKey) async {
    final split = payload.indexOf('|');
    if (split <= 0 || split == payload.length - 1) {
      throw const FormatException('Malformed encrypted payload');
    }
    return _service.decrypt(
      EncryptedPayload(
        ct: payload.substring(0, split),
        iv: payload.substring(split + 1),
      ),
      peerPublicKey,
    );
  }
}

/// Looks up a peer's published identity key.
typedef PeerKeyLookup = Future<String?> Function(
  String myUid,
  String peerUid,
);

/// Seals outgoing text and opens incoming text for one conversation.
///
/// The peer key is resolved once and cached for the session, because a send
/// should not cost an extra round trip every time. When the key is unknown the
/// message is sent as plain text rather than being held back: a message that
/// silently disappears is worse than one that arrives unencrypted, and the
/// thread marks the state honestly instead of claiming protection it did not
/// have.
class ConversationCrypto {
  ConversationCrypto({
    required PeerKeyLookup peerKey,
    required MessageBodyCipher cipher,
  })  : _peerKey = peerKey,
        _codec = MessageBodyCodec(cipher);

  final PeerKeyLookup _peerKey;
  final MessageBodyCodec _codec;
  final Map<String, String> _cache = {};

  Future<String?> _keyFor(String myUid, String peerUid) async {
    final cacheKey = '$myUid/$peerUid';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;
    final key = await _peerKey(myUid, peerUid);
    if (key == null || key.isEmpty) return null;
    _cache[cacheKey] = key;
    return key;
  }

  /// The body to store for an outgoing message.
  Future<String> seal({
    required String myUid,
    required String peerUid,
    required String text,
  }) async {
    if (text.isEmpty || peerUid.isEmpty) return text;
    final key = await _keyFor(myUid, peerUid);
    if (key == null) return text;
    return _codec.seal(text, key);
  }

  /// The text to show for a stored body, whether it is ciphertext or an older
  /// plain-text row.
  Future<MessageBody> open({
    required String myUid,
    required String peerUid,
    required String stored,
  }) async {
    if (!MessageBodyCodec.isSealed(stored)) {
      return MessageBody(text: stored);
    }
    if (peerUid.isEmpty) return MessageBody.undecryptable;
    final key = await _keyFor(myUid, peerUid);
    if (key == null) return MessageBody.undecryptable;
    return _codec.open(stored, key);
  }

  /// True when a conversation can be encrypted right now, which is what the
  /// security screen shows instead of a decorative lock.
  Future<bool> canEncrypt(String myUid, String peerUid) async =>
      await _keyFor(myUid, peerUid) != null;
}

final conversationCryptoProvider = Provider<ConversationCrypto>((ref) {
  final relay = ref.watch(relayRepositoryProvider);
  return ConversationCrypto(
    cipher: E2eeServiceCipher(ref.watch(e2eeServiceProvider)),
    peerKey: (myUid, peerUid) async {
      final peer = await relay.fetchAndCachePeerProfile(myUid, peerUid);
      final key = peer?['identityKey'] as String? ?? '';
      return key.isEmpty ? null : key;
    },
  );
});
