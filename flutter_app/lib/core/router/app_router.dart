import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/backup/restore_offer_screen.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/auth/password_reset_screen.dart';
import '../../features/auth/supabase_auth_service.dart';
import '../../features/calls/call_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/calls/calls_screen.dart';
import '../../features/chats/chat_list_screen.dart';
import '../../features/communities/communities_screen.dart';
import '../../features/social/groups/groups_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/chats/find_friends_screen.dart';
import '../../features/social/status_strip.dart';
import '../../features/social/stories_screen.dart';
import '../db/app_database.dart';
import '../glass/glass_backdrop.dart';
import '../glass/glass_settings.dart';
import '../glass/glass_widgets.dart';
import '../glass/motion_spec.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import '../push/one_signal_service.dart';
import '../network/relay_repository.dart';
import '../../features/chats/conversation_sync.dart' show conversationSyncProvider;
import '../network/webrtc_p2p_service.dart';
import '../security/security_service.dart';
import '../supabase/supabase_service.dart';
import '../theme/app_theme.dart';
import '../widgets/startup_screen.dart';

final themeModeProvider = StateProvider<ThemeMode>((_) => ThemeMode.system);

/// Vertical footprint of the bottom dock above the safe area: the nav pill, the
/// 14pt gap this shell leaves under it, and the 8pt slot the fallback chip
/// keeps when real glass is on. A screen that floats a control near the bottom
/// insets by this much so the dock never paints over it.
const double kGlassDockClearance = kGlassNavPillHeight + 14 + 8;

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
  Future<void>? _supabaseReady;
  bool _supabaseInitDone = false;

  /// Accounts whose saved session is being restored, so a rebuild does not
  /// start the restore twice.
  final Set<String> _restoringUids = {};
  bool _onboardingPending = false;
  StreamSubscription<P2pEvent>? _callEventSub;
  bool _callScreenOpen = false;

  /// The emailed reset link comes back into the app as a session. This gate is
  /// the one widget that is always mounted, so it opens the new-password step
  /// whether the person was signed out on the sign-in screen or already inside
  /// the app.
  StreamSubscription<void>? _recoverySub;
  bool _resetScreenOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    OnboardingScreen.hasSeen().then((seen) {
      if (!seen && mounted) setState(() => _onboardingPending = true);
    });
    final auth = ref.read(authServiceProvider);
    _recoverySub = auth.recoverySessions.listen((_) => _openNewPassword());
    // A link that landed before this gate existed still has to open its step.
    if (auth.recoveryPending) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(authServiceProvider).discardRecovery();
        _openNewPassword();
      });
    }
  }

  void _openNewPassword() {
    if (!mounted || _resetScreenOpen) return;
    _resetScreenOpen = true;
    unawaited(
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const SetNewPasswordScreen(),
            ),
          )
          .whenComplete(() => _resetScreenOpen = false),
    );
  }

  @override
  void dispose() {
    unawaited(_recoverySub?.cancel() ?? Future.value());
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

        // The local account row is only a UI cache. It is valid only while
        // the Supabase session is for the same user: a build upgraded from
        // the Clerk era, or a revoked session, lands on sign-in instead.
        final supabase = ref.read(supabaseServiceProvider);
        if (!supabase.isReady && !_supabaseInitDone) {
          _supabaseReady ??= supabase.ensureInitialized().catchError((_) {}).whenComplete(() {
            _supabaseInitDone = true;
            if (mounted) setState(() {});
          });
          return const StartupSplashScreen(message: 'Opening your conversations');
        }
        // If initialization failed (offline / misconfigured) the cached
        // account stays usable, as before; the check runs only when ready.
        //
        // A different uid is not automatically a dead account: this device
        // keeps one refresh token per account, so try that account's session
        // before dropping it.
        final authService = ref.read(authServiceProvider);
        if (supabase.isReady && authService.currentUser?.id != active.uid) {
          if (!_restoringUids.contains(active.uid)) {
            _restoringUids.add(active.uid);
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              final restored = await authService.activateAccount(active.uid);
              _restoringUids.remove(active.uid);
              if (!restored) {
                _listenersStartedUid = null;
                await ref
                    .read(appDatabaseProvider)
                    .accountsDao
                    .removeAccount(active.uid);
              }
              if (mounted) setState(() {});
            });
          }
          return const StartupSplashScreen(message: 'Restoring your session');
        }

        if (_listenersStartedUid != active.uid) {
          _listenersStartedUid = active.uid;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            try {
              ref.read(relayRepositoryProvider).startInboxListener(active.uid);
              ref.read(webRtcP2pServiceProvider).startSignaling(active.uid);
              // One listener for the whole account, not just the open thread:
              // without it a conversation the other person started never
              // reaches this device at all.
              unawaited(
                ref.read(conversationSyncProvider).start(active.uid),
              );
              _listenForIncomingCalls(active);
              // Link this device to the user for OneSignal push,
              // through the single serialized service (never a direct
              // plugin call).
              unawaited(OneSignalService.instance.setIdentity(active.uid));
              unawaited(ref.read(supabaseServiceProvider).touchPresence(active.uid));
              // Keep presence fresh while the app is in the foreground.
              Timer.periodic(const Duration(seconds: 60), (_) async {
                await ref.read(supabaseServiceProvider).touchPresence(active.uid);
              });
            } catch (error, stackTrace) {
              debugPrint('Realtime startup skipped (will retry): $error\n$stackTrace');
            }
          });
        }

        return const RestoreOfferGate(child: MainNavigationShell());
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

