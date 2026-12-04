import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'support/glass_test_theme.dart';

/// Behavioural tests for the glass chrome.
///
/// The real refraction needs Impeller and Flutter GPU, which the Flutter test
/// VM does not have: the package paints FakeGlass here. So these tests lock
/// down everything *around* the optics:
///  * glass exists only on the nav pill and the input bar,
///  * the surfaces degrade to flat Material 3 with "Reduce visual effects",
///    with no glass host, and on the solid tier — never to a bare blur,
///  * RTL mirrors the dock without breaking the layout,
///  * the FakeGlass chip is shown only when the probe says refraction is off.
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

const _items = <({IconData icon, String label})>[
  (icon: Icons.chat_bubble_rounded, label: 'Chats'),
  (icon: Icons.call_rounded, label: 'Calls'),
];

void main() {
  testWidgets('nav pill renders as a live glass surface by default',
      (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassNavPill(items: _items, selectedIndex: 0, onSelected: (_) {}),
      ),
    );
    await tester.pump();

    final surfaces = find.byType(LiquidGlassSurface);
    expect(surfaces, findsOneWidget);
    final pill = tester.widget<LiquidGlassSurface>(surfaces);
    // iOS 27 superellipse radius from the reel.
    expect(pill.borderRadius, 28);
    expect(pill.grouped, isFalse);
    expect(find.text('Chats'), findsOneWidget);
    // Real glass is asked for: a LiquidGlass shape and a layer are in the tree.
    expect(find.byType(LiquidGlassLayer), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the dock keeps the bar and the pill in one blend group',
      (tester) async {
    final controller = GlassController();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: GlassDock(
            textController: text,
            hint: 'Message',
            onSend: () {},
            items: _items,
            selectedIndex: 1,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    // One layer for the whole dock: that is one backdrop sample, not two.
    expect(find.byType(LiquidGlassBlendGroup), findsOneWidget);
    expect(find.byType(LiquidGlassLayer), findsOneWidget);
    expect(find.byType(GlassInputBar), findsOneWidget);
    expect(find.byType(GlassNavPill), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('focus closes the gap so the two shapes can merge', (tester) async {
    final controller = GlassController();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: GlassDock(
            textController: text,
            hint: 'Message',
            onSend: () {},
            items: _items,
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    final spacer = find.byWidgetPredicate(
      (w) => w is AnimatedContainer && w.constraints?.maxHeight != null,
    );
    expect(spacer, findsOneWidget);
    expect(tester.widget<AnimatedContainer>(spacer).constraints!.maxHeight, 12);

    // Focusing winds up to 14 px first (anticipation), then settles at 2 px.
    await tester.tap(find.descendant(
      of: find.byType(GlassInputBar),
      matching: find.byType(TextField),
    ));
    await tester.pump();
    expect(tester.widget<AnimatedContainer>(spacer).constraints!.maxHeight, 14);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedContainer>(spacer).constraints!.maxHeight, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('"Reduce visual effects" swaps the glass for flat Material 3',
      (tester) async {
    final controller = GlassController();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassDock(
          textController: text,
          hint: 'Message',
          onSend: () {},
          items: _items,
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LiquidGlassLayer), findsOneWidget);

    controller.reduceEffects = true;
    // The dock subscribes to the host's controller, so a settings change needs
    // a frame to reach the tree. (In the app, glassSettingsProvider rebuilds
    // the shell for the same reason.)
    await tester.pump();
    await tester.pump();

    // No glass at all, and no blur standing in for it.
    expect(find.byType(LiquidGlassLayer), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(Material), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the solid tier is an opaque surface, not a blur', (tester) async {
    final controller = GlassController(initialTier: GlassTier.staticTexture);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: GlassNavPill(items: _items, selectedIndex: 0, onSelected: (_) {}),
      ),
    );
    await tester.pump();
    expect(find.byType(LiquidGlassLayer), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('with no glass host above it a surface stays flat', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTestTheme(),
        home: Scaffold(
          body: GlassNavPill(items: _items, selectedIndex: 0, onSelected: (_) {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LiquidGlassLayer), findsNothing);
    expect(find.text('Chats'), findsOneWidget);
  });

  testWidgets('the pill mirrors in RTL without losing its items', (tester) async {
    final controller = GlassController();
    await tester.pumpWidget(
      _host(
        controller: controller,
        textDirection: TextDirection.rtl,
        child: GlassNavPill(items: _items, selectedIndex: 0, onSelected: (_) {}),
      ),
    );
    await tester.pump();
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Calls'), findsOneWidget);
    final chats = tester.getCenter(find.text('Chats')).dx;
    final calls = tester.getCenter(find.text('Calls')).dx;
    // RTL: the first item sits on the right.
    expect(chats, greaterThan(calls));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the FakeGlass chip appears only when refraction is off',
      (tester) async {
    final controller = GlassController();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: GlassDock(
            textController: text,
            hint: 'Message',
            onSend: () {},
            items: _items,
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    // Unknown: nothing claimed yet.
    expect(find.textContaining('FakeGlass'), findsNothing);

    controller.realGlass.value = false;
    await tester.pump();
    expect(find.textContaining('FakeGlass'), findsOneWidget);

    // Real glass working: the warning must disappear again.
    controller.realGlass.value = true;
    await tester.pump();
    expect(find.textContaining('FakeGlass'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the reduce-effects switch persists through the controller',
      (tester) async {
    final seen = <bool>[];
    final controller = GlassController(onReduceEffectsChanged: seen.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTestTheme(),
        home: Scaffold(body: ReduceEffectsTile(controller: controller)),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(controller.reduceEffects, isTrue);
    expect(seen, [true]);
  });
}
