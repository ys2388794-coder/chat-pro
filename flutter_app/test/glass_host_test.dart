import 'dart:async';

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_host.dart';
import 'package:chat_pro/core/glass/glass_settings.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/glass_test_theme.dart';

/// The app host is the difference between glass and flat paint: a surface only
/// becomes glass when it can find the shared controller above it.
void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  testWidgets('a surface under the host is glass, and goes flat with the switch',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [glassSettingsProvider.overrideWith((ref) => controller)],
        child: MaterialApp(
          theme: glassTestTheme(),
          builder: (context, child) =>
              GlassHost(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 60,
                child: LiquidGlassSurface(child: SizedBox.expand()),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LiquidGlassLayer), findsWidgets);

    // The accessibility switch must reach the surface through the host.
    controller.reduceEffects = true;
    await tester.pump();
    expect(find.byType(LiquidGlassLayer), findsNothing);
    expect(find.byType(Material), findsWidgets);
  });

  testWidgets('a pushed route is inside the host, so its surfaces are glass',
      (tester) async {
    final controller = GlassSettingsController(db: db);
    addTearDown(controller.dispose);
    final navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [glassSettingsProvider.overrideWith((ref) => controller)],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: glassTestTheme(),
          builder: (context, child) =>
              GlassHost(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );

    // The chat screen is a pushed route: it sits outside the shell's own host,
    // which is exactly where the composer used to paint flat.
    unawaited(navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 60,
              child: LiquidGlassSurface(child: SizedBox.expand()),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(LiquidGlassLayer), findsWidgets);
  });
}
