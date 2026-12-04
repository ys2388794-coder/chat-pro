import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_settings.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/features/settings/settings_pages.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/glass_test_theme.dart';

/// End to end for the quality tiers: the row the user taps writes the choice
/// to the settings table, and a fresh controller (what a restart does) reads it
/// back. A tier that only lives in memory would look right until the next
/// launch, which is the bug this locks down.
void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  testWidgets('the tier picked in Settings is stored and restored',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    // The appearance page is a ListView: give the test a viewport tall enough
    // to build every row, so the tier rows are really in the tree.
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localeProvider.overrideWith((_) => const Locale('en')),
          glassSettingsProvider.overrideWith((ref) => controller),
        ],
        child: MaterialApp(
          theme: glassTestTheme(),
          home: const SettingsAppearancePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Reduced'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.tier, GlassTier.reduced);

    await tester.runAsync(() async {
      // The choice reached the store, not only the notifier.
      expect(await db.settingsDao.getString(glassTierKey), 'reduced');
    });

    // A fresh controller is what the next launch builds.
    final restarted = GlassSettingsController(db: db);
    addTearDown(restarted.dispose);
    expect(restarted.tier, GlassTier.full);
    await tester.runAsync(restarted.restore);
    expect(restarted.tier, GlassTier.reduced);
  });

  testWidgets('the reduce-effects switch is stored and restored',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    // The appearance page is a ListView: give the test a viewport tall enough
    // to build every row, so the tier rows are really in the tree.
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localeProvider.overrideWith((_) => const Locale('en')),
          glassSettingsProvider.overrideWith((ref) => controller),
        ],
        child: MaterialApp(
          theme: glassTestTheme(),
          home: const SettingsAppearancePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Reduce visual effects'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.reduceEffects, isTrue);

    await tester.runAsync(() async {
      expect(await db.settingsDao.getString(reduceVisualEffectsKey), 'true');
    });

    final restarted = GlassSettingsController(db: db);
    addTearDown(restarted.dispose);
    await tester.runAsync(restarted.restore);
    expect(restarted.reduceEffects, isTrue);
  });
}
