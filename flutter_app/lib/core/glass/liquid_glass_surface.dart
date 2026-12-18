import 'package:material_ui/material_ui.dart';

import 'glass_backdrop.dart';
import 'glass_tier.dart';
import 'glass_tokens.dart';
import 'package_glass_surface.dart';

/// Reusable liquid glass surface.
///
/// Real refraction from `liquid_glass_renderer` (the iOS 27 bevel lens, on
/// Flutter GPU). "Reduce visual effects", the solid low-power tier, and any
/// tree with no glass host render a flat Material 3 surface instead — never a
/// plain blur.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    this.child,
    this.borderRadius = 28,
    this.tintOpacity,
    this.padding,
    this.width,
    this.height,
    this.grouped = false,
  });

  final Widget? child;
  final double borderRadius;

  /// Overrides the body tint strength (0..1) for this surface only.
  final double? tintOpacity;

  /// Join a parent [LiquidGlassBlendGroup] instead of owning a layer.
  final bool grouped;

  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final base = GlassTokens.of(context);
    final tokens = tintOpacity == null
        ? base
        : base.copyWith(tint: base.tint.withValues(alpha: tintOpacity!));
    final data = GlassBackdropScope.maybeOf(context);
    final controller = data?.controller;
    final flat = controller == null ||
        controller.reduceEffects ||
        controller.tier == GlassTier.staticTexture;

    if (flat) {
      final content = padding == null ? child : Padding(padding: padding!, child: child);
      return _FlatSurface(
        radius: borderRadius,
        tokens: base,
        width: width,
        height: height,
        child: content,
      );
    }
    return PackageGlassSurface(
      borderRadius: borderRadius,
      tokens: tokens,
      padding: padding,
      width: width,
      height: height,
      grouped: grouped,
      child: child,
    );
  }
}

class _FlatSurface extends StatelessWidget {
  const _FlatSurface({
    required this.radius,
    required this.tokens,
    this.child,
    this.width,
    this.height,
  });

  final double radius;
  final GlassTokens tokens;
  final Widget? child;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: scheme.surfaceTint,
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: tokens.flatOutline.withValues(alpha: 0.5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
