import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/ai_hub/ai_hub_screen.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/chats/chat_list_screen.dart';
import '../../features/communities/communities_screen.dart';
import '../../features/social/groups/groups_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/social/instants_feed_screen.dart';
import '../../features/social/stories_screen.dart';
import '../db/app_database.dart';
import '../network/relay_repository.dart';
import '../network/webrtc_p2p_service.dart';
import '../security/security_service.dart';
import '../widgets/startup_screen.dart';

final themeModeProvider = StateProvider<ThemeMode>((_) => ThemeMode.system);
final localeProvider = StateProvider<Locale?>((_) => null);

/// Root Gatekeeper handling:
///  1. Master PIN / Biometric App Lock screen
///  2. Active LocalAccount check (routes to AuthScreen if none signed in)
///  3. Main 5-Tab V4.1 Navigation Shell
class AppRootGate extends ConsumerStatefulWidget {
  const AppRootGate({super.key});

  @override
  ConsumerState<AppRootGate> createState() => _AppRootGateState();
}

class _AppRootGateState extends ConsumerState<AppRootGate> with WidgetsBindingObserver {
  bool _listenersStartedForUid = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(sessionLockProvider);
    final db = ref.watch(appDatabaseProvider);

    if (lockState.isChecking) {
      return const StartupSplashScreen(message: 'Checking secure storage');
    }

    if (lockState.initializationError != null) {
      return StartupErrorScreen(
        title: 'Secure storage is unavailable',
        error: lockState.initializationError!,
        onRetry: () => ref.read(sessionLockProvider.notifier).retryInitialization(),
      );
    }

    if (lockState.isAppLocked) {
      return const _AppLockScreen();
    }

    var receivedAccounts = false;
    var initialTimeoutShown = false;
    final accountStream = db.accountsDao.watchAllAccounts().map((accounts) {
      receivedAccounts = true;
      return accounts;
    }).timeout(
      const Duration(seconds: 12),
      onTimeout: (sink) {
        if (!receivedAccounts && !initialTimeoutShown) {
          initialTimeoutShown = true;
          sink.addError(TimeoutException('The local account database did not respond in 12 seconds.'));
        }
      },
    );

    return StreamBuilder<List<LocalAccount>>(
      stream: accountStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return StartupErrorScreen(
            title: 'Local database is unavailable',
            error: snap.error!,
            onRetry: () => ref.invalidate(appDatabaseProvider),
          );
        }
        if (!snap.hasData) {
          return const StartupSplashScreen(message: 'Opening your conversations');
        }
        final accounts = snap.data!;
        final active = accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;
        if (active == null) {
          _listenersStartedForUid = false;
          return const AuthScreen();
        }

        if (!_listenersStartedForUid) {
          _listenersStartedForUid = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            try {
              ref.read(relayRepositoryProvider).startInboxListener(active.uid);
              ref.read(webRtcP2pServiceProvider).startSignaling(active.uid);
            } catch (error, stackTrace) {
              // Firebase is optional during the first frame; local chats remain
              // accessible while a remote relay is unavailable.
              debugPrint('Optional relay startup skipped: $error\n$stackTrace');
            }
          });
        }

        return const MainNavigationShell();
      },
    );
  }
}

class _AppLockScreen extends ConsumerStatefulWidget {
  const _AppLockScreen();

  @override
  ConsumerState<_AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<_AppLockScreen> {
  final _pinCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _tryBiometrics();
  }

  Future<void> _tryBiometrics() async {
    final sec = ref.read(securityServiceProvider);
    if (await sec.isBiometricAvailable() && await sec.isBiometricEnabled()) {
      await ref.read(sessionLockProvider.notifier).unlockAppWithBiometrics();
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitPin() async {
    final ok = await ref.read(sessionLockProvider.notifier).unlockAppWithPin(_pinCtrl.text);
    if (!ok && mounted) {
      setState(() {
        _error = 'Incorrect Master PIN / Password';
        _pinCtrl.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, size: 56, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text('Chat Pro Locked', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _pinCtrl,
                    obscureText: true,
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      labelText: 'Master PIN or Password',
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _submitPin(),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _submitPin,
                      child: const Text('Unlock'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _tryBiometrics,
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: const Text('Use Biometrics'),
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

/// 5-Tab Material 3 Navigation Shell integrating all V4.1 Pillars:
///  0: Chats + Instagram-Style Notes Tray
///  1: Social (24h Stories & Instants Feed)
///  2: Groups & 5,000-Member Mega-Communities
///  3: Multi-Model BYO AI Hub
///  4: Rich User Profile (with Hovering Note Thought Bubble)
class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const ChatListScreen(),
      const _SocialHubTab(),
      const _GroupsAndCommunitiesTab(),
      const AiHubScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: Icon(Icons.chat_bubble_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_motion_outlined),
            selectedIcon: Icon(Icons.auto_awesome_motion_rounded),
            label: 'Feed',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups_rounded),
            label: 'Hubs',
          ),
          NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy_rounded),
            label: 'AI Hub',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class _SocialHubTab extends StatelessWidget {
  const _SocialHubTab();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Social'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '24h Stories'),
              Tab(text: 'Instants Feed'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            StoriesScreen(),
            InstantsFeedScreen(),
          ],
        ),
      ),
    );
  }
}

class _GroupsAndCommunitiesTab extends StatelessWidget {
  const _GroupsAndCommunitiesTab();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Groups & Communities'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Groups (256)'),
              Tab(text: 'Communities (5,000)'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            GroupsScreen(),
            CommunitiesScreen(),
          ],
        ),
      ),
    );
  }
}
