import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../crypto/conversation_crypto.dart';
import '../crypto/message_body.dart';

/// Wraps and unwraps an attachment's content key for one conversation.
///
/// The bytes themselves use [AttachmentCrypto]'s own AES-256-GCM key, so a
/// large video never has to pass through the message-body cipher. Only the
/// 32-byte key travels sealed, inside the same `e2ee:v1:` envelope the text
/// path already uses, which means attachments are exactly as protected as the
/// messages around them and need no second key exchange.
///
/// When the conversation has no peer key (group chats today, or a peer who has
/// not published one), [sealContentKey] returns null and the caller uploads
/// the bytes unencrypted but still to the private bucket. That is the same
/// honest fallback the text path takes, and the ref records which one happened
/// so the thread can say so instead of implying protection it did not have.
abstract class AttachmentKeySource {
  /// True when this conversation can protect an attachment right now.
  Future<bool> canSeal({required String myUid, required String peerUid});

  /// Seals [contentKey] for the conversation, or null when no key is available.
  Future<String?> sealContentKey({
    required String myUid,
    required String peerUid,
    required List<int> contentKey,
  });

  /// Recovers the content key from [sealed], or null when it cannot be opened.
  Future<List<int>?> openContentKey({
    required String myUid,
    required String peerUid,
    required String sealed,
  });
}

/// [AttachmentKeySource] backed by the conversation's own key material.
class ConversationAttachmentKeys implements AttachmentKeySource {
  ConversationAttachmentKeys(this._crypto);

  final ConversationCrypto _crypto;

  @override
  Future<bool> canSeal({required String myUid, required String peerUid}) async {
    if (myUid.isEmpty || peerUid.isEmpty) return false;
    return _crypto.canEncrypt(myUid, peerUid);
  }

  @override
  Future<String?> sealContentKey({
    required String myUid,
    required String peerUid,
    required List<int> contentKey,
  }) async {
    final sealed = await _crypto.seal(
      myUid: myUid,
      peerUid: peerUid,
      text: base64Url.encode(contentKey),
    );
    // seal() falls back to plain text when the key is missing; a plain string
    // is not a wrapped key, so report that honestly instead of storing it.
    return MessageBodyCodec.isSealed(sealed) ? sealed : null;
  }

  @override
  Future<List<int>?> openContentKey({
    required String myUid,
    required String peerUid,
    required String sealed,
  }) async {
    if (peerUid.isEmpty || !MessageBodyCodec.isSealed(sealed)) return null;
    final opened = await _crypto.open(
      myUid: myUid,
      peerUid: peerUid,
      stored: sealed,
    );
    if (opened.failed || opened.text.isEmpty) return null;
    try {
      return base64Url.decode(opened.text);
    } catch (_) {
      return null;
    }
  }
}

final attachmentKeySourceProvider = Provider<AttachmentKeySource>((ref) {
  return ConversationAttachmentKeys(ref.watch(conversationCryptoProvider));
});
