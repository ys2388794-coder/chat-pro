import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'glass_tokens.dart';

/// The reel's material.
///
/// The package's iOS 27 regular preset carries a 20 pt refraction height and a
/// 60 pt displacement, and a frost blur that softens the backdrop before it is
/// bent. On a phone that reads as a plain dark blur: the bend is there, but
/// there is nothing sharp behind it to prove it.
///
/// This is the same glass, pushed until the lens is obvious: a 34 pt bevel with
/// a 120 pt displacement, a fraction of the frost so the backdrop keeps its
/// edges, a touch of dispersion so the rim splits light the way glass does, and
/// a brighter glint on a thicker contour. `refractionFitsShape` stays on, which
/// is what keeps the lens from sampling past the centre line of the short nav
/// pill.
LiquidGlassSettings reelGlassSettings(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return LiquidGlassSettings(
    refractionHeight: 34,
    refractionAmount: 120,
    refractionFitsShape: true,
    // Was the preset's ~4.5: enough blur to hide the refraction behind it.
    frost: 1.6,
    dispersion: dark ? 0.07 : 0.06,
    highlight: dark ? 0.92 : 0.85,
    // The rim line: thicker and brighter than the preset's 0.88/1.
    contourStrength: dark ? 1 : 0.7,
    contourDirectionality: 1,
    bevelShadowStrength: 0.05,
    tintAmount: 0.12,
  );
}

/// Appearance for one shape.
///
/// The glass itself carries only a 12% edge band, so the bevel still shows the
/// refracted backdrop and the fresnel glint is not washed out. The 92% body
/// tint is painted inside the bevel by [PackageGlassSurface].
LiquidGlassAppearance glassAppearance({
  required GlassTokens tokens,
  required Brightness brightness,
}) =>
    LiquidGlassAppearance.ios27Regular(
      brightness: brightness,
      tint: tokens.tint.withValues(alpha: 0.12),
    );

/// Real liquid glass from `liquid_glass_renderer`: the iOS 27 bevel lens on
/// Flutter GPU, drawn where it sits in the Stack so it samples the pixels
/// behind it.
///
/// Use [grouped] inside a [LiquidGlassBlendGroup] so neighbouring shapes can
/// melt; otherwise the surface brings its own [LiquidGlassLayer].
class PackageGlassSurface extends StatelessWidget {
  const PackageGlassSurface({
    super.key,
    required this.borderRadius,
    required this.tokens,
    this.child,
    this.padding,
    this.width,
    this.height,
    this.grouped = false,
    this.appearance,
    this.settings,
    this.bodyTint = true,
  });

  final double borderRadius;
  final GlassTokens tokens;
  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  /// Render as `LiquidGlass.grouped` for a parent [LiquidGlassBlendGroup].
  final bool grouped;

  final LiquidGlassAppearance? appearance;
  final LiquidGlassSettings? settings;

  /// Paint the 92% body tint inside the bevel.
  final bool bodyTint;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bevel = (settings ?? reelGlassSettings(brightness)).refractionHeight;
    final content = padding == null ? child : Padding(padding: padding!, child: child);
    final shape = LiquidRoundedSuperellipse(borderRadius: borderRadius);

    final body = SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (bodyTint)
            Positioned.fill(
              // Feathered so the 92% body does not end in a hard line against
              // the 12% bevel band.
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: bevel * 0.35,
                  sigmaY: bevel * 0.35,
                  tileMode: TileMode.decal,
                ),
                child: Padding(
                  padding: EdgeInsets.all(bevel * 0.5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.tint,
                      borderRadius: BorderRadius.circular(
                        GlassTokens.nestedRadius(borderRadius, bevel),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (content != null)
            // The surface's content is interactive (TextField, InkResponse) and
            // the glass shape sits above the Scaffold's Material, so provide a
            // transparent one here. It must be the same Material library as
            // the widgets inside, or the lookup misses.
            Material(type: MaterialType.transparency, child: content),
        ],
      ),
    );

    final look = appearance ?? glassAppearance(tokens: tokens, brightness: brightness);

    if (grouped) {
      return LiquidGlass.grouped(shape: shape, appearance: look, child: body);
    }
    return LiquidGlassLayer(
      settings: settings ?? reelGlassSettings(brightness),
      defaultAppearance: look,
      child: LiquidGlass(shape: shape, child: body),
    );
  }
}
