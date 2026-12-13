import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import 'attachment_queue.dart';

/// Studio selections are immediate image sends, not composer queue jobs.
/// Keep the bucket-relative name, not the SDK's bucket-prefixed upload result.
Future<Map<String, dynamic>> sendPrivateSticker({
  required SupabaseService service,
  required SupabaseChatService chat,
  required Attachment sticker,
  required String senderId,
  required String senderName,
  required String conversationId,
  required String? notifyPeerUid,
  required void Function() checkThread,
}) async {
  await service.ensureInitialized();
  void check() {
    checkThread();
    if (service.client.auth.currentUser?.id != senderId) {
      throw StateError('Session changed');
    }
  }

  check();
  final path = sticker.objectPath(senderId);
  await service.client.storage
      .from(SupabaseStorageService.bucket)
      .upload(path, File(sticker.path));
  check();
  return chat.sendMessage(
    conversationId: conversationId,
    senderId: senderId,
    senderName: senderName,
    notifyPeerUid: notifyPeerUid,
    type: 'image',
    body: sticker.body,
    fileName: sticker.name,
    fileSizeBytes: sticker.size,
    attachmentId: sticker.id,
    attachmentPath: path,
    checkAttachment: check,
  );
}

Future<String> uploadAttachment(
  SupabaseService service,
  String owner,
  Attachment file,
  AttachmentAttempt attempt,
  bool retry,
) async {
  await service.ensureInitialized();
  attempt.check();
  final client = service.client;
  final session = client.auth.currentSession;
  if (session == null || session.user.id != owner)
    throw StateError('Session changed');
  if (session.isExpired) await client.auth.refreshSession();
  attempt.check();
  final current = client.auth.currentSession;
  if (current == null || current.user.id != owner)
    throw StateError('Session changed');
  const bucket = SupabaseStorageService.bucket;
  final path = file.objectPath(owner);
  await streamAttachment(
    endpoint: Uri.parse('${AppConfig.supabaseUrl}/storage/v1/object/'),
    key: '$bucket/$path',
    token: current.accessToken,
    apiKey: AppConfig.supabaseAnonKey,
    file: file,
    attempt: attempt,
    retry: retry,
  );
  return path;
}

/// Normal (non-resumable) Storage upload. A private client per active slot
/// lets the watchdog close the socket, not just stop awaiting the response.
Future<void> streamAttachment({
  required Uri endpoint,
  required String key,
  required String token,
  required String apiKey,
  required Attachment file,
  required AttachmentAttempt attempt,
  required bool retry,
}) async {
  attempt.check();
  final http = HttpClient();
  attempt.abort = () => http.close(force: true);
  Future<HttpClientRequest> open(String method, String path) async {
    attempt.check();
    final request = await http.openUrl(method, endpoint.resolve(path));
    attempt.check();
    request.followRedirects = false;
    request.headers.set('apikey', apiKey);
    request.headers.set('Authorization', 'Bearer $token');
    return request;
  }

  try {
    // The server may have committed the object before a response was lost.
    // Only reuse our per-send UUID path, never overwrite an existing object.
    if (retry) {
      final probe = await open('HEAD', key);
      final response = await probe.close();
      await response.drain<void>();
      if (response.statusCode == 200 && response.contentLength == file.size)
        return;
      if (response.statusCode != 404 && response.statusCode != 400) {
        throw HttpException('Storage lookup failed: ${response.statusCode}');
      }
    }
    final source = File(file.path);
    if (await source.length() != file.size) throw StateError('File changed');
    final request = await open('POST', key);
    request.contentLength = file.size;
    request.headers.set('Content-Type', switch (file.extension) {
      '.jpeg' || '.jpg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.heic' => 'image/heic',
      '.heif' => 'image/heif',
      '.pdf' => 'application/pdf',
      '.txt' => 'text/plain',
      '.zip' => 'application/zip',
      _ => 'application/octet-stream',
    });
    var sent = 0;
    await for (final chunk in source.openRead()) {
      attempt.check();
      request.add(chunk);
      await request.flush();
      sent += chunk.length;
      attempt.progress(sent);
    }
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Storage upload failed: ${response.statusCode}');
    }
  } finally {
    attempt.abort = null;
    http.close(force: true);
  }
}

// Only persist a bucket-relative object name. Never infer it from a legacy
// media_key, local path or URL (including a previously signed URL).
String? chatObjectPath(Object? value) {
  if (value is! String ||
      !RegExp(r'^chats/[\w-]+/[\w-]+(?:\.[A-Za-z0-9]+)?$').hasMatch(value))
    return null;
  return value;
}

String? cachedAttachmentPath(String metadata) {
  try {
    return chatObjectPath(jsonDecode(metadata)['media_path']);
  } catch (_) {
    return null;
  }
}

String attachmentUnavailable(bool arabic) =>
    arabic ? 'الملف غير متاح' : 'File unavailable';

/// No URL cache. Only the viewer's Storage client can authorize an open.
/// Signing and transport errors can contain tokens: never forward or log them.
class ChatAttachmentReader {
  ChatAttachmentReader(this._service, this._viewer);
  final SupabaseService _service;
  final String _viewer;

  bool get _current => _service.client.auth.currentSession?.user.id == _viewer;

  Future<Uri?> _sign(String? path) async {
    if (path == null || chatObjectPath(path) == null) return null;
    await _service.ensureInitialized();
    if (!_current) return null;
    const bucket = SupabaseStorageService.bucket;
    final signed = await _service.client.storage
        .from(bucket)
        .createSignedUrl(path, 60);
    final uri = Uri.parse(signed);
    if (!_current ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        !uri.path.endsWith('/object/sign/$bucket/$path') ||
        (uri.queryParameters['token'] ?? '').isEmpty)
      return null;
    return uri;
  }

  // Keep signed photo URLs out of widget diagnostics and the image cache.
  Future<Uint8List?> photo(String? path) async {
    try {
      final uri = await _sign(path);
      if (uri == null) return null;
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      if (!_current || response.statusCode != 200) return null;
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  Future<bool> openDocument(
    String? path, {
    required int maxViews,
    required Future<bool> Function(Uri) open,
  }) async {
    if (maxViews != 0) return false;
    try {
      final uri = await _sign(path);
      return uri != null && _current && await open(uri);
    } catch (_) {
      return false;
    }
  }
}
