import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'glass_tokens.dart';

/// The reel's material: the package's iOS 27 regular preset, light or dark.
///
/// The preset carries a 20 pt refraction height / 60 pt displacement bevel and
/// `refractionFitsShape`, which shrinks the lens on short shapes such as the
/// 64 pt nav pill so the rim never samples past the centre line.
LiquidGlassSettings reelGlassSettings(Brightness brightness) =>
    LiquidGlassSettings.ios27Regular(brightness: brightness);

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

    // A transparent Material ancestor: the shapes hold InkResponses, and a
    // glass surface is not Material, so the ripple must not inherit the page's
    // Material across the layer boundary. Transparency keeps the backdrop
    // visible, which is what the glass refracts.
    final body = Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (bodyTint)
              Positioned.fill(
                // Feathered so the 92% body does not end in a hard line
                // against the 12% bevel band.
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
            if (content != null) content,
          ],
        ),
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
