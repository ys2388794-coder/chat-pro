import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/backup_messages.dart';
import '../../core/backup/backup_service.dart';
import '../../core/db/app_database.dart';

/// Set once the restore offer has been answered or skipped, so it is asked
/// exactly once per phone.
const String restoreOfferAskedKey = 'backup_restore_offered';

/// Offers to bring the history back from Drive before the first message
/// lands on a new phone.
///
/// It sits in front of the app shell, but never blocks it: until the check
/// finishes the shell is already on screen, and a database that cannot answer
/// simply means no offer.
class RestoreOfferGate extends ConsumerStatefulWidget {
  const RestoreOfferGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RestoreOfferGate> createState() => _RestoreOfferGateState();
}

class _RestoreOfferGateState extends ConsumerState<RestoreOfferGate> {
  bool _decided = false;
  bool _offer = false;

  @override
  void initState() {
    super.initState();
    unawaited(_decide());
  }

  Future<void> _decide() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final service = BackupService(db: db);
      // Only a Google session can reach Drive at all. Without one there is
      // nothing to offer, and the app opens straight into the chats.
      if (service.googleAccessToken == null) {
        if (mounted) setState(() => _decided = true);
        return;
      }
      final asked = await db.settingsDao.getString(restoreOfferAskedKey);
      if (asked == 'true') {
        if (mounted) setState(() => _decided = true);
        return;
      }
      final count = await db.messagesDao.countAll();
      if (count > 0) {
        // This phone already has history: a restore would replace it, so the
        // offer belongs in settings, not in front of the app.
        await db.settingsDao.setString(restoreOfferAskedKey, 'true');
        if (mounted) setState(() => _decided = true);
        return;
      }
      // Only offer when there is something to restore. Someone with no
      // backup never meets this screen, and a check that cannot answer
      // (offline, Drive scope gone) is not an offer either: the app just
      // opens. Nothing is written to the settings in that case, so a backup
      // made later still gets offered.
      final latest = await service
          .latestBackup()
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (latest == null) {
        if (mounted) setState(() => _decided = true);
        return;
      }
      if (mounted) {
        setState(() {
          _decided = true;
          _offer = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _decided = true);
    }
  }

  Future<void> _dismiss() async {
    try {
      await ref
          .read(appDatabaseProvider)
          .settingsDao
          .setString(restoreOfferAskedKey, 'true');
    } catch (_) {
      // The offer coming back once more is better than blocking on a write.
    }
    if (mounted) setState(() => _offer = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_decided) return widget.child;
    if (_offer) return RestoreOfferScreen(onDone: _dismiss);
    return widget.child;
  }
}

/// The screen itself: one passphrase field, one button, plain words.
class RestoreOfferScreen extends ConsumerStatefulWidget {
  const RestoreOfferScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<RestoreOfferScreen> createState() => _RestoreOfferScreenState();
}

class _RestoreOfferScreenState extends ConsumerState<RestoreOfferScreen> {
  final _passphrase = TextEditingController();
  bool _busy = false;
  bool _restored = false;
  String? _message;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _ar ? ar : en;

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_busy) return;
    final value = _passphrase.text.trim();
    if (value.length < 8) {
      setState(() => _message = _t('اكتب كلمة السر كاملة', 'Type the full passphrase'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final service = BackupService(db: ref.read(appDatabaseProvider));
    final result = await service.restore(value);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _restored = result.ok;
      _message = backupOutcomeMessage(
        result.outcome,
        arabic: _ar,
        restoring: true,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_download_rounded,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _t('عندك محادثات قديمة على درايف؟',
                        'Have older chats on Drive?'),
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _t(
                      'لو كنت عملت نسخة مشفرة من تليفونك القديم، اكتب كلمة السر هنا ونرجّع الرسايل والصور والصوت قبل ما تبدأ.',
                      'If you made an encrypted backup on your old phone, type its passphrase here and the messages, photos and voice notes come back before you start.',
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _passphrase,
                    obscureText: true,
                    enabled: !_busy && !_restored,
                    decoration: InputDecoration(
                      labelText: _t('كلمة سر النسخة', 'Backup passphrase'),
                    ),
                    onSubmitted: (_) => _restore(),
                  ),
                  const SizedBox(height: 16),
                  if (_busy) const LinearProgressIndicator(minHeight: 2),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _restored
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy || _restored ? null : _restore,
                      child: Text(_t('استرجاع المحادثات', 'Restore my chats')),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : widget.onDone,
                      child: Text(_restored
                          ? _t('تمام', 'Done')
                          : _t('مش دلوقتي، ابدأ من الأول', 'Not now, start fresh')),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _t(
                      'مفيش كلمة سر معانا ومش بنقدر نرجّعها. لو ضاعت، النسخة مش هتفتح.',
                      'We do not have your passphrase and cannot recover it. If it is lost, the backup will not open.',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
