import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_settings.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The tier and the reduce-effects flag are the app's own decision now: no
/// Settings row sets either. The storage contract still has to hold, because
/// the controller that decides for the device writes these same keys, and a
/// value that only lives in memory would look right until the next launch.
void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  testWidgets('the tier is stored and restored across a restart',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    addTearDown(controller.dispose);
    controller.setTier(GlassTier.reduced);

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

  testWidgets('the reduce-effects flag is stored and restored across a restart',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    addTearDown(controller.dispose);
    controller.reduceEffects = true;

    await tester.runAsync(() async {
      expect(await db.settingsDao.getString(reduceVisualEffectsKey), 'true');
    });

    final restarted = GlassSettingsController(db: db);
    addTearDown(restarted.dispose);
    await tester.runAsync(restarted.restore);
    expect(restarted.reduceEffects, isTrue);
  });
}
