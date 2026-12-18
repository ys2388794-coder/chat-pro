import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/user_friendly_error.dart';
import '../supabase/supabase_service.dart';

/// Media storage on Supabase Storage (free tier) — bucket `chat-pro-media`.
///
/// Avatars, covers, chat photos/videos, voice notes, stories and instants
/// are uploaded here; the returned public URL (or object path) is what gets
/// stored in Postgres message/profile rows.
class SupabaseStorageService {
  SupabaseStorageService(this._supabase);

  final SupabaseService _supabase;

  static const bucket = 'chat-pro-media';

  /// Uploads [file] under `folder/` and returns its public URL.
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

  /// Uploads ciphertext and returns the bucket-relative object path. No URL:
  /// the bucket is private, and a URL to ciphertext is useless to the reader
  /// that has no key anyway.
  Future<String> uploadSealedFile({
    required File file,
    required String folder,
  }) async {
    await _supabase.ensureInitialized();
    final objectPath =
        '$folder/${DateTime.now().millisecondsSinceEpoch}_${file.path.hashCode.abs()}.bin';
    try {
      await _supabase.client.storage.from(bucket).upload(
            objectPath,
            file,
            fileOptions: const FileOptions(
              contentType: 'application/octet-stream',
              upsert: true,
            ),
          );
    } catch (_) {
      throw const BackendUnavailableException();
    }
    return objectPath;
  }

  /// Uploads raw bytes (e.g. recorded voice notes) and returns a public URL.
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
}

final supabaseStorageServiceProvider = Provider<SupabaseStorageService>((ref) {
  return SupabaseStorageService(ref.watch(supabaseServiceProvider));
});
