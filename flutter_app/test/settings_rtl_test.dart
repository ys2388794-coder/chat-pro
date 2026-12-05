import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_settings.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/security/security_service.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/core/theme/dark_trust_type.dart';
import 'package:chat_pro/features/security/encryption_settings_page.dart';
import 'package:chat_pro/features/settings/settings_pages.dart';
import 'package:chat_pro/features/settings/settings_screen.dart';
import 'package:chat_pro/features/settings/settings_ui.dart';
import 'package:drift/native.dart';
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

void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget page, String lang) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          securityServiceProvider.overrideWithValue(_FakeSecurity()),
          localeProvider.overrideWith((_) => Locale(lang)),
          glassSettingsProvider.overrideWith(
            (ref) => GlassSettingsController(db: db),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          locale: Locale(lang),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> expectMirrored(
    WidgetTester tester,
    Widget page, {
    required String title,
    required bool hasBack,
  }) async {
    // Same page in both directions; compare where the same widgets land.
    await pump(tester, page, 'en');
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final enTitle = tester.getTopLeft(find.text(title).first);
    final enBack = hasBack
        ? tester.getCenter(find.byIcon(Icons.arrow_back))
        : null;
    final enChevrons = find.byIcon(Icons.chevron_right).evaluate().length;
    expect(
      enTitle.dx,
      lessThan(width / 2),
      reason: 'LTR title starts on the left',
    );
    if (enBack != null) expect(enBack.dx, lessThan(width / 2));

    await pump(tester, page, 'ar');
    expect(
      Directionality.of(tester.element(find.byType(Scaffold).first)),
      TextDirection.rtl,
    );
    // Arabic titles differ, so find by the page's SettingsHeader.
    final arTitle = tester.getTopRight(
      find
          .descendant(
            of: find.byType(SettingsHeader),
            matching: find.byType(Text),
          )
          .first,
    );
    expect(
      arTitle.dx,
      greaterThan(width / 2),
      reason: 'RTL title starts on the right',
    );
    if (hasBack) {
      expect(
        tester.getCenter(find.byIcon(Icons.arrow_back)).dx,
        greaterThan(width / 2),
        reason: 'back button moves to the right',
      );
      final icon = tester.widget<Icon>(find.byIcon(Icons.arrow_back));
      expect(
        icon.icon!.matchTextDirection,
        isTrue,
        reason: 'arrow flips with direction',
      );
    }
    expect(find.byIcon(Icons.chevron_right).evaluate().length, enChevrons);
    for (final e in find.byIcon(Icons.chevron_right).evaluate()) {
      expect((e.widget as Icon).icon!.matchTextDirection, isTrue);
    }
    // Row text hugs the right edge, chevron sits on the left in RTL.
    final rows = find.byType(SettingsRow);
    if (rows.evaluate().isNotEmpty) {
      final r = tester.getRect(rows.first);
      expect(r.right, closeTo(width, 1));
      expect(r.left, closeTo(0, 1));
    }
  }

  testWidgets('settings index mirrors in Arabic', (tester) async {
    await expectMirrored(
      tester,
      const SettingsScreen(),
      title: 'Settings',
      hasBack: false,
    );
    // Icon tile is on the right (start), chevron on the left (end) in RTL.
    final row = find.byType(SettingsRow).first;
    final rect = tester.getRect(row);
    final icon = tester.getCenter(
      find.descendant(of: row, matching: find.byType(Icon)).first,
    );
    final chevron = tester.getCenter(
      find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)),
    );
    expect(icon.dx, greaterThan(rect.center.dx));
    expect(chevron.dx, lessThan(rect.center.dx));
  });

  testWidgets('language page mirrors in Arabic', (tester) async {
    await expectMirrored(
      tester,
      const SettingsLanguagePage(),
      title: 'App language',
      hasBack: true,
    );
    // The check mark sits at the end (left) of the selected row in RTL.
    final selected = find.byType(SettingsCheckMark);
    expect(selected, findsWidgets);
    final row = find.byType(SettingsRow).first;
    expect(
      tester
          .getCenter(
            find.descendant(of: row, matching: find.byType(SettingsCheckMark)),
          )
          .dx,
      lessThan(tester.getRect(row).center.dx),
    );
  });

  testWidgets('notifications page switches mirror in Arabic', (tester) async {
    await pump(tester, const SettingsNotificationsPage(), 'en');
    final enSwitch = tester.getCenter(find.byType(Switch).first);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(
      enSwitch.dx,
      greaterThan(width / 2),
      reason: 'LTR switch is on the right',
    );
    await pump(tester, const SettingsNotificationsPage(), 'ar');
    expect(
      tester.getCenter(find.byType(Switch).first).dx,
      lessThan(width / 2),
      reason: 'RTL switch is on the left',
    );
  });

  testWidgets('encryption page mirrors in Arabic', (tester) async {
    await expectMirrored(
      tester,
      const EncryptionSettingsPage(),
      title: 'Encryption',
      hasBack: true,
    );
  });

  testWidgets(
    'Arabic text carries no letter spacing and no weight above w500',
    (tester) async {
      await pump(tester, const SettingsScreen(), 'ar');
      for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
        final st = w.text.style;
        if (st == null) continue;
        expect(
          st.letterSpacing ?? 0,
          0,
          reason: 'tracking breaks Arabic joins: ${w.text.toPlainText()}',
        );
        expect(
          (st.fontWeight ?? FontWeight.w400).value,
          lessThanOrEqualTo(500),
        );
      }
    },
  );

  test('digits and bidi helpers', () {
    expect(DarkTrust.minTapTarget, 48);
    expect(bidiIsolate('@yousef'), '\u2066@yousef\u2069');
  });

  testWidgets('localizeDigits uses Arabic-Indic digits only in Arabic', (
    tester,
  ) async {
    late String ar;
    late String en;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('ar'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: Builder(
          builder: (c) {
            ar = localizeDigits(c, '12.5 MB @user7');
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('en'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: Builder(
          builder: (c) {
            en = localizeDigits(c, '12.5 MB');
            return const SizedBox();
          },
        ),
      ),
    );
    expect(ar.startsWith('\u0661\u0662\u066B\u0665 MB'), isTrue);
    expect(en, '12.5 MB');
  });

  testWidgets(
    'disabled row ignores taps; pressed row scales',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Column(
              children: [
                SettingsRow(title: 'Off', enabled: false, onTap: () => taps++),
                SettingsRow(title: 'On', onTap: () => taps++),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Off'));
      expect(taps, 0);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('On')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final scale = tester.widget<AnimatedScale>(
        find.byType(AnimatedScale).last,
      );
      expect(scale.scale, lessThan(1));
      await gesture.up();
      await tester.pump();
      expect(taps, 1);
    },
  );
}
