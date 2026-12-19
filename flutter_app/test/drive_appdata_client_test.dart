import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:chat_pro/core/backup/drive_appdata_client.dart';

/// A Drive that lives in memory: no network, no account, and the same HTTP
/// shape the real one answers with.
class _FakeDrive extends http.BaseClient {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  int nextId = 1;
  int status = 200;
  String? lastPostUrl;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (status != 200) {
      return http.StreamedResponse(Stream.value(<int>[]), status);
    }
    final url = request.url;
    if (request.method == 'GET' && url.path.endsWith('/files')) {
      final body = jsonEncode(<String, dynamic>{
        'files': <Map<String, dynamic>>[
          for (final entry in files.entries)
            <String, dynamic>{
              'id': entry.key,
              'name': backupFileName,
              'modifiedTime': '2026-12-19T10:00:00Z',
              'size': '${entry.value.length}',
            },
        ],
      });
      return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
    }
    if (request.method == 'POST') {
      lastPostUrl = url.toString();
      final bytes = await request.finalize().toBytes();
      final id = 'file-${nextId++}';
      files[id] = bytes;
      final body = jsonEncode(<String, dynamic>{
        'id': id,
        'name': backupFileName,
        'modifiedTime': '2026-12-19T10:00:00Z',
        'size': '${bytes.length}',
      });
      return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
    }
    if (request.method == 'GET' && url.queryParameters['alt'] == 'media') {
      final id = url.pathSegments.last;
      return http.StreamedResponse(
        Stream.value(files[id] ?? Uint8List(0)),
        files.containsKey(id) ? 200 : 404,
      );
    }
    if (request.method == 'DELETE') {
      files.remove(url.pathSegments.last);
      return http.StreamedResponse(Stream.value(<int>[]), 204);
    }
    return http.StreamedResponse(Stream.value(<int>[]), 404);
  }
}

void main() {
  group('Drive app folder client', () {
    test('finds nothing in an empty app folder', () async {
      final client = DriveAppDataClient(
        accessToken: 'token',
        httpClient: _FakeDrive(),
      );
      expect(await client.findBackup(), isNull);
    });

    test('uploads the sealed bytes and finds them again', () async {
      final drive = _FakeDrive();
      final client = DriveAppDataClient(accessToken: 'token', httpClient: drive);
      final payload = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]);

      final uploaded = await client.upload(payload);
      expect(uploaded.id, isNotEmpty);
      expect(drive.files, hasLength(1));
      // The multipart body carries the payload unchanged.
      expect(String.fromCharCodes(drive.files.values.first), contains(payload
          .map((b) => String.fromCharCode(b))
          .join()));

      final found = await client.findBackup();
      expect(found, isNotNull);
      expect(found!.id, uploaded.id);
    });

    test('replaces the previous file instead of piling up copies', () async {
      final drive = _FakeDrive();
      final client = DriveAppDataClient(accessToken: 'token', httpClient: drive);
      final first = await client.upload(Uint8List.fromList(<int>[1]));
      expect(drive.lastPostUrl, isNot(contains(first.id)));
      await client.upload(Uint8List.fromList(<int>[2]), existingId: first.id);
      // A replacement updates that file, so Drive keeps one backup.
      expect(drive.lastPostUrl, contains('/files/${first.id}'));
    });

    test('a dead session is its own error, not a generic failure', () async {
      final drive = _FakeDrive()..status = 401;
      final client = DriveAppDataClient(accessToken: 'expired', httpClient: drive);
      await expectLater(client.findBackup(), throwsA(isA<DriveAuthRequired>()));
    });

    test('a scope without Drive access is the same error', () async {
      final drive = _FakeDrive()..status = 403;
      final client = DriveAppDataClient(accessToken: 'token', httpClient: drive);
      await expectLater(client.findBackup(), throwsA(isA<DriveAuthRequired>()));
    });

    test('a server error is not mistaken for an auth problem', () async {
      final drive = _FakeDrive()..status = 500;
      final client = DriveAppDataClient(accessToken: 'token', httpClient: drive);
      await expectLater(client.findBackup(), throwsA(isA<StateError>()));
    });
  });
}
