import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import '../theme/dark_trust.dart';

/// Shared light/dark tokens that drive every liquid-glass surface.
///
/// This is the single source of optical truth: every [LiquidGlassSurface]
/// (bottom navigation pill, message input/send bar) reads its refraction
/// thickness, edge-lensing strength and specular parameters from here, and the
/// settings screen lerps the flat fallback colours. Values come from the
/// verified liquid-glass reference (v2) and are tuned so the glass stays
/// legible on top of Chat Pro's real canvases (WhatsApp-style #0B141A in dark,
/// #F0F2F5 in light): the body tint is ~92% opaque and the refraction is
/// confined to the rim band, so text over the glass keeps its contrast while
/// the edge still lenses the content behind it.
@immutable
class GlassTokens extends ThemeExtension<GlassTokens> {
  const GlassTokens({
    required this.thickness,
    required this.lensing,
    required this.magnify,
    required this.specular,
    required this.shininess,
    required this.dispersion,
    required this.lightDirection,
    required this.tint,
    required this.rim,
    required this.flatSurface,
    required this.flatOutline,
  });

  /// Width of the refracting edge band, in logical pixels.
  final double thickness;

  /// Edge lensing strength (0..1.5). How far edge content is bent.
  final double lensing;

  /// Interior magnification (0..0.2).
  final double magnify;

  /// Specular highlight intensity (0..1.5).
  final double specular;

  /// Specular sharpness (higher is tighter).
  final double shininess;

  /// Chromatic dispersion at the edge (0..0.2).
  final double dispersion;

  /// Light direction in surface space (x right, y down).
  final Offset lightDirection;

  /// Body tint; alpha is strength (~92% so text stays readable).
  final Color tint;

  /// Fresnel rim colour; alpha is strength.
  final Color rim;

  /// Colours used by the flat Material 3 fallback ("Reduce visual effects").
  final Color flatSurface;
  final Color flatOutline;

  static const GlassTokens light = GlassTokens(
    thickness: 20,
    lensing: 1.0,
    magnify: 0.045,
    specular: 0.85,
    shininess: 38,
    dispersion: 0.035,
    lightDirection: Offset(-0.6, -0.8),
    // 77%: dense enough for onSurface text over a bright canvas, open enough
    // that the backdrop still shows through the lens.
    tint: Color(0xC412161D),
    rim: Color(0x99E6EAF2),
    flatSurface: DarkTrust.surface,
    flatOutline: DarkTrust.hairline,
  );

  static const GlassTokens dark = GlassTokens(
    // A wider refracting band than the 20 the preset draws with.
    thickness: 30,
    lensing: 1.1,
    magnify: 0.05,
    specular: 0.7,
    shininess: 46,
    dispersion: 0.04,
    lightDirection: Offset(-0.6, -0.8),
    // 70% slate: enough body for white text on the bar, and little enough that
    // the backdrop still shows through and the lens has something to bend.
    tint: Color(0xB312161D),
    rim: Color(0xCCE6EAF2),
    flatSurface: DarkTrust.surface,
    flatOutline: DarkTrust.hairline,
  );

  /// Inner corner radius for a child nested inside a rounded parent.
  ///
  /// The outer radius starts at the outside edge, so [gap] is the padding plus
  /// any border width: `parent - gap`. Below half the parent radius the two
  /// corners stop reading as a pair, so the result is floored there. Once the
  /// gap approaches twice the parent radius the corners are far enough apart to
  /// be independent, so it eases back toward the child's own radius
  /// [ownRadius] (the parent's by default).
  static double nestedRadius(double parent, double gap, {double? ownRadius}) {
    final own = ownRadius ?? parent;
    final floored = math.max(parent - gap, parent * 0.5);
    final t = (gap / (2 * parent)).clamp(0.0, 1.0);
    final eased = t * t * (3 - 2 * t);
    return floored + (own - floored) * eased;
  }

  static GlassTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<GlassTokens>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  GlassTokens copyWith({
    double? thickness,
    double? lensing,
    double? magnify,
    double? specular,
    double? shininess,
    double? dispersion,
    Offset? lightDirection,
    Color? tint,
    Color? rim,
    Color? flatSurface,
    Color? flatOutline,
  }) =>
      GlassTokens(
        thickness: thickness ?? this.thickness,
        lensing: lensing ?? this.lensing,
        magnify: magnify ?? this.magnify,
        specular: specular ?? this.specular,
        shininess: shininess ?? this.shininess,
        dispersion: dispersion ?? this.dispersion,
        lightDirection: lightDirection ?? this.lightDirection,
        tint: tint ?? this.tint,
        rim: rim ?? this.rim,
        flatSurface: flatSurface ?? this.flatSurface,
        flatOutline: flatOutline ?? this.flatOutline,
      );

  @override
  GlassTokens lerp(ThemeExtension<GlassTokens>? other, double t) {
    if (other is! GlassTokens) return this;
    return GlassTokens(
      thickness: lerpDouble(thickness, other.thickness, t)!,
      lensing: lerpDouble(lensing, other.lensing, t)!,
      magnify: lerpDouble(magnify, other.magnify, t)!,
      specular: lerpDouble(specular, other.specular, t)!,
      shininess: lerpDouble(shininess, other.shininess, t)!,
      dispersion: lerpDouble(dispersion, other.dispersion, t)!,
      lightDirection: Offset.lerp(lightDirection, other.lightDirection, t)!,
      tint: Color.lerp(tint, other.tint, t)!,
      rim: Color.lerp(rim, other.rim, t)!,
      flatSurface: Color.lerp(flatSurface, other.flatSurface, t)!,
      flatOutline: Color.lerp(flatOutline, other.flatOutline, t)!,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GlassTokens &&
      other.thickness == thickness &&
      other.lensing == lensing &&
      other.magnify == magnify &&
      other.specular == specular &&
      other.shininess == shininess &&
      other.dispersion == dispersion &&
      other.lightDirection == lightDirection &&
      other.tint == tint &&
      other.rim == rim &&
      other.flatSurface == flatSurface &&
      other.flatOutline == flatOutline;

  @override
  int get hashCode => Object.hash(thickness, lensing, magnify, specular,
      shininess, dispersion, lightDirection, tint, rim, flatSurface, flatOutline);
}
