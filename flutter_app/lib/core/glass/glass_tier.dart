import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Quality tier for the liquid-glass renderer.
///
/// Every tier is *real glass*: the edge lenses (bends) the captured backdrop,
/// the interior is magnified and specular highlights follow the shape. None of
/// the tiers is a blur or a flat tint — that is the explicit design
/// requirement. The tiers only trade capture resolution/rate and dispersion.
enum GlassTier {
  /// Full shader: backdrop captured every frame at 0.6x, chromatic dispersion on.
  full(captureEveryNFrames: 1, capturePixelRatio: 0.6, shaderDispersion: true),

  /// Reduced shader: captured every 3rd frame at 0.35x, no dispersion.
  reduced(captureEveryNFrames: 3, capturePixelRatio: 0.35, shaderDispersion: false),

  /// Pre-rendered static glass texture (baked once); no live capture at all.
  staticTexture(captureEveryNFrames: 0, capturePixelRatio: 0, shaderDispersion: false);

  const GlassTier({
    required this.captureEveryNFrames,
    required this.capturePixelRatio,
    required this.shaderDispersion,
  });

  final int captureEveryNFrames;
  final double capturePixelRatio;
  final bool shaderDispersion;

  /// One step down; [staticTexture] is the floor.
  GlassTier get lower => switch (this) {
        GlassTier.full => GlassTier.reduced,
        GlassTier.reduced => GlassTier.staticTexture,
        GlassTier.staticTexture => GlassTier.staticTexture,
      };

  /// Human readable label used by the settings diagnostics row.
  String get label => switch (this) {
        GlassTier.full => 'Full shader',
        GlassTier.reduced => 'Reduced shader',
        GlassTier.staticTexture => 'Static glass texture',
      };
}

/// Shared controller: current tier plus the "Reduce visual effects" switch.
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

  /// Manual tier override (used by the settings diagnostics row and by tests).
  /// Choosing [GlassTier.full] is also how a user re-enables the expensive tier
  /// after the monitor dropped it.
  void setTier(GlassTier t) {
    if (t == _tier) return;
    _tier = t;
    notifyListeners();
  }

  void dropTier() => setTier(_tier.lower);

  /// Announces that environment data the shader depends on changed (e.g. the
  /// measured `FlutterFragCoord` convention). No state is modified.
  void refreshEnvironment() => notifyListeners();

  /// Restores the highest-quality tier, e.g. after the user opens settings.
  void resetTier() => setTier(GlassTier.full);

  /// Restores persisted state during app bootstrap: sets the fields without
  /// notifying listeners or firing the persistence hook.
  void restoreState({bool? reduceEffects, GlassTier? tier}) {
    if (reduceEffects != null) _reduce = reduceEffects;
    if (tier != null) _tier = tier;
  }
}

/// Watches frame timings and the backdrop-capture budget and drops tiers
/// automatically when the 60 fps budget is missed.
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

  /// Average per-frame time the backdrop capture may cost.
  final double captureBudgetMs;
  final int warmupFrames;
  final int cooldownFrames;

  final Queue<double> _frames = Queue<double>();
  final Queue<double> _captures = Queue<double>();
  int _seen = 0;
  int _cooldown = 0;
  bool _started = false;

  double get averageFrameMs =>
      _frames.isEmpty ? 0 : _frames.reduce((a, b) => a + b) / _frames.length;

  double get averageCaptureMs =>
      _captures.isEmpty ? 0 : _captures.reduce((a, b) => a + b) / _captures.length;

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

  /// Called by the backdrop scope with how long a capture took.
  void reportCapture(Duration d) {
    _captures.add(d.inMicroseconds / 1000.0);
    while (_captures.length > windowFrames) {
      _captures.removeFirst();
    }
  }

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
    final overCapture = averageCaptureMs > captureBudgetMs;
    if ((overFrames || overCapture) && controller.tier != GlassTier.staticTexture) {
      controller.dropTier();
      _frames.clear();
      _captures.clear();
      _cooldown = cooldownFrames;
    }
  }
}
