import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chat_pro/core/backup/backup_service.dart';
import 'package:chat_pro/core/db/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

/// The backup slice, end to end on the device: a real database with a real
/// message, a real photo file, the real sealing code, and a Drive that answers
/// in memory instead of over the network.
///
/// Google's own servers are the one thing this cannot reach on an emulator, so
/// the Drive is faked at the HTTP boundary. Everything above it is the code
/// that ships.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a backup is unreadable and a restore brings the chat and its photo back',
      (tester) async {
    final temp = await Directory.systemTemp.createTemp('chatpro_backup_e2e_');
    addTearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    final db = AppDatabase(NativeDatabase.createInBackground(
      File(p.join(temp.path, 'chat_pro_v41.sqlite')),
    ));
    addTearDown(db.close);

    const secretText = 'رسالة سرية في الاختبار';
    const photoName = 'e2e_photo.jpg';
    final mediaDir = Directory(p.join(temp.path, 'sent_media'));
    await mediaDir.create(recursive: true);
    final photo = File(p.join(mediaDir.path, photoName));
    await photo.writeAsBytes(<int>[10, 20, 30, 40, 50]);

    await db.messagesDao.insertMessage(MessagesCompanion(
      id: const Value('e2e-message-1'),
      ownerUid: const Value('owner-e2e'),
      conversationId: const Value('peer-e2e'),
      senderUid: const Value('owner-e2e'),
      senderName: const Value('E2E'),
      type: const Value('image'),
      body: const Value(secretText),
      localFilePath: Value(photo.path),
      fileName: const Value(photoName),
      createdAt: Value(DateTime.now()),
    ));

    final drive = _FakeDrive();
    // A real X25519 seed is 32 bytes; the identity key in a backup is one.
    final seeds = _MemorySeeds('Y2hhdHByby1lMmUtc2VlZC0wMTIzNDU2Nzg5YWJjZGU=');
    final service = BackupService(
      db: db,
      httpClient: drive,
      seedStore: seeds,
      googleTokenOverride: 'e2e-google-token',
      documentsDirectory: () async => temp,
    );

    // ── backup ──────────────────────────────────────────────────────────
    final backedUp = await service.backupNow('e2e-passphrase-1');
    expect(backedUp.ok, isTrue, reason: 'backup said ${backedUp.outcome}');
    expect(backedUp.mediaFiles, 1, reason: 'the photo should be in the backup');

    final uploaded = drive.uploadedBytes;
    expect(uploaded, isNotNull, reason: 'nothing reached Drive');
    final asText = utf8.decode(uploaded!, allowMalformed: true);
    // What Google holds is a sealed envelope: no message text, no file name,
    // and not even the container magic in the clear.
    expect(asText.contains(secretText), isFalse,
        reason: 'the message text was readable in the uploaded file');
    expect(asText.contains(photoName), isFalse,
        reason: 'the file name was readable in the uploaded file');
    expect(asText.contains('CPB1'), isFalse,
        reason: 'the container header was readable in the uploaded file');

    // ── restore on a "new phone" ────────────────────────────────────────
    await photo.delete();
    expect(await photo.exists(), isFalse);

    final restored = await service.restore('e2e-passphrase-1');
    expect(restored.ok, isTrue, reason: 'restore said ${restored.outcome}');
    expect(await photo.exists(), isTrue,
        reason: 'the photo did not come back with the backup');
    expect(await photo.readAsBytes(), <int>[10, 20, 30, 40, 50]);

    final pending = File(p.join(temp.path, restorePendingName));
    expect(await pending.exists(), isTrue,
        reason: 'the database was not staged for the next launch');
    expect(seeds.seed, isNotEmpty);

    // ── the passphrase is the only key ──────────────────────────────────
    final wrong = await service.restore('not-the-passphrase');
    expect(wrong.outcome, BackupOutcome.wrongPassphrase);

    // ── nothing on Drive is not an error the person has to decode ───────
    drive.clear();
    final missing = await service.restore('e2e-passphrase-1');
    expect(missing.outcome, BackupOutcome.noBackup);
  });
}

class _MemorySeeds implements BackupSeedStore {
  _MemorySeeds(this.seed);

  String seed;

  @override
  Future<String?> read() async => seed;

  @override
  Future<void> write(String value) async => seed = value;
}

/// A Drive that keeps the upload in memory and hands it back on download.
class _FakeDrive extends http.BaseClient {
  final Map<String, Uint8List> _files = <String, Uint8List>{};
  Uint8List? uploadedBytes;
  int _nextId = 1;

  void clear() => _files.clear();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    if (request.method == 'GET' && url.path.endsWith('/files')) {
      final body = jsonEncode(<String, dynamic>{
        'files': <Map<String, dynamic>>[
          for (final entry in _files.entries)
            <String, dynamic>{
              'id': entry.key,
              'name': 'chatpro-backup.cpb',
              'modifiedTime': '2026-12-19T10:00:00Z',
              'size': '${entry.value.length}',
            },
        ],
      });
      return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
    }
    if (request.method == 'POST') {
      final body = await request.finalize().toBytes();
      uploadedBytes = _payloadOf(body);
      final id = 'file-${_nextId++}';
      _files[id] = uploadedBytes!;
      final response = jsonEncode(<String, dynamic>{
        'id': id,
        'name': 'chatpro-backup.cpb',
        'modifiedTime': '2026-12-19T10:00:00Z',
        'size': '${uploadedBytes!.length}',
      });
      return http.StreamedResponse(Stream.value(utf8.encode(response)), 200);
    }
    if (request.method == 'GET' && url.queryParameters['alt'] == 'media') {
      final id = url.pathSegments.last;
      final bytes = _files[id];
      return http.StreamedResponse(
        Stream.value(bytes ?? Uint8List(0)),
        bytes == null ? 404 : 200,
      );
    }
    return http.StreamedResponse(Stream.value(<int>[]), 404);
  }

  /// The file part of a multipart/related body, without the framing.
  static Uint8List _payloadOf(List<int> body) {
    const marker = 'Content-Type: application/octet-stream\r\n\r\n';
    final text = latin1.decode(body, allowInvalid: true);
    final start = text.indexOf(marker);
    if (start < 0) return Uint8List.fromList(body);
    final from = start + marker.length;
    final end = text.lastIndexOf('\r\n--');
    if (end <= from) return Uint8List.fromList(body.sublist(from));
    return Uint8List.fromList(body.sublist(from, end));
  }
}
