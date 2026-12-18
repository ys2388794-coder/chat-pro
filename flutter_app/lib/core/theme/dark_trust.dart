import 'package:material_ui/material_ui.dart';

/// Dark Trust: five colour values, and alpha for everything else.
///
/// The brief allows no other hue. Hierarchy comes from opacity steps of these
/// five values, never from a sixth colour, and glass is built from alpha steps
/// rather than a new tint.
class DarkTrust {
  const DarkTrust._();

  /// Scaffold, thread canvas, inactive wells. About 60% of a screen.
  ///
  /// Near-black with only a hint of blue (the owner asked for black rather than
  /// navy): the blue channel is six points above red and four above green, so it
  /// reads as black with a cool cast instead of a blue field.
  static const Color canvas = Color(0xFF080A0E);

  /// Rows, cards, inputs, dock, bubbles, control tracks. About 30%.
  ///
  /// Lifted off the near-black canvas by the same step it had before, so a row
  /// still reads as raised: 18/22/29 against the canvas' 8/10/14.
  static const Color surface = Color(0xFF12161D);

  /// Primary actions, active states, security marks. About 10%.
  static const Color accent = Color(0xFF00D1A9);

  /// All text and neutral icons. Never pure white.
  static const Color text = Color(0xFFE6EAF2);

  /// Errors and destructive actions only.
  static const Color danger = Color(0xFFFF5C5C);

  // Alpha steps of [text].
  static const Color textSecondary = Color(0xA6E6EAF2); // 65%
  static const Color textTertiary = Color(0x80E6EAF2); // 50%
  static const Color textMuted = Color(0x61E6EAF2); // 38%
  static const Color hairline = Color(0x1FE6EAF2); // 12%
  static const Color hairlineSoft = Color(0x14E6EAF2); // 8%

  // Alpha steps of [accent] and [danger].
  static const Color accentGlow = Color(0x2E00D1A9); // 18%
  static const Color accentGlass = Color(0x5900D1A9); // 35%
  static const Color dangerTint = Color(0x26FF5C5C); // 15%

  /// 48dp minimum touch target. Controls may be drawn smaller than this; the
  /// tappable area never is.
  static const double minTapTarget = 48;
}
