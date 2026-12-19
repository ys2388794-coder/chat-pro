import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/core/backup/backup_service.dart';
import 'package:chat_pro/core/backup/drive_appdata_client.dart';

Directory _docs() => Directory.systemTemp.createTempSync('chatpro_backup_media_');

void main() {
  group('backup media', () {
    late Directory docs;

    setUp(() => docs = _docs());
    tearDown(() {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    });

    test('carries photos and voice notes from both media folders', () async {
      final sent = Directory('${docs.path}/sent_media')..createSync(recursive: true);
      final received = Directory('${docs.path}/received_media')..createSync(recursive: true);
      File('${sent.path}/m1_photo.jpg').writeAsBytesSync(<int>[1, 2, 3, 4]);
      File('${received.path}/m2_voice.m4a').writeAsBytesSync(<int>[9, 8, 7]);
      // Something outside the media folders is not a backup's business.
      File('${docs.path}/chat_pro_v41.sqlite').writeAsBytesSync(<int>[5, 5, 5]);

      final snapshot = await collectMedia(docs);

      // Roots are walked in the order the app declares them, so a restore
      // writes the same layout back every time.
      expect(snapshot.files.map((f) => f.path).toList(),
          <String>['sent_media/m1_photo.jpg', 'received_media/m2_voice.m4a']);
      expect(snapshot.bytes, 7);
      expect(snapshot.skipped, 0);
      expect(snapshot.files.first.bytes, Uint8List.fromList(<int>[1, 2, 3, 4]));
      expect(snapshot.files.last.bytes, Uint8List.fromList(<int>[9, 8, 7]));
    });

    test('leaves out a file too large to carry, and says how many', () async {
      final sent = Directory('${docs.path}/sent_media')..createSync(recursive: true);
      File('${sent.path}/small.jpg').writeAsBytesSync(<int>[1, 2, 3]);
      File('${sent.path}/huge.mp4').writeAsBytesSync(Uint8List(64));

      final snapshot = await collectMedia(docs, maxFileBytes: 32);

      expect(snapshot.files.map((f) => f.path).toList(), <String>['sent_media/small.jpg']);
      expect(snapshot.skipped, 1);
    });

    test('an empty phone is a valid backup with no media', () async {
      final snapshot = await collectMedia(docs);
      expect(snapshot.files, isEmpty);
      expect(snapshot.bytes, 0);
      expect(snapshot.skipped, 0);
    });
  });

  group('failure mapping', () {
    test('a missing Google session is not reported as a network problem', () {
      expect(
        BackupService.outcomeOf(const SocketException('offline')),
        BackupOutcome.offline,
      );
      expect(
        BackupService.outcomeOf(const DriveAuthRequired()),
        BackupOutcome.sessionExpired,
      );
      expect(
        BackupService.outcomeOf(StateError('boom')),
        BackupOutcome.failed,
      );
    });
  });
}
