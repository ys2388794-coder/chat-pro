import 'package:material_ui/material_ui.dart';

import 'glass_backdrop.dart';
import 'liquid_glass_surface.dart';

/// Chat Pro's two glass surfaces.
///
/// Design constraint from the owner (liquid-glass reference v2): glass exists
/// **only** on the floating bottom-navigation pill and on the message
/// input/send bar. Chat tiles, bubbles and modals stay flat so text keeps full
/// contrast, and the app background is untouched.

/// Floating bottom-navigation pill, rendered as real liquid glass.
///
/// It refracts the page wallpaper ([GlassLayer.wallpaper]) — the capture lives
/// under the scrolling content, so the pill lenses the background and never
/// itself. Items are supplied by the caller, which keeps all existing
/// navigation state and logic in place; only the chrome changes.
class GlassNavPill extends StatelessWidget {
  const GlassNavPill({
    super.key,
    required this.child,
    this.height = 66,
    this.borderRadius = 34,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: borderRadius,
      layer: GlassLayer.wallpaper,
      height: height,
      padding: padding,
      child: child,
    );
  }
}

/// Message input/send bar, rendered as real liquid glass.
///
/// Refracts the composite layer (chat wallpaper, bubbles scrolling underneath)
/// because the bar floats above the message list. The bubbles themselves stay
/// flat.
class GlassInputBar extends StatelessWidget {
  const GlassInputBar({
    super.key,
    required this.child,
    this.borderRadius = 26,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: borderRadius,
      layer: GlassLayer.composite,
      padding: padding,
      child: child,
    );
  }
}

/// Small model badge that mirrors the glass look as a flat chip. Reading aid,
/// not glass: it labels which tier is active so a reviewer can see the effect.
class GlassTierBadge extends StatelessWidget {
  const GlassTierBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
      ),
    );
  }
}
