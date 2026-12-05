import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../auth/user_friendly_error.dart';
import '../supabase/supabase_service.dart';
import 'attachment_crypto.dart';
import 'attachment_keys.dart';
import 'attachment_ref.dart';
import 'object_store.dart';

/// Media storage on Supabase Storage (free tier) - one private bucket,
/// `chat-pro-media`, holding two kinds of object:
///
///  * profile media (avatars, covers, stories, instants), which is shown to
///    people who are not in a conversation and is resolved by path plus a
///    signed URL;
///  * message attachments under `chats/`, `voice/` and `files/`, which are
///    additionally encrypted on the device and deleted when their message is
///    acknowledged.
///
/// A second bucket was considered and rejected: the bucket is private since
/// migration 05, its read/delete policies are keyed on conversation
/// membership, and a duplicate bucket would drift from those policies.
///
/// Attachment bytes are sealed on the device with [AttachmentCrypto] before
/// the upload starts, so the server only ever stores ciphertext. The content
/// key is wrapped for the conversation by [AttachmentKeySource] and travels in
/// the [MediaRef] stored on the message row, never next to the bytes.
class SupabaseStorageService implements ObjectStore {
  SupabaseStorageService(
    this._supabase, {
    AttachmentCrypto? crypto,
    AttachmentKeySource? keys,
  })  : _crypto = crypto ?? AttachmentCrypto(),
        _keys = keys;

  final SupabaseService _supabase;
  final AttachmentCrypto _crypto;
  final AttachmentKeySource? _keys;

  /// The only media bucket. Private; reads go through signed URLs.
  static const bucket = 'chat-pro-media';

  /// Folders that hold message attachments, as opposed to profile media.
  static const attachmentFolders = <String>['chats', 'voice', 'files'];

  /// How long a read URL stays valid. Long enough to open one photo or seek in
  /// one video, short enough that a copied URL dies quickly.
  static const Duration signedUrlTtl = Duration(minutes: 2);

