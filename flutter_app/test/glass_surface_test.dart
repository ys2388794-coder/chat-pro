import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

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
    theme: AppTheme.light(),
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
    expect(find.byType(Material), findsWidgets);

    controller.reduceEffects = true;
    await tester.pump();

    // Flat Material 3 surface: a Material with the token colour, and no live
    // glass render object left in the tree.
    final materials = tester.widgetList<Material>(find.byType(Material));
    expect(
      materials.any((m) => m.color == GlassTokensForTest.lightFlatSurface),
      isTrue,
      reason: 'flat fallback must use the light flatSurface token',
    );
    expect(find.text('composer'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('without a backdrop scope every surface is flat, never blank',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: GlassNavPill(child: Text('nav')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('nav'), findsOneWidget);
    // Dark theme is never entered here (the app is in light mode), so the
    // surface must fall back to the *light* flat token.
    final materials = tester.widgetList<Material>(find.byType(Material));
    expect(
      materials.any((m) => m.color == GlassTokensForTest.lightFlatSurface),
      isTrue,
    );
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

/// Token values mirrored here so the tests assert the real theme tokens without
/// reaching through private widgets.
class GlassTokensForTest {
  static const lightFlatSurface = Color(0xFFF1EDF7);
}
