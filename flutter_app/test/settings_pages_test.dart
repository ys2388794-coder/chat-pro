import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_settings.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/security/security_service.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/settings/settings_pages.dart';
import 'package:chat_pro/features/settings/settings_screen.dart';
import 'package:chat_pro/features/settings/settings_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSecurity extends SecurityService {
  @override
  Future<bool> hasMasterPin() async => false;
  @override
  Future<bool> isBiometricAvailable() async => false;
  @override
  Future<bool> isBiometricEnabled() async => false;
  @override
  Future<String?> getTotpSecret(String uid) async => null;
}

/// Set RENDER_DIR to also write a PNG of every page. FONT_DIR points at a
/// folder with MaterialIcons-Regular.otf.
final String? _renderDir = Platform.environment['RENDER_DIR'];

Future<void> _loadFonts() async {
  final dir = Platform.environment['FONT_DIR'];
  if (dir == null) return;
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = File(f);
      if (file.existsSync()) loader.addFont(Future.value(ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer)));
    }
    await loader.load();
  }

  // The app's typeface is Inter (app_theme.dart); only Regular and Bold are
  // bundled, so w300 and w500 render at the nearest of those two in renders.
  await load('Inter', ['assets/google_fonts/Inter-Regular.ttf', 'assets/google_fonts/Inter-Bold.ttf']);
  await load('NotoSansArabic', ['/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf']);
  await load('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
}

ThemeData _theme(bool dark) => ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      extensions: [dark ? EditorialTokens.dark : EditorialTokens.light],
    );

void main() {
  late AppDatabase db;

  setUpAll(_loadFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    bool dark = false,
    String lang = 'en',
    String? shot,
  }) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          securityServiceProvider.overrideWithValue(_FakeSecurity()),
          localeProvider.overrideWith((_) => Locale(lang)),
          glassSettingsProvider.overrideWith((ref) => GlassSettingsController(db: db)),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _theme(dark),
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: const [...GlobalMaterialLocalizations.delegates],
            home: page,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    if (shot != null && _renderDir != null) {
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_renderDir/$shot.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  }

  const pages = <String, Widget>{
    'index': SettingsScreen(),
    'account': SettingsAccountPage(),
    'privacy': SettingsPrivacyPage(),
    'security': SettingsSecurityPage(),
    'chats': SettingsChatsPage(),
    'appearance': SettingsAppearancePage(),
    'notifications': SettingsNotificationsPage(),
    'language': SettingsLanguagePage(),
    'help': SettingsHelpPage(),
  };

  for (final entry in pages.entries) {
    for (final dark in [false, true]) {
      for (final lang in ['en', 'ar']) {
        testWidgets('${entry.key} builds (${dark ? 'dark' : 'light'}, $lang)', (tester) async {
          await pump(tester, entry.value, dark: dark, lang: lang, shot: '${entry.key}_${dark ? 'dark' : 'light'}_$lang');
          expect(tester.takeException(), isNull);
          expect(find.byType(SettingsPage), findsOneWidget);
        });
      }
    }
  }

  testWidgets('no text on a settings page is heavier than w500', (tester) async {
    await pump(tester, const SettingsAppearancePage());
    for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
      void check(InlineSpan s) {
        if (s is TextSpan) {
          final weight = s.style?.fontWeight;
          if (weight != null) expect(weight.value, lessThanOrEqualTo(500), reason: 'found $weight');
          s.children?.forEach(check);
        }
      }

      check(w.text);
    }
  });

  testWidgets('every tappable row is at least 48 points tall', (tester) async {
    await pump(tester, const SettingsAppearancePage());
    final rows = find.byType(InkWell);
    expect(rows, findsWidgets);
    for (final e in rows.evaluate()) {
      expect(tester.getSize(find.byWidget(e.widget)).height, greaterThanOrEqualTo(kSettingsMinTarget));
    }
  });

  testWidgets('the theme row writes theme_mode to the settings store', (tester) async {
    await pump(tester, const SettingsAppearancePage());
    await tester.runAsync(() async {
      await tester.tap(find.text('Dark'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await db.settingsDao.getString('theme_mode'), 'dark');
    });
  });

  testWidgets('Appearance offers no Light theme, because Light changes nothing',
      (tester) async {
    await pump(tester, const SettingsAppearancePage());
    // Two rows that do something, and no third that would promise a light look
    // the dark-only identity does not have.
    expect(find.text('Light'), findsNothing);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.byType(SettingsRow), findsWidgets);

    // Nothing on the page can put the app into ThemeMode.light.
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SettingsAppearancePage)));
    for (final text in ['System', 'Dark']) {
      await tester.runAsync(() async {
        await tester.tap(find.text(text));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      expect(container.read(themeModeProvider), isNot(ThemeMode.light));
    }
  });

  testWidgets('the appearance page shows the live frame rate and the tier in force', (tester) async {
    await pump(tester, const SettingsAppearancePage());
    // The page is a ListView, so a row below the fold is not built at all:
    // give the test a viewport tall enough to hold the whole page.
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pump();
    expect(find.text('Live frame rate'), findsOneWidget);
    expect(find.textContaining('fps'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(SettingsAppearancePage)));

    // The row follows the controller, so the tier shown is the tier painting.
    container.read(glassSettingsProvider).setTier(GlassTier.reduced);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Reduced'), findsWidgets);

    // And it says so plainly when the surfaces are flat instead of glassy.
    container.read(glassSettingsProvider).reduceEffects = true;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Flat'), findsWidgets);

    // The monitor only runs while the page is open; dispose must clear it.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the reduce-effects row flips the glass controller', (tester) async {
    await pump(tester, const SettingsAppearancePage());
    final container = ProviderScope.containerOf(tester.element(find.byType(SettingsAppearancePage)));
    final before = container.read(glassSettingsProvider).reduceEffects;
    await tester.tap(find.text('Reduce visual effects'));
    await tester.pump();
    expect(container.read(glassSettingsProvider).reduceEffects, !before);
  });

  testWidgets('notifications page lists only controls that do something', (tester) async {
    await pump(tester, const SettingsNotificationsPage());
    // These rows wrote keys that nothing read, so they were removed.
    expect(find.text('Message alerts'), findsNothing);
    expect(find.text('Friends notes and replies'), findsNothing);
    expect(find.text('Daily streak reminders'), findsNothing);
    expect(find.text('Call ringtone'), findsNothing);
  });

  testWidgets('the mute-calls row writes the key the call router reads', (tester) async {
    await pump(tester, const SettingsNotificationsPage());
    await tester.runAsync(() async {
      await tester.tap(find.text('Mute all incoming calls'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await db.settingsDao.getString('mute_calls'), 'true');
    });
  });
}
