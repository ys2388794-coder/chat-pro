import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'core/db/app_database.dart';
import 'core/glass/glass_host.dart';
import 'core/glass/glass_settings.dart';
import 'core/glass/glass_tier.dart';
import 'core/push/one_signal_service.dart';
import 'core/router/app_router.dart';
import 'core/supabase/supabase_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/home_widget_service.dart';
import 'core/widgets/startup_screen.dart';
import 'features/appearance/appearance_settings.dart';
import 'features/auth/supabase_auth_service.dart';
import 'features/chats/chat_service.dart';
import 'l10n/app_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (details) => const StartupFatalErrorWidget();
  await precacheRealGlass();

  // Free push via OneSignal. Initialize through the single service
  // (memoized, awaited) BEFORE auth init and before runApp, so the
  // plugin is ready before anything can call into it. Skipped
  // internally when push is not configured.
  await OneSignalService.instance.initialize();

  const app = ChatProBootstrap();
  // Crash/error reporting: only initialized with a real DSN so local
  // runs and tests (placeholder/empty) never touch the network.
  const sentryDsn = String.fromEnvironment(
    'SENTRY_DSN',
    defaultValue: 'YOUR_SENTRY_DSN_HERE',
  );
  if (sentryDsn.isNotEmpty && sentryDsn != 'YOUR_SENTRY_DSN_HERE') {
    await SentryFlutter.init(
      (options) {
        options.dsn = sentryDsn;
        options.tracesSampleRate = 0.2;
        options.attachScreenshot = false;
      },
      appRunner: () => runApp(app),
    );
  } else {
    runApp(app);
  }
}

/// Renders Flutter's branded first frame synchronously. Platform services
/// (Supabase, session restore, notifications) initialize afterward
/// and are deliberately best-effort so none can hold the native splash
/// screen or prevent the first Flutter frame from appearing.
class ChatProBootstrap extends StatefulWidget {
  const ChatProBootstrap({super.key});

  @override
  State<ChatProBootstrap> createState() => _ChatProBootstrapState();
}

class _ChatProBootstrapState extends State<ChatProBootstrap> {
  ProviderContainer? _container;
  Object? _containerError;

  @override
  void initState() {
    super.initState();
    try {
      final container = ProviderContainer();
      _container = container;
      unawaited(_initializeServices(container));
      // Probe Flutter GPU once the first frame is up, so the UI can say plainly
      // when the package fell back to FakeGlass (no refraction) instead of
      // leaving it to guesswork.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(probeRealGlass(container.read(glassSettingsProvider)));
      });
    } catch (error, stackTrace) {
      debugPrint('Chat Pro bootstrap failed: $error\n$stackTrace');
      _containerError = error;
    }
  }

  @override
  void dispose() {
    _container?.dispose();
    super.dispose();
  }

  Future<void> _initializeServices(ProviderContainer container) async {
    // Preferences are cosmetic; the app starts with system theme and language
    // if the local database is slow or unavailable.
    unawaited(_restorePreferences(container));

    // Supabase (PostgreSQL + Realtime) — awaited with a bounded timeout so
    // auth-gated sync can start immediately, without blocking first frame.
    try {
      await container
          .read(supabaseServiceProvider)
          .ensureInitialized()
          .timeout(const Duration(seconds: 12));
    } catch (error, stackTrace) {
      debugPrint('Supabase will initialize on demand: $error\n$stackTrace');
    }

    // Supabase restores its persisted session during initialize(); read it
    // once so the router gate below sees a settled value.
    try {
      await container
          .read(authServiceProvider)
          .restoreSession()
          .timeout(const Duration(seconds: 6));
    } catch (error, stackTrace) {
      debugPrint('Session restore skipped: $error\n$stackTrace');
    }

    unawaited(_initializeNotifications());

    try {
      final widgets = container.read(homeWidgetServiceProvider);
      await widgets.initialize().timeout(const Duration(seconds: 5));
      await widgets.syncAllWidgets().timeout(const Duration(seconds: 6));
    } catch (error, stackTrace) {
      debugPrint('Optional home-widget setup skipped: $error\n$stackTrace');
    }

    try {
      // Starts the scheduled-message processor + P2P event bridge.
      container.read(chatServiceProvider);
    } catch (error, stackTrace) {
      debugPrint('Optional chat-service setup skipped: $error\n$stackTrace');
    }
  }

  Future<void> _restorePreferences(ProviderContainer container) async {
    // The customisation choices (wallpaper, text size, bubble shape, accent)
    // are read before the first frame so the app opens on the user's own look
    // instead of flashing the defaults.
    unawaited(container.read(appearanceProvider).restore());
    try {
      final db = container.read(appDatabaseProvider);
      final values = await Future.wait<String?>([
        db.settingsDao.getString('theme_mode'),
        db.settingsDao.getString('locale_code'),
        db.settingsDao.getString(reduceVisualEffectsKey),
        db.settingsDao.getString(glassTierKey),
      ]).timeout(const Duration(seconds: 8));

      // Restore the liquid-glass preferences before the navigation shell mounts
      // so the first frame already uses the saved tier / flat Material 3 mode.
      container.read(glassSettingsProvider).restoreState(
            reduceEffects: values[2] == 'true',
            tier: GlassTier.values
                .where((t) => t.name == values[3])
                .firstOrNull,
          );

      // Dark Trust is the whole identity: 'light' and 'dark' are the same
      // scheme now, so a value saved by an older build lands on Dark instead of
      // on a mode that changes nothing.
      if (values[0] == 'dark' || values[0] == 'light') {
        container.read(themeModeProvider.notifier).state = ThemeMode.dark;
      }
      if (values[1] != null && values[1]!.isNotEmpty) {
        container.read(localeProvider.notifier).state = Locale(values[1]!);
      }
    } catch (error, stackTrace) {
      debugPrint('Local preferences unavailable; using system defaults: $error\n$stackTrace');
    }
  }

  Future<void> _initializeNotifications() async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin
          .initialize(
            const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
              iOS: DarwinInitializationSettings(),
            ),
          )
          .timeout(const Duration(seconds: 5));
    } catch (error, stackTrace) {
      debugPrint('Optional notifications initialization skipped: $error\n$stackTrace');
    }
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;
    if (container == null) {
      return MaterialApp(
        title: 'Chat Pro',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: StartupErrorScreen(
          error: _containerError ?? StateError('Chat Pro could not initialize.'),
          onRetry: () => setState(() {
            _containerError = null;
            try {
              final retryContainer = ProviderContainer();
              _container = retryContainer;
              unawaited(_initializeServices(retryContainer));
            } catch (error) {
              _containerError = error;
            }
          }),
        ),
      );
    }

    return UncontrolledProviderScope(
      container: container,
      child: const ChatProApp(),
    );
  }
}

class ChatProApp extends ConsumerWidget {
  const ChatProApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider).value;
    final theme = AppTheme.dark(
      accent: appearance.accent.color,
      bubbleRadius: appearance.bubbleShape.radius,
      bubbleTailRadius: appearance.bubbleShape.tailRadius,
    );
    return MaterialApp(
      title: 'Chat Pro',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ref.watch(themeModeProvider),
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const AppRootGate(),
      // One host for the whole app: every LiquidGlassSurface below it reads the
      // shared controller, so the tier and the reduce-effects switch reach the
      // pixels instead of leaving the surfaces flat with no controller.
      //
      // The text scale is set here, once: every screen follows the size the
      // user picked, including the screens that size their own text.
      builder: (context, child) => GlassHost(
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(appearance.fontStep.scale)),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
