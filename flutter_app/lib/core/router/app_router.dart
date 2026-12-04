import 'dart:async';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_screen.dart';
import '../../features/calls/call_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/calls/calls_screen.dart';
import '../../features/chats/chat_list_screen.dart';
import '../../features/communities/communities_screen.dart';
import '../../features/social/groups/groups_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/social/instants_feed_screen.dart';
import '../../features/social/stories_screen.dart';
import '../config/app_config.dart';
import '../db/app_database.dart';
import '../glass/glass_backdrop.dart';
import '../glass/glass_coordinates.dart';
import '../glass/glass_settings.dart';
import '../glass/glass_widgets.dart';
import '../network/relay_repository.dart';
import '../network/webrtc_p2p_service.dart';
import '../security/security_service.dart';
import '../supabase/supabase_service.dart';
import '../theme/app_theme.dart';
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
  String? _listenersStartedUid;
  bool _onboardingPending = false;
  StreamSubscription<P2pEvent>? _callEventSub;
  bool _callScreenOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    OnboardingScreen.hasSeen().then((seen) {
      if (!seen && mounted) setState(() => _onboardingPending = true);
    });
  }

  @override
  void dispose() {
    unawaited(_callEventSub?.cancel() ?? Future.value());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Rings (pushes the CallScreen) when a real media call offer arrives,
  /// unless calls are muted globally or for this contact.
  void _listenForIncomingCalls(LocalAccount active) {
    unawaited(_callEventSub?.cancel() ?? Future.value());
    _callEventSub = ref.read(webRtcP2pServiceProvider).events.listen((event) async {
      if (event is! P2pIncomingCallEvent || _callScreenOpen || !mounted) return;
      try {
        final db = ref.read(appDatabaseProvider);
        final mutedGlobal = await db.settingsDao.getString('mute_calls') == 'true';
        final mutedPeer = await db.settingsDao.getString('mute_calls_${event.peerUid}') == 'true';
        if (mutedGlobal || mutedPeer) return;
        final contact = await db.contactsDao.getContact(active.uid, event.peerUid);
        if (!mounted || _callScreenOpen) return;
        _callScreenOpen = true;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CallScreen(
              peerUid: event.peerUid,
              title: contact?.privateNickname ?? contact?.displayName,
              avatar: contact?.avatar,
              video: event.video,
              incoming: true,
            ),
          ),
        );
        _callScreenOpen = false;
      } catch (_) {
        _callScreenOpen = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_onboardingPending) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: OnboardingScreen(
          onDone: () {
            if (mounted) setState(() => _onboardingPending = false);
          },
        ),
      );
    }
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
          _listenersStartedUid = null;
          return const AuthScreen();
        }

        if (_listenersStartedUid != active.uid) {
          _listenersStartedUid = active.uid;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            try {
              ref.read(relayRepositoryProvider).startInboxListener(active.uid);
              ref.read(webRtcP2pServiceProvider).startSignaling(active.uid);
              _listenForIncomingCalls(active);
              // Link this device to the Clerk user for OneSignal push.
              if (AppConfig.isOneSignalConfigured) {
                try {
                  OneSignal.login(active.uid);
                } catch (_) {}
              }
              unawaited(ref.read(supabaseServiceProvider).touchPresence(active.uid));
              // Auto-sync the profile on startup when authenticated so the
              // user stays discoverable (unique username + last_seen).
              unawaited(() async {
                try {
                  final supabase = ref.read(supabaseServiceProvider);
                  final synced = await supabase.syncClerkProfile(
                    userId: active.uid,
                    username: active.username,
                    displayName: active.displayName,
                    email: active.email,
                    avatarUrl: active.avatar,
                    identityKey: active.publicKey,
                  );
                  if (synced != active.username) {
                    await ref.read(appDatabaseProvider).accountsDao.upsertAndActivate(
                          LocalAccountsCompanion(
                            uid: Value(active.uid),
                            email: Value(active.email),
                            username: Value(synced),
                            displayName: Value(active.displayName),
                            avatar: Value(active.avatar),
                            publicKey: Value(active.publicKey),
                          ),
                        );
                  }
                } catch (_) {
                  // Profile sync retries on next sign-in / foreground.
                }
              }());
              // Keep presence fresh while the app is in the foreground.
              Timer.periodic(const Duration(seconds: 60), (_) async {
                await ref.read(supabaseServiceProvider).touchPresence(active.uid);
              });
            } catch (error, stackTrace) {
              debugPrint('Realtime startup skipped (will retry): $error\n$stackTrace');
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

/// Floating-capsule navigation shell (Telegram-style pill bar):
///  0: Chats (with total unread badge) + stories/notes tray
///  1: Instants (first-class feed tab, Instagram-style)
///  2: Calls
///  3: Profile (avatar destination)
/// Communities/Groups/Stories live on inside Chats via the hub button.
/// The single Gemini assistant lives pinned inside the Chats tab.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    // Measures this engine's FlutterFragCoord convention once (Skia reports
    // logical px, Impeller may report raster px) so the glass shader cannot
    // mis-scale its shape. Falls back to logical px when inconclusive.
    GlassCoordinateProbe.warmUpAfterFirstFrame(
      onMeasured: () {
        // Only fires when the probe actually ran (Android/iOS Impeller); the
        // logical-pixel default needs no rebuild.
        if (mounted) ref.read(glassSettingsProvider).refreshEnvironment();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final glass = ref.watch(glassSettingsProvider);

    return StreamBuilder<List<LocalAccount>>(
      stream: db.accountsDao.watchAllAccounts(),
      builder: (context, accSnap) {
        final accounts = accSnap.data ?? [];
        final me = accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;

        // The whole shell sits inside the liquid-glass backdrop scope: the
        // scaffold (app bar + tab content) is captured as composite/wallpaper
        // layer and only the floating navigation pill is drawn above it as a
        // glass overlay, so the pill refracts the page behind it.
        return GlassScaffoldHost(
          controller: glass,
          // The bottom safe-area inset is handled by the overlay itself so the
          // glass pill floats above the system gesture bar.
          content: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: Scaffold(
              extendBody: true,
              body: IndexedStack(
                index: _tabIndex,
                children: const [
                  ChatListScreen(),
                  InstantsFeedScreen(),
                  CallsScreen(),
                  ProfileScreen(),
                ],
              ),
            ),
          ),
          overlay: Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: DecoratedBox(
                  // Drop shadow lives on the host, not inside the glass shader,
                  // so the refraction stays clean.
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(34),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: GlassNavPill(
                    height: 66,
                    borderRadius: 34,
                    child: Row(
                      children: [
                      _capsuleItem(
                        context,
                        index: 0,
                        icon: Icons.chat_bubble_outline_rounded,
                        selectedIcon: Icons.chat_bubble_rounded,
                        label: 'Chats',
                        badge: me == null
                            ? null
                            : StreamBuilder<List<Conversation>>(
                                stream: db.chatsDao.watchConversations(me.uid),
                                builder: (context, snap) {
                                  final total = (snap.data ?? [])
                                      .fold<int>(0, (sum, c) => sum + c.unreadCount);
                                  if (total <= 0) return const SizedBox.shrink();
                                  return _badge(context, total > 99 ? '99+' : '$total');
                                },
                              ),
                      ),
                      _capsuleItem(
                        context,
                        index: 1,
                        icon: Icons.play_circle_outline_rounded,
                        selectedIcon: Icons.play_circle_rounded,
                        label: 'Instants',
                      ),
                      _capsuleItem(
                        context,
                        index: 2,
                        icon: Icons.call_outlined,
                        selectedIcon: Icons.call_rounded,
                        label: 'Calls',
                      ),
                      _capsuleItem(
                        context,
                        index: 3,
                        icon: Icons.person_outline_rounded,
                        selectedIcon: Icons.person_rounded,
                        label: 'Profile',
                        avatarEmoji: me?.avatar,
                      ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _badge(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: const BoxDecoration(
        color: AppTheme.badgeCoral,
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _capsuleItem(
    BuildContext context, {
    required int index,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    Widget? badge,
    String? avatarEmoji,
  }) {
    final theme = Theme.of(context);
    final selected = _tabIndex == index;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: () => setState(() => _tabIndex = index),
        // Centers the icon+label block inside the fixed-height glass pill
        // (Expanded stretches, a bare Column would stick to the top).
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            decoration: BoxDecoration(
              color: selected
                  ? theme.colorScheme.primary.withValues(alpha: 0.16)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (avatarEmoji != null && index == 3)
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: theme.colorScheme.surfaceContainerHigh,
                        child: Text(avatarEmoji, style: const TextStyle(fontSize: 13)),
                      )
                    else
                      Icon(
                        selected ? selectedIcon : icon,
                        size: 23,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    if (badge != null)
                      PositionedDirectional(
                        top: -5,
                        end: -12,
                        child: badge,
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Communities & Updates hub page (pushed from the Chats app bar):
/// Communities, Groups, 24h Stories.
class CommunitiesHubScreen extends StatelessWidget {
  const CommunitiesHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Communities & Updates'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Communities'),
              Tab(text: 'Groups'),
              Tab(text: 'Stories'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            CommunitiesScreen(),
            GroupsScreen(),
            StoriesScreen(),
          ],
        ),
      ),
    );
  }
}
