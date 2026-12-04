import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

/// Quality tier.
///
/// `liquid_glass_renderer` draws the real glass; the tiers decide how much
/// backdrop work the app is willing to pay for. None of them is a plain blur.
enum GlassTier {
  /// Full glass: both surfaces sample the backdrop and the blend group melts
  /// the bar into the pill when they meet.
  full,

  /// Reduced: glass still refracts, but the two shapes stop blending into one
  /// surface and the dock geometry stops animating.
  reduced,

  /// No backdrop sampling at all: an opaque Material surface in the glass
  /// colours. The package's own guidance for low power.
  staticTexture;

  /// One step down; [staticTexture] is the floor.
  GlassTier get lower => switch (this) {
        GlassTier.full => GlassTier.reduced,
        GlassTier.reduced => GlassTier.staticTexture,
        GlassTier.staticTexture => GlassTier.staticTexture,
      };

  /// Human readable label used by the settings diagnostics row.
  String get label => switch (this) {
        GlassTier.full => 'Full glass',
        GlassTier.reduced => 'Reduced glass',
        GlassTier.staticTexture => 'Solid surface (no glass)',
      };
}

/// Shared controller: current tier, the "Reduce visual effects" switch, and
/// whether real glass is actually available on this device.
///
/// Owned by the app (see `glassSettingsProvider` in `glass_settings.dart`) and
/// handed to every surface through [GlassBackdropScope].
class GlassController extends ChangeNotifier {
  GlassController({
    GlassTier initialTier = GlassTier.full,
    bool reduceEffects = false,
    this.onReduceEffectsChanged,
  })  : _tier = initialTier,
        _reduce = reduceEffects;

  /// Hook so the host app persists the setting with its own storage.
  final void Function(bool value)? onReduceEffectsChanged;

  /// True once the package is drawing real glass on Flutter GPU. False means
  /// it fell back to FakeGlass, which has no refraction; null until
  /// [probeRealGlass] has run.
  final ValueNotifier<bool?> realGlass = ValueNotifier<bool?>(null);

  GlassTier _tier;
  bool _reduce;

  GlassTier get tier => _tier;

  /// When true, all surfaces render as flat Material 3.
  bool get reduceEffects => _reduce;

  set reduceEffects(bool v) {
    if (v == _reduce) return;
    _reduce = v;
    onReduceEffectsChanged?.call(v);
    notifyListeners();
  }

  /// True when surfaces should sample the backdrop.
  bool get glassActive => !_reduce && _tier != GlassTier.staticTexture;

  /// Manual tier override (used by the settings diagnostics row and by tests).
  /// Choosing [GlassTier.full] is also how a user re-enables the expensive tier
  /// after the monitor dropped it.
  void setTier(GlassTier t) {
    if (t == _tier) return;
    _tier = t;
    notifyListeners();
  }

  void dropTier() => setTier(_tier.lower);

  /// Announces that environment data the surfaces depend on changed. No state
  /// is modified.
  void refreshEnvironment() => notifyListeners();

  /// Restores the highest-quality tier, e.g. after the user opens settings.
  void resetTier() => setTier(GlassTier.full);

  /// Restores persisted state during app bootstrap: sets the fields without
  /// notifying listeners or firing the persistence hook.
  void restoreState({bool? reduceEffects, GlassTier? tier}) {
    if (reduceEffects != null) _reduce = reduceEffects;
    if (tier != null) _tier = tier;
  }

  @override
  void dispose() {
    realGlass.dispose();
    super.dispose();
  }
}

/// Watches frame timings and drops tiers automatically when the 60 fps budget
/// is missed.
///
/// It only ever drops — the user can raise the quality again from Settings.
/// The 60 fps target on mid-range hardware is *not* a measured guarantee; this
/// monitor plus the tier ladder is the safeguard that keeps the UI smooth.
class GlassPerformanceMonitor {
  GlassPerformanceMonitor(
    this.controller, {
    this.targetFrameMs = 16.6,
    this.windowFrames = 45,
    this.slowFrameRatio = 0.35,
    this.captureBudgetMs = 5.0,
    this.warmupFrames = 30,
    this.cooldownFrames = 90,
  });

