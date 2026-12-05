import 'dart:convert';

/// The stored form of a message body.
///
/// Bodies written before encryption existed are plain text and must keep
/// rendering, so the envelope carries a prefix and anything without it is read
/// as legacy plain text rather than being run through a decryptor. That
/// boundary is the reason a conversation can have both kinds of message in it
/// without either one breaking.
///
/// The cipher itself is the existing E2eeService; this class only decides what
/// a stored body looks like and how it is read back.
abstract class MessageBodyCipher {
  /// Encrypts [plaintext] for the peer identified by [peerPublicKey].
  Future<String> encrypt(String plaintext, String peerPublicKey);

  /// Decrypts [payload] that [encrypt] produced.
  Future<String> decrypt(String payload, String peerPublicKey);
}

/// A message body as the UI needs it.
class MessageBody {
  const MessageBody({
    required this.text,
    this.encrypted = false,
    this.failed = false,
  });

  /// The text to render. Empty when [failed].
  final String text;

  /// True when the stored body was ciphertext.
  final bool encrypted;

  /// True when a ciphertext could not be opened, for example after a key
  /// change. The UI shows that state instead of a blank bubble.
  final bool failed;

  static const MessageBody undecryptable = MessageBody(
    text: '',
    encrypted: true,
    failed: true,
  );
}

/// Seals and opens stored message bodies.
class MessageBodyCodec {
  const MessageBodyCodec(this._cipher);

  final MessageBodyCipher _cipher;

  /// Marks a body as sealed. The version is inside the prefix so a future
  /// format change can be told apart from this one.
  static const String prefix = 'e2ee:v1:';

  static bool isSealed(String stored) => stored.startsWith(prefix);

  /// Returns the string to store in the messages table.
  Future<String> seal(String plaintext, String peerPublicKey) async {
    if (plaintext.isEmpty) return plaintext;
    final payload = await _cipher.encrypt(plaintext, peerPublicKey);
    return '$prefix${base64.encode(utf8.encode(payload))}';
  }

  /// Reads a stored body. Legacy plain text comes back untouched; a ciphertext
  /// that will not open comes back as [MessageBody.undecryptable] instead of
  /// throwing, so one bad row cannot take down a whole thread.
  Future<MessageBody> open(String stored, String peerPublicKey) async {
    if (!isSealed(stored)) {
      return MessageBody(text: stored);
    }
    try {
      final payload = utf8.decode(base64.decode(stored.substring(prefix.length)));
      final clear = await _cipher.decrypt(payload, peerPublicKey);
      return MessageBody(text: clear, encrypted: true);
    } catch (_) {
      return MessageBody.undecryptable;
    }
  }
}
