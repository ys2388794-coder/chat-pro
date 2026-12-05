import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../auth/user_friendly_error.dart';
import '../supabase/supabase_service.dart';
import 'attachment_crypto.dart';
import 'attachment_keys.dart';
import 'attachment_ref.dart';

/// Media storage on Cloudflare R2 (S3-compatible).
///
/// The APK never sees R2 credentials: the `r2-presign` Supabase Edge
/// Function signs a short-lived presigned PUT URL server-side, the client
/// uploads bytes directly to R2, and only the object key is stored in
/// Postgres (rows resolve it to a presigned GET URL when displayed).
class R2StorageService {
  R2StorageService(
    this._supabase, {
    AttachmentCrypto? crypto,
    AttachmentKeySource? keys,
  })  : _crypto = crypto ?? AttachmentCrypto(),
        _keys = keys;

  final SupabaseService _supabase;
  final AttachmentCrypto _crypto;
  final AttachmentKeySource? _keys;

  /// Bucket label used in [MediaRef] for R2 objects. R2 has one bucket per
  /// deployment, so this is a label rather than a lookup key; [presignedUrl]
  /// still resolves any key it is given.
  static const String bucketLabel = 'r2';

  /// Uploads [file] under `folder/` and returns its R2 object key.
  Future<String> uploadFile({
    required File file,
    required String folder,
    required String contentType,
  }) async {
    await _supabase.ensureInitialized();
    final fileName = '${DateTime.now().millisecondsSinceEpoch}_${p.basename(file.path)}';

    final response = await _supabase.client.functions.invoke(
      'r2-presign',
      body: {
        'action': 'put',
        'folder': folder,
        'fileName': fileName,
        'contentType': contentType,
      },
    );
    final data = response.data as Map<String, dynamic>?;
    final uploadUrl = data?['uploadUrl'] as String?;
    final key = data?['key'] as String?;
    if (uploadUrl == null || key == null) {
      throw const BackendUnavailableException();
    }

    final bytes = await file.readAsBytes();
    final put = await http.put(
      Uri.parse(uploadUrl),
      headers: {'Content-Type': contentType},
      body: bytes,
    );
    if (put.statusCode < 200 || put.statusCode >= 300) {
      throw const BackendUnavailableException();
    }
    return key;
  }

  /// Resolves an object key to a short-lived presigned GET URL for display.
  Future<String?> presignedUrl(String key) async {
    if (key.isEmpty) return null;
    if (key.startsWith('http')) return key;
    await _supabase.ensureInitialized();
    final response = await _supabase.client.functions.invoke(
      'r2-presign',
      body: {'action': 'get', 'key': key},
    );
    final data = response.data as Map<String, dynamic>?;
    return data?['downloadUrl'] as String?;
  }

  /// Encrypts [file] on the device, uploads the ciphertext to R2 through a
  /// presigned PUT, and returns a [MediaRef] whose wrapped key lets the
  /// conversation open it again. Same contract as the Supabase attachment
  /// path, so either store can serve a message.
  Future<MediaRef> putAttachment({
    required File file,
    required String folder,
    required String myUid,
    required String peerUid,
    String? contentType,
    String? fileName,
  }) async {
    await _supabase.ensureInitialized();
    final name = fileName ?? p.basename(file.path);
    final ext = p.extension(name);

    var source = file;
    File? sealedCopy;
    var wrappedKey = '';
    var uploadType = contentType ?? 'application/octet-stream';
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
        sealedCopy = File(
          '${Directory.systemTemp.path}/cpatt_${DateTime.now().microsecondsSinceEpoch}$ext',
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
          try {
            await sealedCopy.delete();
          } catch (_) {}
          throw const BackendUnavailableException();
        }
      }
    }

    try {
      final response = await _supabase.client.functions.invoke(
        'r2-presign',
        body: {
          'action': 'put',
          'folder': folder,
          'fileName': name,
          'contentType': uploadType,
        },
      );
      final data = response.data as Map<String, dynamic>?;
      final uploadUrl = data?['uploadUrl'] as String?;
      final key = data?['key'] as String?;
      if (uploadUrl == null || key == null) {
        throw const BackendUnavailableException();
      }
      final put = await http.put(
        Uri.parse(uploadUrl),
        headers: {'Content-Type': uploadType},
        body: await source.readAsBytes(),
      );
      if (put.statusCode < 200 || put.statusCode >= 300) {
        throw const BackendUnavailableException();
      }
      return MediaRef(
        bucket: bucketLabel,
        path: key,
        wrappedKey: wrappedKey,
        encrypted: encrypted,
      );
    } finally {
      if (sealedCopy != null) {
        try {
          await sealedCopy.delete();
        } catch (_) {}
      }
    }
  }

  /// Deletes an object so its bytes cannot outlive the message.
  ///
  /// Needs the `delete` action on the `r2-presign` Edge Function; until that
  /// exists the call fails and the caller keeps the ref in its retry outbox.
  Future<void> remove(String key) async {
    if (key.isEmpty) return;
    await _supabase.ensureInitialized();
    await _supabase.client.functions.invoke(
      'r2-presign',
      body: {'action': 'delete', 'key': key},
    );
  }
}

final r2StorageServiceProvider = Provider<R2StorageService>((ref) {
  return R2StorageService(
    ref.watch(supabaseServiceProvider),
    keys: ref.watch(attachmentKeySourceProvider),
  );
});
