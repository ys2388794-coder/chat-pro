import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'glass_coordinates.dart';
import 'glass_tier.dart';

/// Which captured layer a surface refracts.
enum GlassLayer {
  /// Everything below the overlay: app bar, scrolling content, wallpaper.
  /// Used by the message input/send bar, which sits above the chat list.
  composite,

  /// The wallpaper/body layer only. Used by the floating bottom-navigation
  /// pill, so it lenses the page background instead of itself.
  wallpaper,
}

/// Immutable view of what surfaces need from the nearest [GlassBackdropScope].
class GlassBackdropData {
  GlassBackdropData({
    required this.controller,
    required this.program,
    required this.repaint,
    required this.rootBox,
    required this.compositeImage,
    required this.wallpaperImage,
    required this.logicalSize,
    required this.shaderFailed,
    required this.coordScale,
    required this.pixelRatioFor,
    required this.reduceEffects,
  });

  /// True when the fragment program could not be loaded on this device.
  final bool shaderFailed;
  final GlassController controller;
  final ui.FragmentProgram? program;
  final Listenable repaint;
  final RenderBox? Function() rootBox;
  final ui.Image? Function() compositeImage;
  final ui.Image? Function() wallpaperImage;
  final Size Function() logicalSize;

  /// Logical-pixel scale for `FlutterFragCoord()` (measured, see
  /// [GlassCoordinateProbe]).
  final double coordScale;

  /// Capture ratio actually used for a layer, so the shader can size its
  /// smoothing kernel to one captured texel.
  final double Function(GlassLayer layer) pixelRatioFor;

  /// "Reduce visual effects". Part of the inherited data (not just read off the
  /// controller) so flipping the switch actually rebuilds every surface into
  /// its flat Material 3 form.
  final bool reduceEffects;

  /// Version stamp that must change whenever dependents have to rebuild.
  /// Both knobs are part of it: the tier switches the render path, and
  /// "Reduce visual effects" switches every surface to flat Material 3.
  Object get version => (controller.tier, reduceEffects);

  /// Re-provides this backdrop below a route that sits outside the scope's
  /// subtree (dialogs, bottom sheets, pushed screens).
  Widget provide(Widget child) =>
      _GlassInherited(data: this, version: version, child: child);

  /// Re-provides this backdrop, but with a different version stamp. Used by
  /// tests to prove the inherited update rule (a stale version must rebuild
  /// dependents); never needed by the app itself.
  @visibleForTesting
  Widget debugProvideWithVersion(Widget child, Object version) =>
      _GlassInherited(data: this, version: version, child: child);

  ui.Image? imageFor(GlassLayer l) =>
      l == GlassLayer.composite ? compositeImage() : wallpaperImage();
}

class _GlassInherited extends InheritedWidget {
  const _GlassInherited({required this.data, required this.version, required super.child});

  final GlassBackdropData data;

  /// `(tier, reduceEffects)`. Nothing that changes the rendered surface may be
  /// left out of this value, or dependents will keep a stale render path.
  final Object version;

  @override
  bool updateShouldNotify(_GlassInherited old) =>
      old.version != version ||
      old.data.program != data.program ||
      old.data.coordScale != data.coordScale ||
      !identical(old.data.controller, data.controller);
}

/// Hosts the backdrop that glass surfaces refract.
///
/// It captures the [wallpaper] + [content] stack to a texture (rate and
/// resolution depend on the current [GlassTier]); [overlay] widgets (the nav
/// pill, the input bar) are drawn above and are *not* part of the capture, so
/// they never refract themselves.
class GlassBackdropScope extends StatefulWidget {
  const GlassBackdropScope({
    super.key,
    required this.controller,
    required this.wallpaper,
    required this.content,
    this.overlay,
    this.monitor,
  });

  final GlassController controller;
  final Widget wallpaper;
  final Widget content;
  final Widget? overlay;
  final GlassPerformanceMonitor? monitor;

