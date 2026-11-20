import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../auth/user_friendly_error.dart';
import '../supabase/supabase_service.dart';

/// Media storage on Cloudflare R2 (S3-compatible).
///
/// The APK never sees R2 credentials: the `r2-presign` Supabase Edge
/// Function signs a short-lived presigned PUT URL server-side, the client
/// uploads bytes directly to R2, and only the object key is stored in
/// Postgres (rows resolve it to a presigned GET URL when displayed).
class R2StorageService {
  R2StorageService(this._supabase);

  final SupabaseService _supabase;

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
}

final r2StorageServiceProvider = Provider<R2StorageService>((ref) {
  return R2StorageService(ref.watch(supabaseServiceProvider));
});
