import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Theme;

import 'glass_tier.dart';

/// Which layer a surface visually belongs to.
///
/// Kept for call-site compatibility: with the package renderer every surface
/// samples exactly the pixels painted behind it, so the distinction no longer
/// selects a different capture.
enum GlassLayer { composite, wallpaper }

/// Immutable view of what surfaces need from the nearest [GlassBackdropScope].
@immutable
class GlassBackdropData {
  const GlassBackdropData({required this.controller});

  final GlassController controller;
}

/// Hosts the content the glass samples.
///
/// The glass widgets live in [overlay], above [wallpaper] and [content], in one
/// [Stack], so `liquid_glass_renderer` samples exactly the pixels painted
/// behind them. There is no CPU backdrop capture any more: the package reads
/// the backdrop on the GPU.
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

  /// Kept for API compatibility. The package has no CPU capture to budget, so
  /// the monitor is owned by the app (see `glass_settings.dart`).
  final GlassPerformanceMonitor? monitor;

  static GlassBackdropData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassInherited>()?.data;

  /// Non-listening lookup, for callbacks that must not create a dependency.
  static GlassBackdropData? readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_GlassInherited>()?.data;

  @override
  State<GlassBackdropScope> createState() => GlassBackdropScopeState();
}

class GlassBackdropScopeState extends State<GlassBackdropScope> {
  /// Kept so hosts and tests can still ask for a frame. Nothing to capture
  /// now: the package reads the backdrop on the GPU.
  Future<void> captureNow() async {}

  /// Kept for call sites that used to signal scroll or animation activity.
  void markDirty() {}

  @override
  Widget build(BuildContext context) {
    return _GlassInherited(
      data: GlassBackdropData(controller: widget.controller),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.wallpaper,
          widget.content,
          if (widget.overlay != null) widget.overlay!,
        ],
      ),
    );
  }
}

class _GlassInherited extends InheritedWidget {
  const _GlassInherited({required this.data, required super.child});

  final GlassBackdropData data;

  @override
  bool updateShouldNotify(_GlassInherited old) =>
      !identical(old.data.controller, data.controller);
}

/// Convenience: hosts that keep an existing [Scaffold] and want the glass
/// pipeline around it. The wallpaper defaults to the theme scaffold colour.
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