  static GlassBackdropData? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_GlassInherited>()
      ?.data;

  @override
  State<GlassBackdropScope> createState() => GlassBackdropScopeState();
}

class GlassBackdropScopeState extends State<GlassBackdropScope>
    with SingleTickerProviderStateMixin {
  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _compositeKey = GlobalKey();
  final GlobalKey _wallKey = GlobalKey();
  final ValueNotifier<int> _version = ValueNotifier<int>(0);

  ui.FragmentProgram? _program;
  ui.Image? _composite;
  ui.Image? _wall;
  Size _wallSize = Size.zero;
  Brightness? _wallBrightness;
  bool _shaderFailed = false;
  bool _busy = false;
  bool _capturing = false;
  int _captureCount = 0;
  int _frame = 0;
  late final Ticker _ticker;
  Timer? _refresh;
  DateTime _activeUntil = DateTime.fromMillisecondsSinceEpoch(0);
  GlassPerformanceMonitor? _ownedMonitor;

  GlassPerformanceMonitor? get _monitor => widget.monitor ?? _ownedMonitor;

  /// Diagnostics for the render harness / bug reports: whether the fragment
  /// program loaded and how many backdrop captures succeeded.
  @visibleForTesting
  bool get debugProgramLoaded => _program != null;

  @visibleForTesting
  int get debugCaptureCount => _captureCount;

  @override
  void initState() {
    super.initState();
    if (widget.monitor == null) {
      _ownedMonitor = GlassPerformanceMonitor(widget.controller)..start();
    }
    _ticker = createTicker(_onTick);
    widget.controller.addListener(_onController);
    ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag').then((p) {
      if (!mounted) return;
      setState(() => _program = p);
      markDirty();
    }).catchError((Object error) {
      // Shader unsupported on this device/engine: every surface falls back to
      // the pre-baked static glass texture (still refraction-shaped, never a
      // blur or a flat tint).
      debugPrint('Liquid glass shader unavailable, using static glass: $error');
      if (mounted) {
        setState(() => _shaderFailed = true);
        widget.controller.setTier(GlassTier.staticTexture);
      }
    });
    // Idle refresh: keeps the captured backdrop honest when content changes
    // without scrolling (incoming messages, typing indicators, presence).
    _refresh = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (_program != null) markDirty();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => markDirty());
  }

  @override
  void didUpdateWidget(GlassBackdropScope old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
    }
    markDirty();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _ticker.dispose();
    widget.controller.removeListener(_onController);
    _ownedMonitor?.stop();
    _composite?.dispose();
    _wall?.dispose();
    _version.dispose();
    super.dispose();
  }

  void _onController() {
    if (!mounted) return;
    setState(() {});
    markDirty();
  }

  /// Asks for fresh captures for the next ~250 ms (scroll, animation, input,
  /// incoming message).
  void markDirty() {
    if (!mounted) return;
    _activeUntil = DateTime.now().add(const Duration(milliseconds: 250));
    if (widget.controller.reduceEffects) return;
    // Without a loaded program there is nothing to feed; the reload path calls
    // markDirty() again once the program is ready.
    if (_program == null) return;
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration _) {
    final tier = widget.controller.tier;
    if (tier.captureEveryNFrames == 0 || widget.controller.reduceEffects) {
      _ticker.stop();
      return;
    }
    _frame++;
    if (_frame % tier.captureEveryNFrames == 0) {
      if (!_capturing) {
        _capturing = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _capturing = false;
          captureNow();
        });
      }
    }
    if (DateTime.now().isAfter(_activeUntil)) _ticker.stop();
  }

  /// Captures the backdrop now. Public so hosts and tests can force a frame.
  Future<void> captureNow() async {
    if (_busy || !mounted) return;
    final tier = widget.controller.tier;
    if (tier.captureEveryNFrames == 0 || widget.controller.reduceEffects) return;
    final boundary = _compositeKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) return;
    _busy = true;
    final sw = Stopwatch()..start();
    try {
      final img = await boundary.toImage(pixelRatio: tier.capturePixelRatio);
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _composite;
      _composite = img;
      old?.dispose();
      await _maybeCaptureWallpaper(boundary.size, tier);
      _monitor?.reportCapture(sw.elapsed);
      _captureCount++;
      _version.value++;
    } catch (error) {
      // A frame that is not yet painted; the next tick retries. Swallow so a
      // failed capture can never break the UI.
      debugPrint('Glass backdrop capture skipped: $error');
    } finally {
      _busy = false;
    }
  }

  /// The wallpaper layer is static between size/theme changes, so it is baked
  /// once at a higher ratio than the per-frame composite capture. That is what
  /// keeps the nav pill's lens sharp (caveat: the low-res capture stair-steps
  /// blob edges) without paying per frame.
  static double wallpaperPixelRatio(GlassTier tier) {
    // Clamped by the engine to the paint bounds, so this needs no tier check.
    return tier.capturePixelRatio < 0.75 ? 0.75 : tier.capturePixelRatio;
  }

  Future<void> _maybeCaptureWallpaper(Size size, GlassTier tier) async {
    final brightness = Theme.of(context).brightness;
    if (_wall != null && _wallSize == size && _wallBrightness == brightness) return;
    final wb = _wallKey.currentContext?.findRenderObject();
    if (wb is! RenderRepaintBoundary || !wb.hasSize) return;
    final img = await wb.toImage(pixelRatio: wallpaperPixelRatio(tier));
    final old = _wall;
    _wall = img;
    old?.dispose();
    _wallSize = size;
    _wallBrightness = brightness;
  }

  @override
  Widget build(BuildContext context) {
    final data = GlassBackdropData(
      controller: widget.controller,
      program: _program,
      shaderFailed: _shaderFailed,
      repaint: _version,
      rootBox: () => _rootKey.currentContext?.findRenderObject() as RenderBox?,
      compositeImage: () => _composite,
      wallpaperImage: () => _wall ?? _composite,
      logicalSize: () =>
          (_rootKey.currentContext?.findRenderObject() as RenderBox?)?.size ?? Size.zero,
      coordScale: GlassCoordinateProbe.scale,
      pixelRatioFor: (layer) => layer == GlassLayer.wallpaper
          ? wallpaperPixelRatio(widget.controller.tier)
          : widget.controller.tier.capturePixelRatio,
      reduceEffects: widget.controller.reduceEffects,
    );
    return _GlassInherited(
      data: data,
      version: data.version,
      child: NotificationListener<Notification>(
        onNotification: (notification) {
          if (notification is ScrollNotification ||
              notification is ScrollMetricsNotification) {
            markDirty();
          }
          return false;
        },
        child: Stack(
          key: _rootKey,
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              key: _compositeKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(key: _wallKey, child: widget.wallpaper),
                  widget.content,
                ],
              ),
            ),
            if (widget.overlay != null) widget.overlay!,
          ],
        ),
      ),
    );
  }
}

/// Convenience: hosts that want the glass pipeline but keep an existing
/// [Scaffold] can wrap it with this. The wallpaper defaults to the theme
/// scaffold colour so the transition from a plain screen is seamless.
class GlassScaffoldHost extends StatelessWidget {
  const GlassScaffoldHost({
    super.key,
    required this.controller,
    required this.content,
    this.overlay,
    this.wallpaper,
    this.monitor,
  });

  final GlassController controller;
  final Widget content;
  final Widget? overlay;
  final Widget? wallpaper;
  final GlassPerformanceMonitor? monitor;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    return GlassBackdropScope(
      controller: controller,
      monitor: monitor,
      wallpaper: wallpaper ?? ColoredBox(color: background),
      content: content,
      overlay: overlay,
    );
  }
}