/// One shell page that survives being swiped away from.
///
/// Without this the [PageView] disposes a page once it is more than one screen
/// away, and coming back to Chats would rebuild the list, re-run its streams
/// and lose the scroll position.
class _TabPage extends StatefulWidget {
  const _TabPage({required this.child});

  final Widget child;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Floating-capsule navigation shell (Telegram-style pill bar), five pages:
///  0: Chats
///  1: Groups (with the 24h statuses merged in at the top)
///  2: Calls
///  3: Search (find friends by username, phone or contact)
///  4: Profile (avatar destination)
///
/// The pages live in a [PageView], so a horizontal swipe moves between them
/// the way a page moves, and tapping the pill animates to the same place. Each
/// page is kept alive, so a swipe back to Chats finds the list where it was.
///
/// Instants is not a page any more: it is a popup over the Chats screen.
/// Communities live on inside Groups. The single assistant lives pinned
/// inside the Chats tab.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _tabIndex = 0;
  final PageController _pages = PageController();

  /// The five pages, in the order the bar shows them.
  static const List<({IconData icon, String label})> _destinations = [
    (icon: Icons.chat_bubble_outline_rounded, label: 'Chats'),
    (icon: Icons.group_outlined, label: 'Groups'),
    (icon: Icons.call_outlined, label: 'Calls'),
    (icon: Icons.search_rounded, label: 'Search'),
    (icon: Icons.person_outline_rounded, label: 'Profile'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Tapping the bar moves the page, not just the highlight: the same motion
  /// a swipe produces, so the two ways of changing page feel like one thing.
  void _select(int index) {
    if (index == _tabIndex) return;
    setState(() => _tabIndex = index);
    if (!_pages.hasClients) return;
    _pages.animateToPage(
      index,
      duration: MotionSpec.select,
      curve: MotionSpec.selectCurve,
    );
  }

  void _onSwipe(int index) {
    if (index == _tabIndex) return;
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final glass = ref.watch(glassSettingsProvider);

    return StreamBuilder<List<LocalAccount>>(
      stream: db.accountsDao.watchAllAccounts(),
      builder: (context, accSnap) {

        // The whole shell sits inside one glass host: the scaffold (app bar +
        // tab content) paints first and the dock paints above it in the same
        // Stack, so `liquid_glass_renderer` samples exactly what is behind it.
        // One LiquidGlassLayer wraps the bottom chrome, so the whole dock costs
        // a single backdrop sample.
        return GlassScaffoldHost(
          controller: glass,
          content: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: Scaffold(
              extendBody: true,
              body: PageView(
                controller: _pages,
                onPageChanged: _onSwipe,
                // The pages are whole screens with their own horizontal
                // gestures only where they want them; the page itself snaps.
                physics: const PageScrollPhysics(),
                children: const [
                  _TabPage(child: ChatListScreen()),
                  _TabPage(
                    child: GroupsScreen(
                      statusStrip: StatusStrip(),
                      showDiscover: false,
                    ),
                  ),
                  _TabPage(child: CallsScreen()),
                  _TabPage(child: FindFriendsScreen()),
                  _TabPage(child: ProfileScreen()),
                ],
              ),
            ),
          ),
          overlay: Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // A downgraded device says so instead of quietly painting
                    // FakeGlass. The chip is flat, so it sits above the layer.
                    GlassFallbackChip(controller: glass),
                    GlassDockLayer(
                      brightness: Theme.of(context).brightness,
                      child: LiquidGlassBlendGroup(
                        blend: 8,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          // The drop shadow lives under the glass, not inside
                          // it, so the refraction stays clean.
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.18),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: GlassNavPill(
                              grouped: glass.glassActive,
                              items: _destinations,
                              selectedIndex: _tabIndex,
                              onSelected: _select,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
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
            GroupsScreen(embedded: true),
            StoriesScreen(),
          ],
        ),
      ),
    );
  }
}
