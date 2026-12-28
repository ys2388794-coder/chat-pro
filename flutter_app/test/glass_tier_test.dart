import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_tokens.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';

void main() {
  group('GlassTier ladder', () {
    test('drops full -> reduced -> staticTexture and stops at the floor', () {
      expect(GlassTier.full.lower, GlassTier.reduced);
      expect(GlassTier.reduced.lower, GlassTier.staticTexture);
      expect(GlassTier.staticTexture.lower, GlassTier.staticTexture);
    });

    test('every tier is labelled, and the solid tier says it is not glass', () {
      expect(GlassTier.full.label, contains('glass'));
      expect(GlassTier.reduced.label, contains('glass'));
      expect(GlassTier.staticTexture.label, isNotEmpty);
      expect(GlassTier.staticTexture.label.toLowerCase(), isNot(contains('blur')));
    });
  });

  group('GlassPerformanceMonitor', () {
    test('drops to the solid surface when frames are slow', () {
      final controller = GlassController();
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 300; i++) {
        monitor.feedFrameMs(30);
      }
      expect(controller.tier, GlassTier.staticTexture);
    });

    test('keeps the full tier at 60 fps', () {
      final controller = GlassController();
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 400; i++) {
        monitor.feedFrameMs(16.0);
      }
      expect(controller.tier, GlassTier.full);
      expect(monitor.estimatedFps, closeTo(62.5, 0.1));
    });

    test('never drops while "Reduce visual effects" is on', () {
      final controller = GlassController(reduceEffects: true);
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 300; i++) {
        monitor.feedFrameMs(30);
      }
      expect(controller.tier, GlassTier.full);
    });

    test('the retired capture budget cannot trigger a drop by itself', () {
      // The package samples the backdrop on the GPU, so there is no CPU capture
      // to budget; reporting one must not cost a tier.
      final controller = GlassController();
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 200; i++) {
        monitor.reportCapture(const Duration(milliseconds: 9));
        monitor.feedFrameMs(15.0);
      }
      expect(controller.tier, GlassTier.full);
    });
  });

  group('GlassController', () {
    test('persists the reduce-effects decision through its hook', () {
      final seen = <bool>[];
      final controller = GlassController(onReduceEffectsChanged: seen.add);
      controller.reduceEffects = true;
      controller.reduceEffects = true; // no-op
      controller.reduceEffects = false;
      expect(seen, [true, false]);
    });

    test('restoreState does not fire the persistence hook', () {
      var calls = 0;
      final controller = GlassController(onReduceEffectsChanged: (_) => calls++);
      controller.restoreState(reduceEffects: true, tier: GlassTier.reduced);
      expect(controller.reduceEffects, isTrue);
      expect(controller.tier, GlassTier.reduced);
      expect(calls, 0);
    });

    test('glass is active on full and reduced, off on solid or flat', () {
      expect(GlassController().glassActive, isTrue);
      expect(GlassController(initialTier: GlassTier.reduced).glassActive, isTrue);
      expect(GlassController(initialTier: GlassTier.staticTexture).glassActive, isFalse);
      expect(GlassController(reduceEffects: true).glassActive, isFalse);
    });

    test('the real-glass verdict starts unknown', () {
      // Null means "not probed yet": the UI must not claim either state.
      expect(GlassController().realGlass.value, isNull);
    });
  });

  group('GlassTokens', () {
    test('the body tint is dense enough for text and open enough for the lens',
        () {
      // Two rules pull against each other: text sits on the glass, so the body
      // must be dark enough to keep its contrast, and the glass has to show
      // what is behind it or the refraction is invisible. 0.65 is the floor for
      // white-on-body contrast over a bright backdrop; 0.85 is the ceiling
      // above which the lens stops reading as glass.
      for (final tokens in [GlassTokens.light, GlassTokens.dark]) {
        expect(tokens.tint.a, greaterThanOrEqualTo(0.65));
        expect(tokens.tint.a, lessThanOrEqualTo(0.85));
      }
    });

    test('the theme carries the glass tokens for both brightnesses', () {
      final light = AppTheme.light().extension<GlassTokens>();
      final dark = AppTheme.dark().extension<GlassTokens>();
      expect(light, isNotNull);
      expect(dark, isNotNull);
      // Both brightnesses are built from the Dark Trust tokens; the glass is
      // one material in this app, not two.
      expect(light!.tint.a, closeTo(GlassTokens.dark.tint.a, 1e-9));
      expect(dark!.tint.a, closeTo(GlassTokens.dark.tint.a, 1e-9));
    });

    test('copyWith keeps the other optical values', () {
      final tuned = GlassTokens.light.copyWith(tint: const Color(0x80000000));
      expect(tuned.tint.a, closeTo(0.502, 0.01));
      expect(tuned.lensing, GlassTokens.light.lensing);
      expect(tuned.rim, GlassTokens.light.rim);
    });
  });

  group('concentric corner radius', () {
    test('subtracts the gap from the parent radius', () {
      // 28 - 8 = 20, eased a little toward the parent radius.
      expect(GlassTokens.nestedRadius(28, 8), inInclusiveRange(20.0, 21.0));
    });

    test('counts the border width as part of the gap', () {
      expect(
        GlassTokens.nestedRadius(12, 5),
        closeTo(GlassTokens.nestedRadius(12, 4 + 1), 1e-9),
      );
    });

    test('floors at half the parent radius', () {
      expect(GlassTokens.nestedRadius(12, 11), greaterThanOrEqualTo(6.0));
    });

    test('eases toward the child own radius once the gap is large', () {
      expect(GlassTokens.nestedRadius(10, 20, ownRadius: 4), closeTo(4, 0.001));
    });

    test('a square parent stays square', () {
      expect(GlassTokens.nestedRadius(0, 0), 0);
    });
  });

  group('reel material', () {
    test('uses the package ios27Regular preset', () {
      final light = LiquidGlassSettings.ios27Regular(brightness: Brightness.light);
      expect(light.refractionHeight, 20);
      expect(light.refractionAmount, 60);
      expect(light.refractionFitsShape, isTrue);
    });

    test('the surface defaults to the superellipse radius from the reel', () {
      const surface = LiquidGlassSurface(child: SizedBox.shrink());
      expect(surface.borderRadius, 28);
    });
  });

  group('editorial tokens', () {
    test('AppTheme registers both extensions', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        expect(theme.extension<GlassTokens>(), isNotNull);
        expect(theme.extension<EditorialTokens>(), isNotNull);
      }
    });

    test('the layout numbers are the ones the design specifies', () {
      expect(EditorialTokens.titleSize, 56);
      expect(EditorialTokens.titleTracking, -1.5);
      expect(EditorialTokens.nameSize, 21);
      expect(EditorialTokens.previewSize, 15.5);
      expect(EditorialTokens.rowPaddingH, 28);
      expect(EditorialTokens.rowPaddingV, 18);
      expect(EditorialTokens.listBottomPadding, 200);
    });

    test('both brightnesses carry the Dark Trust paper and ink', () {
      // The identity is dark-only: there is one palette, so a light-mode phone
      // gets the same canvas, ink and accent instead of a second colour scheme.
      expect(EditorialTokens.dark.paper, DarkTrust.canvas);
      expect(EditorialTokens.dark.ink, DarkTrust.text);
      expect(EditorialTokens.dark.accent, DarkTrust.accent);
      expect(EditorialTokens.light.paper, DarkTrust.canvas);
      expect(EditorialTokens.light.ink, DarkTrust.text);
      expect(EditorialTokens.dark.surface, DarkTrust.surface);
    });
  });
}
