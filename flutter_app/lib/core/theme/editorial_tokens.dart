import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'dark_trust.dart';

/// Editorial layout tokens for the chat list.
///
/// The design is a print-inspired list: a small-caps dateline, an oversized
/// light-weight title, hairline rules and text-only rows. It replaces the
/// avatar/card treatment, so every value here is deliberately literal and
/// named, rather than being derived from the Material scale.
///
/// Colours are fixed by the design (paper + accent), not by the seed colour,
/// so the glass chrome stays the only themed surface on the screen.
class EditorialTokens extends ThemeExtension<EditorialTokens> {
  const EditorialTokens({
    required this.paper,
    required this.ink,
    required this.accent,
    required this.ruleInk,
    this.bubbleRadius = 22,
    this.bubbleTailRadius = 22,
  });

  /// Page background behind the list.
  final Color paper;

  /// Primary text colour.
  final Color ink;

  /// Small-caps dateline, unread dot and other accents.
  final Color accent;

  /// Colour of the hairline rules, at the alpha the design asks for.
  final Color ruleInk;

  /// The bubble corner radius the customisation screen picked. Every corner
  /// but the tapered one.
  final double bubbleRadius;

  /// The tapered corner, nearest the sender's own edge. Equal to
  /// [bubbleRadius] on the shapes that do not taper.
  final double bubbleTailRadius;

  /// Corners for a bubble from [mine], in the reading direction.
  BorderRadius bubbleCorners({
    required bool mine,
    required TextDirection direction,
  }) => editorialBubbleCorners(
    radius: bubbleRadius,
    tailRadius: bubbleTailRadius,
    mine: mine,
    direction: direction,
  );

  /// Raised card / tile fill. Dark Trust owns the value.
  Color get surface => DarkTrust.surface;

  /// Delivery states, timestamps and other secondary small print: 55% ink.
  Color get inkFaint => ink.withValues(alpha: previewOpacity);

  // Spacing / type scale, shared by both brightnesses.
  static const double rowPaddingH = 28;
  static const double rowPaddingV = 18;
  static const double dividerInset = 28;
  static const double dividerThickness = 0.5;
  static const double titleSize = 56;
  static const double titleTracking = -1.5;
  static const double nameSize = 21;
  static const double nameTracking = -0.3;
  static const double previewSize = 15.5;
  static const double timeSize = 11.5;
  static const double timeTracking = 1.1;
  static const double datelineSize = 12;
  static const double datelineTracking = 2.2;

  /// Bottom padding that lets rows scroll under the floating glass dock.
  static const double listBottomPadding = 200;

  /// Hairline divider colour: 20% ink.
  static double get dividerOpacity => 0.20;

  /// Preview text colour: 55% ink.
  static double get previewOpacity => 0.55;

  /// Both brightnesses are Dark Trust: five values, aliased here so the list
  /// and Settings share one palette with the rest of the app.
  static const EditorialTokens dark = EditorialTokens(
    paper: DarkTrust.canvas,
    ink: DarkTrust.text,
    accent: DarkTrust.accent,
    ruleInk: DarkTrust.text,
  );

  static const EditorialTokens light = dark;

  static EditorialTokens of(BuildContext context) =>
      Theme.of(context).extension<EditorialTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  /// The ink colour at a fraction of its opacity, for secondary text.
  Color inkAt(double opacity) => ink.withValues(alpha: opacity);

  @override
  EditorialTokens copyWith({
    Color? paper,
    Color? ink,
    Color? accent,
    Color? ruleInk,
    double? bubbleRadius,
    double? bubbleTailRadius,
  }) => EditorialTokens(
    paper: paper ?? this.paper,
    ink: ink ?? this.ink,
    accent: accent ?? this.accent,
    ruleInk: ruleInk ?? this.ruleInk,
    bubbleRadius: bubbleRadius ?? this.bubbleRadius,
    bubbleTailRadius: bubbleTailRadius ?? this.bubbleTailRadius,
  );

  @override
  EditorialTokens lerp(ThemeExtension<EditorialTokens>? other, double t) {
    if (other is! EditorialTokens) return this;
    return EditorialTokens(
      paper: Color.lerp(paper, other.paper, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      ruleInk: Color.lerp(ruleInk, other.ruleInk, t)!,
      bubbleRadius: lerpDouble(bubbleRadius, other.bubbleRadius, t) ??
          bubbleRadius,
      bubbleTailRadius: lerpDouble(bubbleTailRadius, other.bubbleTailRadius, t) ??
          bubbleTailRadius,
    );
  }
}


/// Corners for one bubble: the tapered corner sits at the bottom of the
/// sender's own side, so the shape reads as coming from that side in both
/// directions.
BorderRadius editorialBubbleCorners({
  required double radius,
  required double tailRadius,
  required bool mine,
  required TextDirection direction,
}) {
  if (tailRadius == radius) return BorderRadius.circular(radius);
  final body = Radius.circular(radius);
  final tail = Radius.circular(tailRadius);
  final rtl = direction == TextDirection.rtl;
  if (mine) {
    return rtl
        ? BorderRadius.only(
            bottomLeft: tail,
            bottomRight: body,
            topLeft: body,
            topRight: body,
          )
        : BorderRadius.only(
            bottomRight: tail,
            bottomLeft: body,
            topLeft: body,
            topRight: body,
          );
  }
  return rtl
      ? BorderRadius.only(
          bottomRight: tail,
          bottomLeft: body,
          topLeft: body,
          topRight: body,
        )
      : BorderRadius.only(
          bottomLeft: tail,
          bottomRight: body,
          topLeft: body,
          topRight: body,
        );
}
