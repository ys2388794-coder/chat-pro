import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

/// Which coordinate space the engine's `FlutterFragCoord()` reports.
enum GlassCoordSpace {
  /// Logical pixels — Skia and the Flutter test VM. The shader's default.
  logical,

  /// Raster (physical) pixels — reported by some Impeller versions, where the
  /// shader must divide by the device pixel ratio to stay in logical space.
  raster,

  /// Unknown; the reference behaviour (logical pixels) is used.
  unknown,
}

/// Measures the coordinate convention of `FlutterFragCoord()` and caches the
/// scale factor the liquid-glass shader needs.
///
/// The glass shader was validated against Skia's convention (logical pixels).
/// Impeller is not guaranteed to agree, so instead of guessing we measure it:
/// [glass_probe.frag] encodes `FlutterFragCoord()` into colour, we paint it
/// across `probeWidth` logical pixels at the current device pixel ratio, read
/// the pixels back and derive
///
///     ratio = logicalWidth / maxFlutterFragCoordX
///
///   * ratio ≈ 1          -> logical pixels (scale 1)
///   * ratio ≈ 1 / dpr    -> raster pixels (scale dpr ... i.e. multiply by 1)
///
/// The measurement only runs where it can differ (Impeller on a real device):
/// it is skipped on the web, in widget tests (`flutter test` paints in logical
/// coordinates) and whenever the platform cannot report its renderer. Anything
/// inconclusive falls back to logical pixels, which is the shape the reference
/// implementation shipped and therefore safe.
class GlassCoordinateProbe {
  GlassCoordinateProbe._();

  static const String probeAsset = 'shaders/glass_probe.frag';

  /// Width in logical pixels of the probe surface. Wide enough that logical and
  /// raster coordinates (differing by the device pixel ratio, >= 2x on every
  /// supported phone) are clearly distinguishable, small enough to be an
  /// invisible one-off.
  static const double probeWidth = 24;
  static const double probeHeight = 3;

  /// Encoded magnitude of `FlutterFragCoord()` in the probe shader.
  static const double encodedMax = 4095;

  /// Relative tolerance for both classifications (GPU 8-bit rounding).
  static const double tolerance = 0.08;

  static double? _cached;

  /// The cached scale, or null when it has not been measured yet.
  @visibleForTesting
  static double? get debugCachedScale => _cached;

  @visibleForTesting
  static void debugReset() => _cached = null;

  /// Scale factor to apply to `FlutterFragCoord()` to obtain logical pixels.
  static double get scale => _cached ?? 1.0;

  /// Pure classifier: turns the largest encoded `FlutterFragCoord().x` seen on
  /// the probe surface into the scale the shader needs. No engine access, so it
  /// is fully unit-testable with injected values.
  static GlassCoordSpace classifySpace(double measuredFragCoordX, double dpr) {
    if (measuredFragCoordX <= 0 || dpr <= 0) return GlassCoordSpace.unknown;
    final ratio = probeWidth / measuredFragCoordX;
    if ((ratio - 1.0).abs() < tolerance) return GlassCoordSpace.logical;
    final rasterRatio = 1.0 / dpr;
    if ((ratio - rasterRatio).abs() < tolerance * rasterRatio) {
      return GlassCoordSpace.raster;
    }
    return GlassCoordSpace.unknown;
  }

  /// Logical-pixel scale for a measured probe value.
  static double scaleFor(GlassCoordSpace space, double dpr) => switch (space) {
        GlassCoordSpace.logical => 1.0,
        // Raster coordinates are logical * dpr, so scale them back down.
        GlassCoordSpace.raster => dpr > 0 ? 1.0 / dpr : 1.0,
        GlassCoordSpace.unknown => 1.0,
      };

  /// Convenience: classify and convert in one step.
  static double classify(double measuredFragCoordX, double dpr) =>
      scaleFor(classifySpace(measuredFragCoordX, dpr), dpr);

  /// True when the probe is worth running on this platform.
  ///
  /// `flutter test` reports logical coordinates, and Skia (desktop/web) is the
  /// convention the shader was validated against, so only Android/iOS — where
  /// Impeller is the default renderer — can actually differ.
  static bool get isProbeRelevant {
    if (kIsWeb) return false;
    if (Platform.isAndroid || Platform.isIOS) {
      // Automated widget tests paint through the test binding, not the device
      // renderer, so the answer there is always "logical".
      return WidgetsBinding.instance is! TestWidgetsFlutterBinding;
    }
    return false;
  }

  /// Runs the probe once where it is relevant.
  ///
  /// On mobile the fragment program is always loaded by the backdrop scope, so a
  /// failure here is rare; it still cannot normally throw, and any inconclusive
  /// answer resolves to logical pixels via [scaleFor].
  static Future<double> measureOnce() async {
    if (_cached != null) return _cached!;
    if (!isProbeRelevant) return _cached = 1.0;
    try {
      final program = await ui.FragmentProgram.fromAsset(probeAsset);
      final measured = await measureWith(program);
      _cached = measured ?? 1.0;
      return _cached!;
    } catch (error) {
      debugPrint('Liquid glass coordinate probe unavailable, using logical '
          'coordinates: $error');
      return _cached = 1.0;
    }
  }

  /// Renders the probe program once and derives the scale. Separated from
  /// [measureOnce] so the relevant platform policy and the measurement itself
  /// stay independent (and so a host can force a measurement on any device).
  @visibleForTesting
  static Future<double?> measureWith(ui.FragmentProgram program) async {
    final view = PlatformDispatcher.instance.implicitView;
    final dpr = view?.devicePixelRatio ?? 1.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final shader = program.fragmentShader();
    canvas.drawRect(
      Rect.fromLTWH(0, 0, probeWidth, probeHeight),
      Paint()..shader = shader,
    );
    shader.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (probeWidth * dpr).ceil(),
      (probeHeight * dpr).ceil(),
    );
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      final bytes = data.buffer.asUint8List();
      // Scan for the strongest encoded FlutterFragCoord.x on the surface.
      var maxRed = 0;
      for (var i = 0; i + 3 < bytes.length; i += 4) {
        if (bytes[i] > maxRed) maxRed = bytes[i];
      }
      if (maxRed == 0) return null;
      final maxFragX = maxRed / 255.0 * encodedMax;
      return classify(maxFragX, dpr);
    } finally {
      image.dispose();
    }
  }

  /// Kicks the measurement off after the first frame, without awaiting it.
  ///
  /// [onMeasured] is called only when a measurement was actually taken, so hosts
  /// can refresh live surfaces to pick the measured scale up.
  static void warmUpAfterFirstFrame({VoidCallback? onMeasured}) {
    if (_cached != null) return;
    if (!isProbeRelevant) {
      _cached = 1.0;
      debugPrint('Liquid glass: FlutterFragCoord assumed in logical pixels.');
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      measureOnce().then((value) {
        onMeasured?.call();
        debugPrint('Liquid glass coordinate scale: $value '
            '(${describeScale(value)})');
      });
    });
  }

  /// Human readable summary for logs/diagnostics.
  static String describeScale(double scale) {
    if ((scale - 1.0).abs() < 1e-6) return 'logical pixels (FlutterFragCoord)';
    return 'raster pixels corrected by $scale';
  }
}
