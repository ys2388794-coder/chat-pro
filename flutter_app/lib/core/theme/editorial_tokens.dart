import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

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
  });

  /// Page background behind the list.
  final Color paper;

  /// Primary text colour.
  final Color ink;

  /// Small-caps dateline, unread dot and other accents.
  final Color accent;

  /// Colour of the hairline rules, at the alpha the design asks for.
  final Color ruleInk;

  /// Raised card / tile fill: the ink at 7% over the paper.
  Color get surface => Color.alphaBlend(ink.withValues(alpha: 0.07), paper);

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
  static const double unreadDotSize = 8;

  /// Bottom padding that lets rows scroll under the floating glass dock.
  static const double listBottomPadding = 200;

  /// Hairline divider colour: 20% ink.
  static double get dividerOpacity => 0.20;

  /// Preview text colour: 55% ink.
  static double get previewOpacity => 0.55;

  /// The light theme: warm paper, burnt-orange accent.
  static const EditorialTokens light = EditorialTokens(
    paper: Color(0xFFFAF8F4),
    ink: Color(0xFF1A1714),
    accent: Color(0xFF9A3412),
    ruleInk: Color(0xFF1A1714),
  );

  /// The dark theme: near-black paper, sand accent.
  static const EditorialTokens dark = EditorialTokens(
    paper: Color(0xFF0B1220),
    ink: Color(0xFFEDF1F7),
    accent: Color(0xFF00D4AA),
    ruleInk: Color(0xFFEDF1F7),
  );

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
  }) =>
      EditorialTokens(
        paper: paper ?? this.paper,
        ink: ink ?? this.ink,
        accent: accent ?? this.accent,
        ruleInk: ruleInk ?? this.ruleInk,
      );

  @override
  EditorialTokens lerp(ThemeExtension<EditorialTokens>? other, double t) {
    if (other is! EditorialTokens) return this;
    return EditorialTokens(
      paper: Color.lerp(paper, other.paper, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      ruleInk: Color.lerp(ruleInk, other.ruleInk, t)!,
    );
  }
}
