import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/db/app_database.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/router/app_router.dart';
import 'core/security/security_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/home_widget_service.dart';
import 'core/widgets/startup_screen.dart';
import 'features/chats/chat_service.dart';
import 'l10n/app_localizations.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (details) => const StartupFatalErrorWidget();
  runApp(const ChatProBootstrap());
}

/// Renders Flutter's branded first frame synchronously. Platform services are
/// initialized afterward and are deliberately best-effort so none can hold the
/// native splash screen or prevent the first Flutter frame from appearing.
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
      unawaited(_initializeOptionalServices(container));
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

  Future<void> _initializeOptionalServices(ProviderContainer container) async {
    // Preferences are cosmetic; the app starts with system theme and language if
    // the local database is slow or unavailable. Do not wait for them to render.
    unawaited(_restorePreferences(container));

    // Firebase is needed for relay/auth features but local-first chat and startup
    // should remain available if configuration or the network is missing.
    unawaited(_initializeFirebase());
    unawaited(_initializeNotifications());

    try {
      final widgets = container.read(homeWidgetServiceProvider);
      await widgets.initialize().timeout(const Duration(seconds: 5));
      await widgets.syncAllWidgets().timeout(const Duration(seconds: 6));
    } catch (error, stackTrace) {
      debugPrint('Optional home-widget setup skipped: $error\n$stackTrace');
    }

    try {
      container.read(chatServiceProvider);
    } catch (error, stackTrace) {
      debugPrint('Optional chat-service setup skipped: $error\n$stackTrace');
    }
  }

  Future<void> _restorePreferences(ProviderContainer container) async {
    try {
      final db = container.read(appDatabaseProvider);
      final values = await Future.wait<String?>([
        db.settingsDao.getString('theme_mode'),
        db.settingsDao.getString('locale_code'),
      ]).timeout(const Duration(seconds: 8));

      if (values[0] == 'dark') {
        container.read(themeModeProvider.notifier).state = ThemeMode.dark;
      } else if (values[0] == 'light') {
        container.read(themeModeProvider.notifier).state = ThemeMode.light;
      }
      if (values[1] != null && values[1]!.isNotEmpty) {
        container.read(localeProvider.notifier).state = Locale(values[1]!);
      }
    } catch (error, stackTrace) {
      debugPrint('Local preferences unavailable; using system defaults: $error\n$stackTrace');
    }
  }

  Future<void> _initializeFirebase() async {
    // Fully awaits Firebase.initializeApp() (with one retry) via the shared
    // bootstrap, but off the first-frame path: runApp() has already happened,
    // and sign-in retries initialization on demand if this attempt failed.
    try {
      await ensureFirebaseInitialized();
    } catch (error, stackTrace) {
      debugPrint('Optional Firebase initialization skipped: $error\n$stackTrace');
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
              unawaited(_initializeOptionalServices(retryContainer));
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
    return MaterialApp(
      title: 'Chat Pro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const AppRootGate(),
    );
  }
}