  final GlassController controller;
  final double targetFrameMs;
  final int windowFrames;

  /// Fraction of slow frames in a window that triggers a drop.
  final double slowFrameRatio;

  /// Kept for API compatibility: the package has no CPU capture to budget.
  final double captureBudgetMs;
  final int warmupFrames;
  final int cooldownFrames;

  final Queue<double> _frames = Queue<double>();
  int _seen = 0;
  int _cooldown = 0;
  bool _started = false;

  double get averageFrameMs =>
      _frames.isEmpty ? 0 : _frames.reduce((a, b) => a + b) / _frames.length;

  /// Smoothed estimate of the frame rate, for the settings diagnostics row.
  double get estimatedFps {
    final ms = averageFrameMs;
    if (ms <= 0) return 60;
    return (1000 / ms).clamp(0, 120);
  }

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  /// Kept for call sites that used to report capture cost.
  void reportCapture(Duration d) {}

  void _onTimings(List<ui.FrameTiming> timings) {
    for (final t in timings) {
      feedFrameMs(t.totalSpan.inMicroseconds / 1000.0);
    }
  }

  /// Exposed for tests: feed a frame total time in milliseconds.
  void feedFrameMs(double ms) {
    _seen++;
    if (_seen <= warmupFrames || controller.reduceEffects) return;
    _frames.add(ms);
    while (_frames.length > windowFrames) {
      _frames.removeFirst();
    }
    if (_cooldown > 0) {
      _cooldown--;
      return;
    }
    if (_frames.length < windowFrames) return;
    final slow = _frames.where((f) => f > targetFrameMs * 1.1).length;
    final overFrames = slow / _frames.length > slowFrameRatio;
    if (overFrames && controller.tier != GlassTier.staticTexture) {
      controller.dropTier();
      _frames.clear();
      _cooldown = cooldownFrames;
    }
  }
}

/// Probes Flutter GPU once so the UI can say plainly when the package is
/// drawing FakeGlass (no refraction) instead of leaving it to guesswork.
///
/// Touching `gpu.gpuContext` is what initialises the engine's GPU context; the
/// package's geometry pass needs the same context, so a success here means the
/// real path will draw. Everything that can be bounded is bounded:
///
/// * web and any backend without shader filters resolve to `false` without
///   touching the GPU at all (that is the emulator/Skia case as well);
/// * the getter itself is synchronous, so a throw is caught and reported as
///   `false` rather than escaping into the frame that scheduled the probe;
/// * the expensive part — loading the geometry bundle — is bounded by
///   [precacheRealGlass]'s timeout, not here.
Future<void> probeRealGlass(GlassController controller) async {
  if (kIsWeb || !ui.ImageFilter.isShaderFilterSupported) {
    controller.realGlass.value = false;
    return;
  }
  try {
    // ignore: unnecessary_statements
    gpu.gpuContext;
    controller.realGlass.value = true;
  } catch (error) {
    debugPrint('Flutter GPU unavailable, liquid glass falls back to FakeGlass: $error');
    controller.realGlass.value = false;
  }
}

/// Loads the package's shaders and Flutter GPU geometry bundle before the first
/// glass mounts, so the first frame is not painted as FakeGlass.
///
/// Bounded on purpose: a device or emulator without Flutter GPU must not be
/// able to block startup, so the load is raced against [timeout]. On timeout
/// the app still starts and the surfaces fall back to FakeGlass, which the
/// "FakeGlass — no refraction" chip makes visible.
Future<bool> precacheRealGlass({
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    await LiquidGlass.precache().timeout(timeout);
    return true;
  } on TimeoutException catch (error) {
    debugPrint('Liquid glass precache timed out, continuing with the fallback: $error');
    return false;
  } catch (error) {
    // The package reports failures through FlutterError and never throws; this
    // is belt and braces so a broken shader bundle cannot block the app.
    debugPrint('Liquid glass precache failed, continuing with the fallback: $error');
    return false;
  }
}