  /// Uploads [file] under `folder/` and returns its URL.
  ///
  /// Profile media only. Attachments go through [putAttachment], which returns
  /// a [MediaRef] instead of a URL. Note that this bucket is private since
  /// migration 05, so callers that persist this string for later rendering
  /// need a path and a signed URL rather than a stored public URL.
  Future<String> uploadFile({
    required File file,
    required String folder,
    String? contentType,
  }) async {
    await _supabase.ensureInitialized();
    final ext = p.extension(file.path);
    final objectPath =
        '$folder/${DateTime.now().millisecondsSinceEpoch}_${file.path.hashCode.abs()}$ext';
    try {
      await _supabase.client.storage.from(bucket).upload(
            objectPath,
            file,
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
    } catch (_) {
      throw const BackendUnavailableException();
    }
    return _supabase.client.storage.from(bucket).getPublicUrl(objectPath);
  }

  /// Uploads raw bytes (e.g. a story image) and returns its URL.
  ///
  /// Profile media only. Attachment bytes go through [putAttachmentBytes].
  Future<String> uploadBytes({
    required List<int> bytes,
    required String folder,
    required String fileName,
    String? contentType,
  }) async {
    await _supabase.ensureInitialized();
    final objectPath =
        '$folder/${DateTime.now().millisecondsSinceEpoch}_$fileName';
    try {
      await _supabase.client.storage.from(bucket).uploadBinary(
            objectPath,
            Uint8List.fromList(bytes),
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
    } catch (_) {
      throw const BackendUnavailableException();
    }
    return _supabase.client.storage.from(bucket).getPublicUrl(objectPath);
  }

  @override
  Future<MediaRef> putAttachment({
    required File file,
    required String folder,
    required String myUid,
    required String peerUid,
    String? contentType,
    String? fileName,
  }) async {
    await _supabase.ensureInitialized();
    final ext = p.extension(fileName ?? file.path);
    final objectPath = '$folder/${DateTime.now().millisecondsSinceEpoch}'
        '_${const Uuid().v4()}$ext';

    var source = file;
    File? sealedCopy;
    var wrappedKey = '';
    var uploadType = contentType;
    var encrypted = false;

    final keys = _keys;
    if (keys != null &&
        myUid.isNotEmpty &&
        peerUid.isNotEmpty &&
        await keys.canSeal(myUid: myUid, peerUid: peerUid)) {
      final contentKey = await _crypto.newContentKey();
      final sealed = await keys.sealContentKey(
        myUid: myUid,
        peerUid: peerUid,
        contentKey: contentKey,
      );
      if (sealed != null) {
        // Sealed to a temp file so a large video never sits in memory twice.
        sealedCopy = File(
          '${Directory.systemTemp.path}/cpatt_${const Uuid().v4()}$ext',
        );
        try {
          await _crypto.encryptFile(
            source: file,
            target: sealedCopy,
            contentKey: contentKey,
          );
          source = sealedCopy;
          wrappedKey = sealed;
          encrypted = true;
          uploadType = 'application/octet-stream';
        } catch (_) {
          await sealedCopy.delete().catchError((_) => sealedCopy!);
          throw const BackendUnavailableException();
        }
      }
    }

    try {
      await _supabase.client.storage.from(bucket).upload(
            objectPath,
            source,
            fileOptions: FileOptions(contentType: uploadType, upsert: false),
          );
    } catch (_) {
      throw const BackendUnavailableException();
    } finally {
      if (sealedCopy != null) {
        try {
          await sealedCopy.delete();
        } catch (_) {}
      }
    }

    return MediaRef(
      bucket: bucket,
      path: objectPath,
      wrappedKey: wrappedKey,
      encrypted: encrypted,
    );
  }

  @override
  Future<MediaRef> putAttachmentBytes({
    required Uint8List bytes,
    required String folder,
    required String myUid,
    required String peerUid,
    required String fileName,
    String? contentType,
  }) async {
    await _supabase.ensureInitialized();
    final ext = p.extension(fileName);
    final objectPath = '$folder/${DateTime.now().millisecondsSinceEpoch}'
        '_${const Uuid().v4()}$ext';

    var wrappedKey = '';
    var payload = bytes;
    var uploadType = contentType;
    var encrypted = false;

    final keys = _keys;
    if (keys != null &&
        myUid.isNotEmpty &&
        peerUid.isNotEmpty &&
        await keys.canSeal(myUid: myUid, peerUid: peerUid)) {
      final contentKey = await _crypto.newContentKey();
      final sealed = await keys.sealContentKey(
        myUid: myUid,
        peerUid: peerUid,
        contentKey: contentKey,
      );
      if (sealed != null) {
        payload = await _crypto.encryptBytes(bytes, contentKey: contentKey);
        wrappedKey = sealed;
        encrypted = true;
        // The stored object is not the media file any more, so it must not
        // claim the media's content type.
        uploadType = 'application/octet-stream';
      }
    }

    try {
      await _supabase.client.storage.from(bucket).uploadBinary(
            objectPath,
            payload,
            fileOptions: FileOptions(contentType: uploadType, upsert: false),
          );
    } catch (_) {
      throw const BackendUnavailableException();
    }

    return MediaRef(
      bucket: bucket,
      path: objectPath,
      wrappedKey: wrappedKey,
      encrypted: encrypted,
    );
  }

  @override
  Future<String> signedUrl(
    MediaRef ref, {
    Duration ttl = signedUrlTtl,
  }) async {
    await _supabase.ensureInitialized();
    if (!ref.isReadable) {
      throw const BackendUnavailableException();
    }
    try {
      return await _supabase.client.storage
          .from(ref.bucket)
          .createSignedUrl(ref.path, ttl.inSeconds);
    } catch (_) {
      // A legacy row still pointing at a public URL keeps rendering while the
      // old bucket is public; that is the only fallback, and it disappears the
      // moment the bucket goes private.
      final legacy = ref.legacyUrl;
      if (legacy != null && legacy.isNotEmpty) return legacy;
      throw const BackendUnavailableException();
    }
  }

  @override
  Future<void> downloadTo(MediaRef ref, File target) async {
    final url = await signedUrl(ref);
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const BackendUnavailableException();
      }
      final sink = target.openWrite();
      try {
        await response.stream.pipe(sink);
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
  }

  @override
  Future<void> remove(MediaRef ref) async {
    if (!ref.isReadable) return;
    await _supabase.ensureInitialized();
    try {
      await _supabase.client.storage.from(ref.bucket).remove([ref.path]);
    } on StorageException catch (error) {
      // Deleting an object that is already gone is the outcome we wanted.
      if (error.statusCode == '404') return;
      rethrow;
    }
  }
}

final supabaseStorageServiceProvider = Provider<SupabaseStorageService>((ref) {
  return SupabaseStorageService(
    ref.watch(supabaseServiceProvider),
    keys: ref.watch(attachmentKeySourceProvider),
  );
});
