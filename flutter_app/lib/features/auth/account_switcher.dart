import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/theme/editorial_tokens.dart';
import 'auth_screen.dart';
import '../settings/settings_ui.dart';
import 'supabase_auth_service.dart';

/// Multi-Account Switcher modal & tile allowing seamless local switching between
/// multiple signed-in profiles on the same device without losing local SQLite histories.
class AccountSwitcherSheet extends ConsumerWidget {
  const AccountSwitcherSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: EditorialTokens.of(context).paper,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      builder: (_) => const AccountSwitcherSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);
    final t = EditorialTokens.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: SettingsLabel(tr(context, ar: 'الحسابات', en: 'Accounts'))),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: EditorialTokens.rowPaddingH - 12, top: 18),
                  child: SettingsDialogAction(
                    label: tr(context, ar: 'إضافة حساب', en: 'Add account'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AuthScreen(isAddingAnotherAccount: true),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SettingsHairline(),
            StreamBuilder<List<LocalAccount>>(
              stream: db.accountsDao.watchAllAccounts(),
              builder: (context, snap) {
                final accounts = snap.data ?? [];
                if (accounts.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(EditorialTokens.rowPaddingH),
                    child: Text(
                      tr(context, ar: 'لا توجد حسابات محلية.', en: 'No local accounts stored.'),
                      style: TextStyle(fontSize: EditorialTokens.previewSize, color: t.inkFaint),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final acc in accounts)
                      SettingsRow(
                        title: acc.displayName,
                        subtitle: '@${acc.username} · ${acc.email}',
                        onTap: () async {
                          if (!acc.isActive) {
                            // The local row is only a cache: make this
                            // account's Supabase session live before the rest
                            // of the app starts using its uid.
                            final restored = await ref
                                .read(authServiceProvider)
                                .activateAccount(acc.uid);
                            if (!restored) {
                              if (context.mounted) {
                                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                  SnackBar(
                                    content: Text(tr(context,
                                        ar: 'انتهت جلسة هذا الحساب. سجّل الدخول من جديد.',
                                        en: 'This account\'s session expired. Sign in again.')),
                                  ),
                                );
                              }
                              return;
                            }
                            await db.accountsDao.switchAccount(acc.uid);
                            ref.read(relayRepositoryProvider).startInboxListener(acc.uid);
                            ref.read(webRtcP2pServiceProvider).startSignaling(acc.uid);
                          }
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        trailing: acc.isActive
                            ? Icon(Icons.check, color: t.accent, size: 22)
                            : SettingsDialogAction(
                                label: tr(context, ar: 'إزالة', en: 'Remove'),
                                destructive: true,
                                onPressed: () async {
                                  await db.accountsDao.removeAccount(acc.uid);
                                },
                              ),
                      ),
                  ],
                );
              },
            ),
            SettingsRow(
              title: tr(context, ar: 'تسجيل خروج الحساب النشط', en: 'Sign out active account'),
              destructive: true,
              onTap: () async {
                final active = await db.accountsDao.getActiveAccount();
                // No local row is not "nothing to do": the Supabase session
                // and its stored token still have to go, which signOut does
                // with a null uid (it falls back to the live session's user).
                final activeUid = active?.uid;
                if (activeUid != null) {
                  await db.accountsDao.removeAccount(activeUid);
                }
                ref.read(relayRepositoryProvider).stopInboxListener();
                ref.read(webRtcP2pServiceProvider).stopSignaling();
                await ref.read(authServiceProvider).signOut(uid: activeUid);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
