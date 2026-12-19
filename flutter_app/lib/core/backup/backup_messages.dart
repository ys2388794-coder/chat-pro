import 'backup_service.dart';

/// Every word the backup screens say about a result, in one place.
///
/// Plain Arabic first: these lines are read when something went wrong and the
/// person needs to know what to do next, not why the call failed.
String backupOutcomeMessage(
  BackupOutcome outcome, {
  required bool arabic,
  required bool restoring,
}) {
  switch (outcome) {
    case BackupOutcome.done:
      if (restoring) {
        return arabic
            ? 'تم فتح النسخة. اقفل التطبيق وافتحه تاني عشان تتركب.'
            : 'Backup opened. Close the app and open it again to apply it.';
      }
      return arabic
          ? 'تم رفع النسخة المشفرة على درايف.'
          : 'The encrypted backup is on Drive.';
    case BackupOutcome.noBackup:
      return arabic
          ? 'مفيش نسخة محفوظة على درايف الحساب ده. اتأكد إنك سجلت دخول بنفس حساب جوجل اللي عملت بيه النسخة.'
          : 'No backup in this account. Check that you signed in with the same Google account you backed up with.';
    case BackupOutcome.wrongPassphrase:
      return arabic
          ? 'كلمة السر غلط. جرّب تاني بالكلمة اللي كتبتها وقت ما عملت النسخة.'
          : 'Wrong passphrase. Try again with the one you used when you made the backup.';
    case BackupOutcome.corruptBackup:
      return arabic
          ? 'الملف اللي على درايف مش سليم، فمش هنستخدمه. اعمل نسخة جديدة من التليفون القديم.'
          : 'The file on Drive is not a valid backup, so it was not used. Make a new one from the old phone.';
    case BackupOutcome.driveNotConnected:
      return arabic
          ? 'محتاج تسجل دخول بجوجل تاني عشان نوصل لدرايف.'
          : 'Sign in with Google again so Drive can be reached.';
    case BackupOutcome.sessionExpired:
      return arabic
          ? 'الجلسة خلصت. سجّل دخول بجوجل تاني وجرّب.'
          : 'Your session expired. Sign in with Google again and retry.';
    case BackupOutcome.offline:
      return arabic
          ? 'مفيش نت. وصّل الشبكة وجرّب تاني.'
          : 'No connection. Get back online and try again.';
    case BackupOutcome.failed:
      return arabic
          ? 'حصلت مشكلة وإحنا بنعمل العملية. جرّب تاني بعد شوية.'
          : 'Something went wrong. Try again in a moment.';
  }
}

/// How the backup describes what it carries, including the media that was too
/// large to include.
String backupContentsLabel({
  required bool arabic,
  required int mediaFiles,
  required int mediaBytes,
  required int skippedMedia,
}) {
  final size = _size(mediaBytes);
  if (mediaFiles == 0 && skippedMedia == 0) {
    return arabic
        ? 'الرسايل والمحادثات والجهات، من غير صور أو صوت.'
        : 'Messages, chats and contacts, with no photos or audio.';
  }
  final base = arabic
      ? 'معاك $mediaFiles ملف صور وصوت ($size).'
      : 'Includes $mediaFiles photo and audio files ($size).';
  if (skippedMedia == 0) return base;
  return arabic
      ? '$base و$skippedMedia ملف كبير ما اتنقلوش.'
      : '$base $skippedMedia large files were left out.';
}

String _size(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}
