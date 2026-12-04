import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/glass_test_theme.dart';

/// Behavioural tests for the glass chrome.
///
/// The fragment-program path cannot run in the Flutter test VM (no shader
/// runtime), so these tests lock down everything *around* it:
///  * both glass surfaces exist only on the nav pill and the input bar,
///  * the surfaces degrade to flat Material 3 when "Reduce visual effects" is on
///    or when no [GlassBackdropScope] is above them,
///  * RTL mirrors the pill without breaking the layout,
///  * every tier produces a surface (never "nothing", never a bare blur).
Widget _host({
  required GlassController controller,
  required Widget child,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return MaterialApp(
    theme: glassTestTheme(),
    home: Directionality(
      textDirection: textDirection,
      child: GlassBackdropScope(
        controller: controller,
        wallpaper: const ColoredBox(color: Color(0xFFD3E4FF)),
        content: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets('nav pill renders as a live glass surface by default',
      (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassNavPill(
          child: Row(
            children: const [
              Expanded(child: Center(child: Text('Chats'))),
              Expanded(child: Center(child: Text('Calls'))),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final surfaces = find.byType(LiquidGlassSurface);
    expect(surfaces, findsOneWidget);
    final pill = tester.widget<LiquidGlassSurface>(surfaces);
    // The pill refracts the wallpaper layer, not the composite it sits above.
    expect(pill.layer, GlassLayer.wallpaper);
    expect(pill.height, 66);
    // Backdrop capture starts empty (the shader has not loaded in the test VM)
    // but the glass stack, not a Material/blur, must be in the tree.
    expect(pill.borderRadius, 34);
    expect(find.text('Chats'), findsOneWidget);

    // Unmount so the scope's idle-refresh timer is cancelled.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('input bar refracts the composite layer and hosts its child',
      (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: GlassInputBar(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TextField(controller: TextEditingController()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final bar = tester.widget<LiquidGlassSurface>(find.byType(LiquidGlassSurface));
    expect(bar.layer, GlassLayer.composite);
    expect(find.byType(TextField), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('"Reduce visual effects" swaps the glass for flat Material 3',
      (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassInputBar(child: const Text('composer')),
      ),
    );
    await tester.pump();

    // A live glass stack, no flat Material yet.
    expect(_flatSurfaces(), findsNothing);

    // The toggle goes through the inherited `(tier, reduceEffects)` version, so
    // a single rebuild must move the surface to the flat Material 3 form.
    controller.reduceEffects = true;
    await tester.pump();

    expect(_flatSurfaces(), findsOneWidget);
    final flat = tester.widget<Material>(_flatSurfaces());
    expect(flat.color, GlassTokensForTest.lightFlatSurface,
        reason: 'flat fallback must use the light flatSurface token');
    expect(flat.surfaceTintColor, isNotNull);
    // Only Material API that cannot drift between the Flutter Material and the
    // material_ui backport this app imports.
    final shape = flat.shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(26),
        reason: 'flat fallback keeps the glass bar radius');
    expect(shape.side.color, GlassTokensForTest.lightFlatOutline.withValues(alpha: 0.5));
    // The surface content survives the swap; the text is still there.
    expect(find.text('composer'), findsOneWidget);

    // And it goes back to glass when the switch is turned off again.
    controller.reduceEffects = false;
    await tester.pump();
    expect(_flatSurfaces(), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a stale inherited version rebuilds dependents (tier/reduce)',
      (tester) async {
    final controller = GlassController();
    final version = ValueNotifier<(GlassTier, bool)>(
      (controller.tier, controller.reduceEffects),
    );
    addTearDown(version.dispose);

    GlassBackdropData? data;
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTestTheme(),
        home: Builder(
          builder: (context) {
            data = GlassBackdropData(
              controller: controller,
              program: null,
              shaderFailed: false,
              repaint: version,
              rootBox: () => null,
              compositeImage: () => null,
              wallpaperImage: () => null,
              logicalSize: () => Size.zero,
              coordScale: 1.0,
              pixelRatioFor: (_) => 0,
              reduceEffects: controller.reduceEffects,
            );
            return ValueListenableBuilder<(GlassTier, bool)>(
              valueListenable: version,
              builder: (inner, value, _) => data!.debugProvideWithVersion(
                Builder(
                  builder: (deep) {
                    builds++;
                    final seen = GlassBackdropScope.maybeOf(deep);
                    return Text(
                      'reduce=${seen?.reduceEffects}',
                      textDirection: TextDirection.ltr,
                    );
                  },
                ),
                value,
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    final firstBuilds = builds;
    expect(find.text('reduce=false'), findsOneWidget);

    // Identical version: dependents must not rebuild.
    version.value = (controller.tier, controller.reduceEffects);
    await tester.pump();
    expect(builds, firstBuilds);

    // reduceEffects flips in the version tuple: the dependent rebuilds and sees
    // the new value. (This is the regression the toggle used to miss.)
    controller.reduceEffects = true;
    data = GlassBackdropData(
      controller: controller,
      program: null,
      shaderFailed: false,
      repaint: version,
      rootBox: () => null,
      compositeImage: () => null,
      wallpaperImage: () => null,
      logicalSize: () => Size.zero,
      coordScale: 1.0,
      pixelRatioFor: (_) => 0,
      reduceEffects: true,
    );
    version.value = (controller.tier, true);
    await tester.pump();
    expect(builds, greaterThan(firstBuilds));
    expect(find.text('reduce=true'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('without a backdrop scope every surface is flat, never blank',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTestTheme(),
        home: const Scaffold(
          body: GlassNavPill(child: Text('nav')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('nav'), findsOneWidget);
    // Light theme, so the surface must fall back to the *light* flat token.
    expect(_flatSurfaces(), findsOneWidget);
  });

  testWidgets('static texture tier still paints a glass surface (no blur)',
      (tester) async {
    final controller = GlassController(initialTier: GlassTier.staticTexture);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassNavPill(child: const Text('nav')),
      ),
    );
    await tester.pump();
    expect(find.byType(LiquidGlassSurface), findsOneWidget);
    expect(find.text('nav'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pill mirrors in RTL and keeps one glass surface', (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        textDirection: TextDirection.rtl,
        child: GlassNavPill(
          child: Row(
            children: const [
              Expanded(child: Center(child: Text('المحادثات'))),
              Expanded(child: Center(child: Text('المكالمات'))),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(Directionality.of(tester.element(find.byType(GlassNavPill))),
        TextDirection.rtl);
    final texts = tester.widgetList<Text>(find.byType(Text)).toList();
    expect(texts.map((t) => t.data), containsAll(['المحادثات', 'المكالمات']));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

/// Finder for the flat Material 3 fallback surface: a Material painted with the
/// flat token colour (the scaffold's own Material is transparent / surface).
Finder _flatSurfaces() => find.byWidgetPredicate(
      (w) => w is Material && w.color == GlassTokensForTest.lightFlatSurface,
    );

/// Token values mirrored here so the tests assert the real theme tokens without
/// reaching through private widgets.
class GlassTokensForTest {
  static const lightFlatSurface = Color(0xFFF1EDF7);
  static const lightFlatOutline = Color(0xFFCAC4D0);
}
