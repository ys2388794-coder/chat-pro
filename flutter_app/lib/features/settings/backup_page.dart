import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/backup_service.dart';
import '../../core/db/app_database.dart';
import 'settings_ui.dart';

/// Encrypted backup to the person's own Google Drive, and restore from it.
///
/// Two facts the screen says out loud, because getting either wrong costs
/// history: the passphrase is the only key and nothing can recover it, and a
/// restore takes effect on the next launch.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  bool _busy = false;
  String? _status;
  DateTime? _lastBackup;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _ar ? ar : en;

  Future<String?> _askPassphrase({required bool confirm}) {
    final first = TextEditingController();
    final second = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(confirm
              ? _t('كلمة سر النسخة الاحتياطية', 'Backup passphrase')
              : _t('اكتب كلمة سر النسخة', 'Enter the backup passphrase')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: _t('كلمة السر', 'Passphrase'),
                  errorText: error,
                ),
              ),
              if (confirm) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: second,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: _t('تأكيد كلمة السر', 'Confirm passphrase'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                _t(
                  'كلمة السر دي مش بتطلع من التليفون، ولو نسيتها مفيش طريقة نرجّع النسخة.',
                  'This passphrase never leaves the phone. If you forget it, the backup cannot be recovered.',
                ),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(_t('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                final value = first.text;
                if (value.trim().length < 8) {
                  setLocal(() => error = _t('٨ حروف على الأقل', 'At least 8 characters'));
                  return;
                }
                if (confirm && value != second.text) {
                  setLocal(() => error = _t('الكلمتين مش زي بعض', 'The two do not match'));
                  return;
                }
                Navigator.of(ctx).pop(value);
              },
              child: Text(_t('تم', 'Done')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _run(Future<BackupResult> Function(String passphrase) action,
      {required bool restoring}) async {
    if (_busy) return;
    final passphrase = await _askPassphrase(confirm: !restoring);
    if (passphrase == null) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final result = await action(passphrase);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = switch (result.outcome) {
          BackupOutcome.done => restoring
              ? _t(
                  'تم فك النسخة. اقفل التطبيق وافتحه تاني عشان تتركب.',
                  'Restored. Close the app and open it again to apply it.',
                )
              : _t('تم رفع النسخة المشفرة على درايف.',
                  'The encrypted backup is on Drive.'),
          BackupOutcome.noBackup =>
            _t('مفيش نسخة على درايف الحساب ده.', 'No backup in this account.'),
          BackupOutcome.wrongPassphrase =>
            _t('كلمة السر غلط أو الملف اتغيّر.', 'Wrong passphrase, or the file changed.'),
          BackupOutcome.corruptBackup =>
            _t('الملف مش سليم.', 'The backup file is not valid.'),
          BackupOutcome.driveNotConnected => _t(
              'محتاج تسجل دخول بجوجل تاني عشان نوصّل الدرايف.',
              'Sign in with Google again so Drive can be reached.'),
        };
        if (result.ok && !restoring) _lastBackup = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = _t('حصلت مشكلة: $e', 'Something went wrong: $e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = BackupService(db: ref.read(appDatabaseProvider));
    return SettingsPage(
      title: _t('النسخة الاحتياطية المشفرة', 'Encrypted backup'),
      children: [
        SettingsNote(
          _t(
            'النسخة بتتشفّر على التليفون قبل ما تطلع، وبتتحفظ في درايف بتاعك إنت (مش بتاعنا) في مجلد التطبيق المخفي. جوجل ولا السيرفر مش بيشوفوا غير ملف مشفر.',
            'The backup is encrypted on the phone before it leaves it, and it is stored in your own Drive (not ours), in the hidden app folder. Google and the server only ever see an encrypted file.',
          ),
        ),
        SettingsRow(
          title: _t('نسخ احتياطي الآن', 'Back up now'),
          subtitle: _lastBackup == null
              ? _t('مش هيتعمل قبل ما تحط كلمة سر', 'You choose a passphrase first')
              : _t('آخر نسخة: ${_lastBackup.toString()}',
                  'Last backup: ${_lastBackup.toString()}'),
          meta: _busy ? '…' : null,
          onTap: _busy ? null : () => _run(service.backupNow, restoring: false),
        ),
        SettingsRow(
          title: _t('استرجاع من الدرايف', 'Restore from Drive'),
          subtitle: _t(
            'بيستبدل بيانات التطبيق على التليفون ده بالنسخة اللي على درايف، ويشتغل بعد إعادة التشغيل.',
            'Replaces this phone’s app data with the copy on Drive. Takes effect after a restart.',
          ),
          onTap: _busy ? null : () => _run(service.restore, restoring: true),
        ),
        if (_status != null) SettingsNote(_status!),
        SettingsNote(
          _t(
            'الصور والملفات الصوتية مش داخلة في النسخة لحد دلوقتي، الرسايل والمحادثات والجهات بس.',
            'Photos and voice notes are not in the backup yet: messages, chats and contacts are.',
          ),
        ),
      ],
    );
  }
}
