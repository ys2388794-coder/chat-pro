import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/core/backup/backup_messages.dart';
import 'package:chat_pro/core/backup/backup_service.dart';

void main() {
  group('backup messages, Arabic', () {
    String ar(BackupOutcome outcome, {bool restoring = true}) =>
        backupOutcomeMessage(outcome, arabic: true, restoring: restoring);

    test('a wrong passphrase says what to try next', () {
      final message = ar(BackupOutcome.wrongPassphrase);
      expect(message, contains('كلمة السر غلط'));
      expect(message, isNot(contains('Exception')));
    });

    test('no backup found names the account, not a status code', () {
      final message = ar(BackupOutcome.noBackup);
      expect(message, contains('مفيش نسخة'));
      expect(message, contains('جوجل'));
    });

    test('an expired session asks for a new sign-in', () {
      final message = ar(BackupOutcome.sessionExpired);
      expect(message, contains('الجلسة خلصت'));
      expect(message, contains('سجّل دخول'));
    });

    test('no connection tells the person to get back online', () {
      final message = ar(BackupOutcome.offline);
      expect(message, contains('مفيش نت'));
    });

    test('a restore that worked says it applies on the next launch', () {
      final message = ar(BackupOutcome.done);
      expect(message, contains('اقفل التطبيق'));
    });

    test('nothing in the Arabic falls back to English or an error object', () {
      for (final outcome in BackupOutcome.values) {
        final message = ar(outcome);
        expect(message, isNotEmpty);
        expect(RegExp(r'[A-Za-z]').hasMatch(message), isFalse,
            reason: '$outcome leaked English: $message');
      }
    });
  });

  group('backup messages, English', () {
    test('the same outcomes read plainly', () {
      expect(
        backupOutcomeMessage(BackupOutcome.wrongPassphrase,
            arabic: false, restoring: true),
        contains('Wrong passphrase'),
      );
      expect(
        backupOutcomeMessage(BackupOutcome.offline,
            arabic: false, restoring: false),
        contains('No connection'),
      );
    });
  });

  group('what the backup carries', () {
    test('says so when there is no media yet', () {
      final label = backupContentsLabel(
        arabic: true,
        mediaFiles: 0,
        mediaBytes: 0,
        skippedMedia: 0,
      );
      expect(label, contains('من غير صور'));
    });

    test('counts the photos and audio it carries', () {
      final label = backupContentsLabel(
        arabic: true,
        mediaFiles: 12,
        mediaBytes: 5 * 1024 * 1024,
        skippedMedia: 0,
      );
      expect(label, contains('12'));
      expect(label, contains('5.0 MB'));
    });

    test('admits the files it left out', () {
      final label = backupContentsLabel(
        arabic: true,
        mediaFiles: 3,
        mediaBytes: 1024,
        skippedMedia: 2,
      );
      expect(label, contains('2 ملف كبير'));
    });
  });
}
