import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

/// Measures the coordinate convention of `FlutterFragCoord()` on the current
/// engine and caches the scale factor the liquid-glass shader needs.
///
/// The glass shader was validated against Skia's convention (logical pixels).
/// Impeller is not guaranteed to agree, so instead of guessing we measure it:
/// [glass_probe.frag] encodes `FlutterFragCoord()` into colour, we paint it
/// across `probeWidth` logical pixels at some device pixel ratio, read the
/// pixels back and derive
///
///     scale = logicalWidth / maxFlutterFragCoordX
///
/// so `surfacePixel = FlutterFragCoord * scale` is always logical pixels.
/// Results:
///  * scale ≈ 1.0            -> Skia-style logical coordinates
///  * scale ≈ devicePixelRatio -> Impeller reporting raster pixels
///  * anything inconclusive (no shader runtime, readback failure, 1% mismatch
///    is tolerated for GPU rounding) -> [fallback] (1.0), which is the shape
///    the reference implementation shipped and therefore safe.
///
/// The measurement is a single 24 x 3 px render behind the startup screen, so
/// the cost is negligible; it is also skipped entirely in widget tests.
class GlassCoordinateProbe {
  GlassCoordinateProbe._();

  static const String probeAsset = 'shaders/glass_probe.frag';

  /// Width in logical pixels of the probe surface. Wide enough that logical
  /// and raster coordinates (differing by the device pixel ratio, >= 2x on
  /// every supported phone) are clearly distinguishable, small enough to be
  /// an invisible one-off.
  static const double probeWidth = 24;
  static const double probeHeight = 3;

  static const double _encodedMax = 4095;

  static double? _cached;

  /// The cached scale, or null when it has not been measured yet.
  @visibleForTesting
  static double? get debugCachedScale => _cached;

  @visibleForTesting
  static void debugReset() => _cached = null;

  /// Scale factor to apply to `FlutterFragCoord()` to obtain logical pixels.
  static double get scale => _cached ?? 1.0;

  /// Runs the probe once. Safe to call multiple times; never throws.
  static Future<double> measureOnce() async {
    if (_cached != null) return _cached!;
    if (kIsWeb) return _cached = 1.0;
    try {
      final program = await ui.FragmentProgram.fromAsset(probeAsset);
      final measured = await _measure(program);
      _cached = measured ?? 1.0;
      return _cached!;
    } catch (error) {
      debugPrint('Liquid glass coordinate probe unavailable, using logical '
          'coordinates: $error');
      return _cached = 1.0;
    }
  }

  /// Resolves the coordinate scale for a known device pixel ratio. Pure
  /// function so the classification can be unit tested without a GPU.
  ///
  /// The probe surface is [probeWidth] logical pixels wide. If the engine
  /// reports logical pixels (Skia) the largest encoded x is ~[probeWidth] and
  /// the scale stays 1. If it reports raster pixels (some Impeller versions)
  /// the largest x is ~[probeWidth] * dpr, so the scale that turns raster
  /// coordinates back into logical pixels is `1 / dpr`.
  static double classify(double measuredFragCoordX, double dpr) {
    if (measuredFragCoordX <= 0 || dpr <= 0) return 1.0;
    final scale = probeWidth / measuredFragCoordX;
    if ((scale - 1.0).abs() < 0.08) return 1.0;
    final rasterScale = 1.0 / dpr;
    if ((scale - rasterScale).abs() < 0.08 * rasterScale) return rasterScale;
    // Unknown convention: fall back to the reference behaviour (logical px)
    // rather than mis-scaling the shape and clipping the glass.
    return 1.0;
  }

  static Future<double?> _measure(ui.FragmentProgram program) async {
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
      final maxFragX = maxRed / 255.0 * _encodedMax;
      return classify(maxFragX, dpr);
    } finally {
      image.dispose();
    }
  }

  /// Kicks the measurement off after the first frame, without awaiting it.
  /// Called from the app shell; the controller raises `notifyListeners` on the
  /// glass controller when the value becomes available so live surfaces pick
  /// the measured scale up instead of the fallback.
  static void warmUpAfterFirstFrame({VoidCallback? onMeasured}) {
    if (_cached != null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      measureOnce().then((_) {
        if (_cached != null) onMeasured?.call();
      });
    });
  }
}
