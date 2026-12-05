import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_screen.dart';
import '../../features/calls/call_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/calls/calls_screen.dart';
import '../../features/chats/chat_list_screen.dart';
import '../../features/communities/communities_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/social/instants_feed_screen.dart';
import '../../features/social/stories_screen.dart';
import '../db/app_database.dart';
import '../glass/glass_backdrop.dart';
import '../glass/glass_settings.dart';
import '../glass/glass_widgets.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import '../push/one_signal_service.dart';
import '../network/relay_repository.dart';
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
  bool _onboardingPending = false;
  StreamSubscription<P2pEvent>? _callEventSub;
  bool _callScreenOpen = false;

  // Two-step verification gate. The check is per account and re-runs whenever
  // the active account changes, and a lock throws the pass away so the code is
  // asked for again after the app is unlocked.
  String? _totpUid;
  bool _totpCheckDone = false;
  bool _totpRequired = false;
  String? _totpVerifiedUid;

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

  /// Reads whether the active account has an authenticator secret stored.
  /// Claiming the uid first keeps the shell from painting for a frame before
  /// the answer lands; a storage failure fails open (no challenge) because a
  /// broken secure storage already has its own error screen.
  void _ensureTotpChecked(String uid) {
    if (_totpUid == uid) return;
    _totpUid = uid;
    _totpCheckDone = false;
    _totpRequired = false;
    unawaited(() async {
      var required = false;
      try {
        required = await ref.read(securityServiceProvider).hasTotp(uid);
      } catch (_) {
        required = false;
      }
      if (!mounted || _totpUid != uid) return;
      setState(() {
        _totpCheckDone = true;
        _totpRequired = required;
      });
    }());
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

    // A lock invalidates the two-step pass, so unlocking asks for the code
    // again instead of trusting the one entered before the screen locked.
    ref.listen<SessionLockState>(sessionLockProvider, (previous, next) {
      if (next.isAppLocked && previous?.isAppLocked != true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _totpVerifiedUid != null) {
            setState(() => _totpVerifiedUid = null);
          }
        });
      }
    });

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

        // Second gate, after the master PIN and before any listener starts:
        // when this account has two-step verification on, the shell is not
        // built until the authenticator code (or a recovery code) is in.
        _ensureTotpChecked(active.uid);
        if (!_totpCheckDone) {
          return const StartupSplashScreen(message: 'Checking two-step verification');
        }
        if (_totpRequired && _totpVerifiedUid != active.uid) {
          return _TwoStepChallengeScreen(
            uid: active.uid,
            onVerified: () {
              if (mounted) setState(() => _totpVerifiedUid = active.uid);
            },
          );
        }

        if (_listenersStartedUid != active.uid) {
          _listenersStartedUid = active.uid;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            try {
              ref.read(relayRepositoryProvider).startInboxListener(active.uid);
              ref.read(webRtcP2pServiceProvider).startSignaling(active.uid);
              _listenForIncomingCalls(active);
              // Link this device to the Clerk user for OneSignal push,
              // through the single serialized service (never a direct
              // plugin call).
              unawaited(OneSignalService.instance.setIdentity(active.uid));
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
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final glass = ref.watch(glassSettingsProvider);

    return StreamBuilder<List<LocalAccount>>(
      stream: db.accountsDao.watchAllAccounts(),
      builder: (context, accSnap) {
        final accounts = accSnap.data ?? [];
        final me = accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;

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
                              items: const [
                                (icon: Icons.chat_bubble_outlined, label: 'Chats'),
                                (icon: Icons.play_circle_outlined, label: 'Instants'),
                                (icon: Icons.call_outlined, label: 'Calls'),
                                (icon: Icons.person_outlined, label: 'Profile'),
                              ],
                              selectedIndex: _tabIndex,
                              onSelected: (i) => setState(() => _tabIndex = i),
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
/// Communities (each one holding its own groups) and 24h Stories.
class CommunitiesHubScreen extends StatelessWidget {
  const CommunitiesHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Communities & Updates'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Communities'),
              Tab(text: 'Stories'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            CommunitiesScreen(embedded: true),
            StoriesScreen(embedded: true),
          ],
        ),
      ),
    );
  }
}
/// Bottom safe-area inset in logical pixels, read from the view rather than
/// MediaQuery: the shell strips bottom padding from the tab content so the dock
/// can sample the page behind it, and a floating control still has to clear it.
double viewBottomInset(BuildContext context) {
  final view = View.of(context);
  return view.padding.bottom / view.devicePixelRatio;
}

