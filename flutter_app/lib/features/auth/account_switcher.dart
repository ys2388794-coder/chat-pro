import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/theme/app_theme.dart';
import 'auth_screen.dart';

/// Multi-Account Switcher modal & tile allowing seamless local switching between
/// multiple signed-in profiles on the same device without losing local SQLite histories.
class AccountSwitcherSheet extends ConsumerWidget {
  const AccountSwitcherSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AccountSwitcherSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Text(
                  'Accounts',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AuthScreen(isAddingAnotherAccount: true),
                      ),
                    );
                  },
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Add Account'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            StreamBuilder<List<LocalAccount>>(
              stream: db.accountsDao.watchAllAccounts(),
              builder: (context, snap) {
                final accounts = snap.data ?? [];
                if (accounts.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No local accounts stored.', textAlign: TextAlign.center),
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: accounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final acc = accounts[index];
                    return FlatSurfaceCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      color: acc.isActive ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45) : null,
                      onTap: () async {
                        if (!acc.isActive) {
                          await db.accountsDao.switchAccount(acc.uid);
                          ref.read(relayRepositoryProvider).startInboxListener(acc.uid);
                          ref.read(webRtcP2pServiceProvider).startSignaling(acc.uid);
                        }
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: theme.colorScheme.surfaceContainerHigh,
                            child: Text(acc.avatar, style: const TextStyle(fontSize: 22)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  acc.displayName,
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '@${acc.username} · ${acc.email}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (acc.isActive)
                            Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
                          else
                            IconButton(
                              tooltip: 'Remove from device',
                              icon: const Icon(Icons.logout_rounded, size: 20),
                              onPressed: () async {
                                await db.accountsDao.removeAccount(acc.uid);
                              },
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
              onPressed: () async {
                final active = await db.accountsDao.getActiveAccount();
                if (active != null) {
                  await db.accountsDao.removeAccount(active.uid);
                }
                ref.read(relayRepositoryProvider).stopInboxListener();
                ref.read(webRtcP2pServiceProvider).stopSignaling();
                // No-op for Local Accounts / when Firebase never started.
                await signOutFirebaseIfAvailable();
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(Icons.power_settings_new_rounded),
              label: const Text('Sign Out Active Account'),
            ),
          ],
        ),
      ),
    );
  }
}
