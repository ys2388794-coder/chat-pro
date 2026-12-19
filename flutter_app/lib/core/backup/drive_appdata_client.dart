import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// The one file name a backup uses inside the user's own Drive app folder.
const String backupFileName = 'chatpro-backup.cpb';

/// The access token is missing, expired, or lacks the Drive scope. The caller
/// must send the person through a Google sign-in again; it is never retried
/// silently with another account.
class DriveAuthRequired implements Exception {
  const DriveAuthRequired();
}

class DriveBackupFile {
  const DriveBackupFile({
    required this.id,
    required this.name,
    required this.modifiedAt,
    required this.size,
  });

  final String id;
  final String name;
  final DateTime? modifiedAt;
  final int size;
}

/// Minimal Google Drive client for the app-data folder.
///
/// `appDataFolder` is the hidden, app-private space: the person does not see
/// these files in their Drive listing, the app can only touch its own files,
/// and the scope needed is `drive.appdata`, not full Drive access.
class DriveAppDataClient {
  DriveAppDataClient({http.Client? httpClient, required this.accessToken})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final String accessToken;

  static const _base = 'https://www.googleapis.com/drive/v3';
  static const _uploadBase = 'https://www.googleapis.com/upload/drive/v3';

  Map<String, String> get _headers => <String, String>{
        'Authorization': 'Bearer $accessToken',
      };

  /// The newest backup in the app folder, or null when there is none.
  Future<DriveBackupFile?> findBackup([String name = backupFileName]) async {
    final uri = Uri.parse(
      '$_base/files?spaces=appDataFolder'
      "&q=${Uri.encodeQueryComponent("name='$name' and trashed=false")}"
      '&orderBy=modifiedTime desc&pageSize=5'
      '&fields=files(id,name,modifiedTime,size)',
    );
    final response = await _http.get(uri, headers: _headers);
    _check(response);
    final body = jsonDecode(response.body);
    final files = body is Map ? body['files'] : null;
    if (files is! List || files.isEmpty) return null;
    final first = files.first as Map;
    return DriveBackupFile(
      id: first['id'] as String,
      name: first['name'] as String? ?? name,
      modifiedAt: DateTime.tryParse(first['modifiedTime'] as String? ?? ''),
      size: int.tryParse('${first['size'] ?? 0}') ?? 0,
    );
  }

  /// Creates the backup, or replaces [existingId] so one file is kept.
  Future<DriveBackupFile> upload(
    Uint8List bytes, {
    String name = backupFileName,
    String? existingId,
  }) async {
    final boundary = 'chatpro-${DateTime.now().microsecondsSinceEpoch}';
    final metadata = jsonEncode(<String, dynamic>{
      'name': name,
      if (existingId == null) 'parents': <String>['appDataFolder'],
    });
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(metadata))
      ..add(utf8.encode('\r\n--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/octet-stream\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    final uri = Uri.parse(
      existingId == null
          ? '$_uploadBase/files?uploadType=multipart&fields=id,name,modifiedTime,size'
          : '$_uploadBase/files/$existingId?uploadType=multipart&fields=id,name,modifiedTime,size',
    );
    final response = await _http.post(
      uri,
      headers: <String, String>{
        ..._headers,
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: body.takeBytes(),
    );
    _check(response);
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return DriveBackupFile(
      id: data['id'] as String,
      name: data['name'] as String? ?? name,
      modifiedAt: DateTime.tryParse(data['modifiedTime'] as String? ?? ''),
      size: int.tryParse('${data['size'] ?? bytes.length}') ?? bytes.length,
    );
  }

  Future<Uint8List> download(String id) async {
    final response = await _http.get(
      Uri.parse('$_base/files/$id?alt=media'),
      headers: _headers,
    );
    _check(response);
    return response.bodyBytes;
  }

  Future<void> delete(String id) async {
    final response = await _http.delete(
      Uri.parse('$_base/files/$id'),
      headers: _headers,
    );
    _check(response);
  }

  void _check(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      // 403 here is the scope being absent, not a rate limit: both mean the
      // person has to grant Drive access again.
      throw const DriveAuthRequired();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Drive request failed: ${response.statusCode}');
    }
  }
}
