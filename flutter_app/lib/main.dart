import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/db/app_database.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/home_widget_service.dart';
import 'features/chats/chat_service.dart';
import 'firebase_options.dart';
import 'l10n/app_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (DefaultFirebaseOptions.isConfigured) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }

  final container = ProviderContainer();
  final db = container.read(appDatabaseProvider);

  // Restore saved ThemeMode & Locale preferences from local SQLite
  final savedTheme = await db.settingsDao.getString('theme_mode');
  if (savedTheme == 'dark') {
    container.read(themeModeProvider.notifier).state = ThemeMode.dark;
  } else if (savedTheme == 'light') {
    container.read(themeModeProvider.notifier).state = ThemeMode.light;
  }

  final savedLocale = await db.settingsDao.getString('locale_code');
  if (savedLocale != null && savedLocale.isNotEmpty) {
    container.read(localeProvider.notifier).state = Locale(savedLocale);
  }

  // Initialize Home Screen Widgets & start background Scheduled Message processor
  await container.read(homeWidgetServiceProvider).initialize();
  await container.read(homeWidgetServiceProvider).syncAllWidgets();
  container.read(chatServiceProvider);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ChatProApp(),
    ),
  );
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
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AppRootGate(),
    );
  }
}
