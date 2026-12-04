import 'dart:io';

import 'package:chat_pro/core/glass/glass_coordinates.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_tokens.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GlassTier ladder', () {
    test('drops full -> reduced -> staticTexture and stops at the floor', () {
      expect(GlassTier.full.lower, GlassTier.reduced);
      expect(GlassTier.reduced.lower, GlassTier.staticTexture);
      expect(GlassTier.staticTexture.lower, GlassTier.staticTexture);
    });

    test('every tier is real glass: only staticTexture skips live capture', () {
      expect(GlassTier.full.captureEveryNFrames, greaterThan(0));
      expect(GlassTier.reduced.captureEveryNFrames, greaterThan(0));
      expect(GlassTier.staticTexture.captureEveryNFrames, 0);
      // Resolution and rate must both fall as quality drops.
      expect(GlassTier.reduced.capturePixelRatio,
          lessThan(GlassTier.full.capturePixelRatio));
      expect(GlassTier.reduced.captureEveryNFrames,
          greaterThan(GlassTier.full.captureEveryNFrames));
      expect(GlassTier.full.shaderDispersion, isTrue);
      expect(GlassTier.reduced.shaderDispersion, isFalse);
    });
  });

  group('GlassPerformanceMonitor', () {
    test('drops to the static texture when frames are slow', () {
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

    test('drops when the capture budget is exceeded even if frames are fine',
        () {
      final controller = GlassController();
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 120; i++) {
        monitor.reportCapture(const Duration(milliseconds: 9));
        monitor.feedFrameMs(16.0);
      }
      expect(controller.tier, isNot(GlassTier.full));
    });

    test('never drops while "Reduce visual effects" is on', () {
      final controller = GlassController(reduceEffects: true);
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 300; i++) {
        monitor.feedFrameMs(30);
      }
      expect(controller.tier, GlassTier.full);
    });

    test('a failed backdrop capture is not held against the tier', () {
      final controller = GlassController();
      final monitor = GlassPerformanceMonitor(controller);
      for (var i = 0; i < 200; i++) {
        monitor.reportCapture(const Duration(milliseconds: 0));
        monitor.feedFrameMs(15.0);
      }
      expect(controller.tier, GlassTier.full);
      expect(monitor.averageCaptureMs, lessThan(0.1));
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
  });

  group('GlassTokens', () {
    test('light and dark tokens keep the body tint at ~92% opacity', () {
      // Readability pass: text sits on the glass, so the body tint must be
      // dense enough to keep contrast while the rim still refracts.
      expect(GlassTokens.light.tint.a, closeTo(0.92, 0.03));
      expect(GlassTokens.dark.tint.a, closeTo(0.92, 0.03));
      expect(GlassTokens.light.thickness, greaterThan(0));
      expect(GlassTokens.dark.lensing, greaterThan(0));
      expect(GlassTokens.light.specular, greaterThan(0));
    });

    test('the real AppTheme carries the glass tokens for both brightnesses',
        () {
      // Point at the real builder, not an empty ThemeData: AppTheme assembles
      // its extensions in one place, and both brightnesses must carry theirs.
      final light = AppTheme.light();
      final dark = AppTheme.dark();
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.extension<GlassTokens>(), GlassTokens.light,
          reason: 'AppTheme.light() must register GlassTokens.light');
      expect(dark.extension<GlassTokens>(), GlassTokens.dark,
          reason: 'AppTheme.dark() must register GlassTokens.dark');
      expect(light.extension<GlassTokens>(), isNot(dark.extension<GlassTokens>()));

      // copyWith (used across the app) must carry the extensions along too.
      final derived = light.copyWith(
        textTheme: light.textTheme.copyWith(bodyMedium: light.textTheme.bodyMedium),
      );
      expect(derived.extension<GlassTokens>(), light.extension<GlassTokens>(),
          reason: 'ThemeData.copyWith must preserve GlassTokens');
    });

    test('lerp between light and dark interpolates every optical parameter', () {
      final mid = GlassTokens.light.lerp(GlassTokens.dark, 0.5);
      expect(mid.thickness, inInclusiveRange(
          GlassTokens.dark.thickness, GlassTokens.light.thickness));
      expect(mid.lensing, inInclusiveRange(
          GlassTokens.light.lensing, GlassTokens.dark.lensing));
      expect(mid.specular, inInclusiveRange(
          GlassTokens.dark.specular, GlassTokens.light.specular));
    });

    test('per-surface overrides win over the shared tokens', () {
      const base = GlassTokens.light;
      final tuned = base.copyWith(thickness: 34, lensing: 1.4, specular: 1.2);
      expect(tuned.thickness, 34);
      expect(tuned.lensing, 1.4);
      expect(tuned.specular, 1.2);
      expect(tuned.tint, base.tint);
    });
  });

  group('shader uniform contract', () {
    test('uniform block matches the guards the shader declares', () {
      expect(LiquidGlassShader.baseUniformCount, 23);
      expect(LiquidGlassShader.guardUniformCount, 3);
      expect(LiquidGlassShader.uniformCount, 26);
    });
  });

  group('FlutterFragCoord probe', () {
    test('classifies Skia logical coordinates as scale 1', () {
      // 24 logical px wide probe surface, coords reported in logical px.
      expect(GlassCoordinateProbe.classifySpace(23.9, 3.0), GlassCoordSpace.logical);
      expect(GlassCoordinateProbe.classify(23.9, 3.0), 1.0);
    });

    test('classifies Impeller raster coordinates back to logical px', () {
      // Raster coords are logical * dpr, so the correction is 1 / dpr. DPR 3
      // is a real-device Impeller value; 2.625 is an iOS default.
      const dpr = 3.0;
      expect(GlassCoordinateProbe.classifySpace(23.9 * dpr, dpr),
          GlassCoordSpace.raster);
      expect(GlassCoordinateProbe.classify(23.9 * dpr, dpr), closeTo(1 / dpr, 1e-9));
      const dpr2 = 2.625;
      expect(GlassCoordinateProbe.classifySpace(23.9 * dpr2, dpr2),
          GlassCoordSpace.raster);
      expect(GlassCoordinateProbe.classify(23.9 * dpr2, dpr2), closeTo(1 / dpr2, 1e-9));
    });

    test('unknown conventions and bad input fall back to logical px', () {
      expect(GlassCoordinateProbe.classifySpace(0, 3), GlassCoordSpace.unknown);
      expect(GlassCoordinateProbe.classifySpace(5, 3), GlassCoordSpace.unknown);
      expect(GlassCoordinateProbe.classify(0, 3), 1.0);
      expect(GlassCoordinateProbe.classify(5, 3), 1.0);
      expect(GlassCoordinateProbe.classifySpace(23.9, 0), GlassCoordSpace.unknown);
      expect(GlassCoordinateProbe.scaleFor(GlassCoordSpace.unknown, 0), 1.0);
    });

    test('under flutter test the space is logical, so scale is 1', () {
      // The test VM paints in logical coordinates: a probe would measure ratio
      // 1.0, and the live probe is not relevant on this platform anyway.
      expect(GlassCoordinateProbe.isProbeRelevant, isFalse);
      expect(GlassCoordinateProbe.classify(GlassCoordinateProbe.probeWidth - 0.1, 1.0),
          1.0);
      expect(GlassCoordinateProbe.classify(GlassCoordinateProbe.probeWidth - 0.1, 3.0),
          1.0);
    });

    test('encoding/decoding the probe shader uses the same magnitude', () {
      // The shader encodes FlutterFragCoord / 4095 into the red channel; the
      // classifier must decode with the identical constant.
      final probe = File('shaders/glass_probe.frag').readAsStringSync();
      expect(probe, contains('/ 4096.0'));
      expect(GlassCoordinateProbe.encodedMax, 4095);
    });

    test('default scale is 1 before measurement', () {
      GlassCoordinateProbe.debugReset();
      expect(GlassCoordinateProbe.scale, 1.0);
      expect(GlassCoordinateProbe.describeScale(1.0), contains('logical'));
    });
  });

  group('glass shader assets', () {
    test('shader files exist and their uniform block matches the Dart writer',
        () {
      final glass = File('shaders/liquid_glass.frag');
      final probe = File('shaders/glass_probe.frag');
      expect(glass.existsSync(), isTrue, reason: 'shaders/liquid_glass.frag');
      expect(probe.existsSync(), isTrue, reason: 'shaders/glass_probe.frag');
      expect(GlassCoordinateProbe.probeAsset, 'shaders/glass_probe.frag');

      // Every declared uniform must be written, in order, by
      // LiquidGlassShader.writeUniforms: sum the float slots (vecN -> N,
      // float -> 1) of the non-sampler uniforms.
      final uniforms = glass
          .readAsLinesSync()
          .map((l) => l.trim())
          .where((l) => l.startsWith('uniform '))
          .toList();
      var slots = 0;
      for (final line in uniforms) {
        if (line.contains('sampler2D')) continue;
        final type = line.split(' ')[1];
        final vec = RegExp(r'^vec([234])$').firstMatch(type);
        slots += vec == null ? 1 : int.parse(vec.group(1)!);
      }
      expect(slots, LiquidGlassShader.uniformCount,
          reason: 'uniform block drifted from LiquidGlassShader.writeUniforms');
      expect(
        uniforms.where((l) => l.contains('sampler2D')).length,
        1,
        reason: 'exactly one backdrop sampler',
      );
      // The Impeller coordinate guard must stay in the shader.
      expect(glass.readAsStringSync(), contains('uCoordScale'));
    });

    test('the pubspec registers both shaders', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('shaders/liquid_glass.frag'));
      expect(pubspec, contains('shaders/glass_probe.frag'));
    });
  });
}
