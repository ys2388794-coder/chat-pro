import 'dart:io';
import 'dart:typed_data';

import 'attachment_ref.dart';

/// The object-storage operations the attachment path needs, kept small so the
/// store can be tested without a Supabase client or a network.
abstract class ObjectStore {
  /// Encrypts (when the conversation has a key) and uploads [file].
  Future<MediaRef> putAttachment({
    required File file,
    required String folder,
    required String myUid,
    required String peerUid,
    String? contentType,
    String? fileName,
  });

  /// Encrypts and uploads bytes already in memory, e.g. a recorded voice note.
  Future<MediaRef> putAttachmentBytes({
    required Uint8List bytes,
    required String folder,
    required String myUid,
    required String peerUid,
    required String fileName,
    String? contentType,
  });

  /// Mints a short-lived read URL. This is the only way to read an attachment
  /// object: the buckets have no public read policy.
  Future<String> signedUrl(MediaRef ref, {Duration ttl});

  /// Streams the stored bytes into [target] through a signed URL, so a large
  /// video is never held in memory.
  Future<void> downloadTo(MediaRef ref, File target);

  /// Deletes the object. Missing objects are not an error, because a delete
  /// that was retried after the server already removed the object is the same
  /// outcome as a first success.
  Future<void> remove(MediaRef ref);
}
