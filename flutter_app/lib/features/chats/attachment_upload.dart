import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/config/app_config.dart';
import '../../core/crypto/e2ee_service.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import 'attachment_queue.dart';

/// Studio selections are immediate image sends, not composer queue jobs.
/// Keep the bucket-relative name, not the SDK's bucket-prefixed upload result.
Future<Map<String, dynamic>> sendPrivateSticker({
  required SupabaseService service,
  required SupabaseChatService chat,
  required E2eeService e2ee,
  required Attachment sticker,
  required String senderId,
  required String senderName,
  required String conversationId,
  required String? notifyPeerUid,
  required String? toUid,
  required String? peerPublicKey,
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
  final sealed = await sealAttachmentFile(e2ee, sticker, senderId);
  check();
  final path = sticker.sealedObjectPath(senderId);
  await service.client.storage
      .from(SupabaseStorageService.bucket)
      .upload(path, File(sealed.file.path));
  check();
  return chat.sendMessage(
    conversationId: conversationId,
    senderId: senderId,
    senderName: senderName,
    notifyPeerUid: notifyPeerUid,
    toUid: toUid,
    peerPublicKey: peerPublicKey,
    type: 'image',
    body: sticker.body,
    fileName: sticker.name,
    fileSizeBytes: sticker.size,
    fileKey: sealed.key,
    attachmentId: sticker.id,
    attachmentPath: path,
    checkAttachment: check,
  );
}

/// Encrypts [file] into a temporary file and returns both the ciphertext and
/// the base64 key that must travel inside the sealed message.
Future<({File file, String key})> sealAttachmentFile(
  E2eeService e2ee,
  Attachment file,
  String owner,
) async {
  final key = e2ee.newFileKey();
  final dir = await getTemporaryDirectory();
  final target = File(p.join(dir.path, 'sealed_${owner}_${file.id}.bin'));
  await e2ee.sealFile(File(file.path), key, target);
  return (file: target, key: base64Encode(key));
}

/// Uploads only ciphertext. Returns the bucket-relative object path.
Future<String> uploadSealedAttachment(
  SupabaseService service,
  E2eeService e2ee,
  String owner,
  Attachment file,
  AttachmentAttempt attempt,
  bool retry,
) async {
  await service.ensureInitialized();
  attempt.check();
  final session = service.client.auth.currentSession;
  if (session == null || session.user.id != owner) {
    throw StateError('Session changed');
  }
  final sealed = await sealAttachmentFile(e2ee, file, owner);
  file.sealedKey = sealed.key;
  attempt.check();
  final path = file.sealedObjectPath(owner);
  await streamSealedAttachment(
    endpoint: Uri.parse('${AppConfig.supabaseUrl}/storage/v1/object/'),
    key: '${SupabaseStorageService.bucket}/$path',
    token: session.accessToken,
    apiKey: AppConfig.supabaseAnonKey,
    source: sealed.file,
    attempt: attempt,
    retry: retry,
  );
  return path;
}

Future<void> streamSealedAttachment({
  required Uri endpoint,
  required String key,
  required String token,
  required String apiKey,
  required File source,
  required AttachmentAttempt attempt,
  required bool retry,
}) async {
  attempt.check();
  final httpClient = HttpClient();
  attempt.abort = () => httpClient.close(force: true);
  try {
    final size = await source.length();
    Future<HttpClientRequest> open(String method, String path) async {
      attempt.check();
      final request = await httpClient.openUrl(method, endpoint.resolve(path));
      attempt.check();
      request.followRedirects = false;
      request.headers.set('apikey', apiKey);
      request.headers.set('Authorization', 'Bearer $token');
      return request;
    }

    if (retry) {
      final probe = await open('HEAD', key);
      final response = await probe.close();
      await response.drain<void>();
      if (response.statusCode == 200 && response.contentLength == size) return;
      if (response.statusCode != 404 && response.statusCode != 400) {
        throw HttpException('Storage lookup failed: ${response.statusCode}');
      }
    }
    final request = await open('POST', key);
    request.contentLength = size;
    request.headers.set('Content-Type', 'application/octet-stream');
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
    httpClient.close(force: true);
  }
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

/// The AES key of a sealed attachment, stored with the message metadata when
/// the body was opened. Null for media sent before sealing existed.
Uint8List? attachmentFileKey(String metadata) {
  try {
    final raw = jsonDecode(metadata);
    if (raw is! Map) return null;
    final value = raw['fileKey'];
    if (value is! String || value.isEmpty) return null;
    final bytes = base64Decode(value);
    return bytes.length == 32 ? bytes : null;
  } catch (_) {
    return null;
  }
}

/// True when the row could not be opened on this device.
bool attachmentSealedUnreadable(String metadata) {
  try {
    final raw = jsonDecode(metadata);
    return raw is Map && raw['sealed'] == true;
  } catch (_) {
    return false;
  }
}

/// No URL cache. Only the viewer's Storage client can authorize an open.
/// Signing and transport errors can contain tokens: never forward or log them.
///
/// Sealed attachments are fetched as ciphertext and opened on this device.
/// The server can serve the bytes; it has no key for them.
class ChatAttachmentReader {
  ChatAttachmentReader(this._service, this._viewer, [E2eeService? e2ee])
      : _e2ee = e2ee ?? E2eeService();

  final SupabaseService _service;
  final String _viewer;
  final E2eeService _e2ee;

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

  /// Keep signed photo URLs out of widget diagnostics and the image cache.
  Future<Uint8List?> photo(String? path, {Uint8List? key}) async {
    try {
      final uri = await _sign(path);
      if (uri == null) return null;
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      if (!_current || response.statusCode != 200) return null;
      if (key == null) return response.bodyBytes;
      return await _e2ee.openFileBytes(response.bodyBytes, key);
    } catch (_) {
      return null;
    }
  }

  Future<bool> openDocument(
    String? path, {
    required int maxViews,
    Uint8List? key,
    required Future<bool> Function(Uri) open,
  }) async {
    if (maxViews != 0) return false;
    try {
      final uri = await _sign(path);
      if (uri == null || !_current) return false;
      if (key == null) return await open(uri);
      // Sealed: download the ciphertext, open it here, hand the caller a
      // temporary plaintext file. The plaintext never reaches Storage.
      final response = await http.get(uri).timeout(const Duration(seconds: 60));
      if (!_current || response.statusCode != 200) return false;
      final clear = await _e2ee.openFileBytes(response.bodyBytes, key);
      if (clear == null) return false;
      final dir = await getTemporaryDirectory();
      final file = File(p.join(
        dir.path,
        'opened_${DateTime.now().microsecondsSinceEpoch}.bin',
      ));
      await file.writeAsBytes(clear, flush: true);
      return await open(Uri.file(file.path));
    } catch (_) {
      return false;
    }
  }
}