/// Wraps a floating action button so it sits clear of the shell's glass dock.
///
/// The dock is the shell's overlay and paints above the tab content, so a
/// button anchored to the bottom of a tab ends up behind it: invisible and
/// untappable. [kGlassDockClearance] is the dock's own footprint, and the
/// device inset is added on top because the content subtree has its bottom
/// padding removed.
class DockClearFab extends StatelessWidget {
  const DockClearFab({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: kGlassDockClearance + viewBottomInset(context),
      ),
      child: child,
    );
  }
}
/// Second unlock gate for accounts with two-step verification on.
///
/// Three ways through, so the app can never brick its owner:
///   1. the 6-digit code from the authenticator app,
///   2. one of the recovery codes issued when two-step was switched on,
///   3. the app master PIN, which turns two-step off from here. That is the
///      same PIN that unlocks the app, so it is not a weaker credential than
///      the lock it sits behind, and it is the reason setup now refuses to
///      store a secret until a PIN exists.
class _TwoStepChallengeScreen extends ConsumerStatefulWidget {
  const _TwoStepChallengeScreen({required this.uid, required this.onVerified});

  final String uid;
  final VoidCallback onVerified;

  @override
  ConsumerState<_TwoStepChallengeScreen> createState() => _TwoStepChallengeScreenState();
}

class _TwoStepChallengeScreenState extends ConsumerState<_TwoStepChallengeScreen> {
  final _codeCtrl = TextEditingController();
  bool _checking = false;
  bool _recovery = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Enter the code');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await ref.read(securityServiceProvider).verifySecondFactor(widget.uid, code);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      widget.onVerified();
      return;
    }
    setState(() {
      _checking = false;
      _error = _recovery ? 'That recovery code did not match' : 'That code did not match';
      _codeCtrl.clear();
    });
  }

  /// The way back in when the authenticator is gone.
  Future<void> _turnOffWithPin() async {
    final sec = ref.read(securityServiceProvider);
    final hasPin = await sec.hasMasterPin();
    if (!mounted) return;

    if (!hasPin) {
      // Only reachable for a secret stored before setup required a PIN.
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Turn off two-step verification?'),
          content: const Text(
            'No app PIN is set on this device, so there is nothing left to check you with. '
            'Turning two-step off is the only way back into this install. '
            'Set an app PIN in Settings > Security straight after, then switch two-step back on.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Turn off')),
          ],
        ),
      );
      if (confirmed != true) return;
      await sec.disableTotp(widget.uid);
      if (mounted) widget.onVerified();
      return;
    }

    final pinCtrl = TextEditingController();
    String? err;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Turn off two-step verification'),
          content: TextField(
            controller: pinCtrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'App master PIN or password',
              errorText: err,
            ),
            onSubmitted: (_) async {
              if (await sec.verifyMasterPin(pinCtrl.text)) {
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } else {
                setDialogState(() => err = 'Incorrect PIN');
              }
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (await sec.verifyMasterPin(pinCtrl.text)) {
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } else {
                  setDialogState(() => err = 'Incorrect PIN');
                }
              },
              child: const Text('Turn off'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    if (approved != true) return;
    await sec.disableTotp(widget.uid);
    if (mounted) widget.onVerified();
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
                  Icon(Icons.verified_user_outlined, size: 56, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Two-step verification',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _recovery
                        ? 'Enter one of the recovery codes you saved when you turned two-step on.'
                        : 'Enter the 6-digit code from your authenticator app.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _codeCtrl,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    keyboardType: _recovery ? TextInputType.text : TextInputType.number,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: _recovery ? 12 : 6,
                    decoration: InputDecoration(
                      labelText: _recovery ? 'Recovery code' : '6-digit code',
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _checking ? null : _submit,
                      child: Text(_checking ? 'Checking…' : 'Verify'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _checking
                        ? null
                        : () => setState(() {
                              _recovery = !_recovery;
                              _error = null;
                              _codeCtrl.clear();
                            }),
                    child: Text(_recovery ? 'Use the authenticator code' : 'Use a recovery code'),
                  ),
                  TextButton(
                    onPressed: _checking ? null : _turnOffWithPin,
                    child: const Text("Can't use your authenticator?"),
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
