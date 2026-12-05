import 'package:material_ui/material_ui.dart';

import '../../../core/theme/dark_trust.dart';

/// One bubble style. Every colour is one of the five Dark Trust values or an
/// opaque blend of two of them over the canvas, so a note can be customised
/// without bringing in a sixth hue. Fills are opaque on purpose: the bubble
/// overlaps the avatar ring and nothing may show through it.
class NoteBubbleStyle {
  const NoteBubbleStyle(
    this.id,
    this.fill,
    this.fg, {
    this.gradient,
    this.border = DarkTrust.hairline,
  });

  final String id;
  final Color fill;
  final Color fg;
  final Gradient? gradient;
  final Color border;
}

Color _mix(Color base, Color over, double alpha) =>
    Color.alphaBlend(over.withValues(alpha: alpha), base);

NoteBubbleStyle _solid(String id, Color fill, Color fg) =>
    NoteBubbleStyle(id, fill, fg);

NoteBubbleStyle _grad(String id, Color a, Color b, Color fg) => NoteBubbleStyle(
      id,
      Color.lerp(a, b, 0.5)!,
      fg,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [a, b],
      ),
    );

class NoteStyles {
  const NoteStyles._();

  static const String defaultId = 's00';

  static final Color _c = DarkTrust.canvas;
  static const Color _t = DarkTrust.text;
  static const Color _a = DarkTrust.accent;
  static const Color _d = DarkTrust.danger;

  /// Five pages of six, like the reference. Page 0 is neutral steps, page 1
  /// accent tints, page 2 danger tints, pages 3 and 4 gradients.
  static final List<List<NoteBubbleStyle>> pages = [
    [
      _solid('s00', DarkTrust.surface, _t),
      _solid('s01', _mix(DarkTrust.surface, _t, .08), _t),
      _solid('s02', _mix(DarkTrust.surface, _t, .16), _t),
      _solid('s03', _mix(_c, _t, .30), _t),
      _solid('s04', _mix(_c, _t, .60), _c),
      _solid('s05', _t, _c),
    ],
    [
      _solid('s10', _mix(_c, _a, .12), _a),
      _solid('s11', _mix(_c, _a, .20), _a),
      _solid('s12', _mix(_c, _a, .30), _t),
      _solid('s13', _mix(_c, _a, .45), _t),
      _solid('s14', _mix(_c, _a, .75), _c),
      _solid('s15', _a, _c),
    ],
    [
      _solid('s20', _mix(_c, _d, .12), _d),
      _solid('s21', _mix(_c, _d, .20), _d),
      _solid('s22', _mix(_c, _d, .30), _t),
      _solid('s23', _mix(_c, _d, .45), _t),
      _solid('s24', _mix(_c, _d, .75), _c),
      _solid('s25', _d, _c),
    ],
    [
      _grad('s30', _mix(_c, _a, .55), _c, _t),
      _grad('s31', _c, _mix(_c, _a, .55), _t),
      _grad('s32', _a, _c, _t),
      _grad('s33', _mix(_c, _a, .30), _mix(_c, _t, .30), _t),
      _grad('s34', _a, _t, _c),
      _grad('s35', _t, _a, _c),
    ],
    [
      _grad('s40', _t, _c, _t),
      _grad('s41', _c, _t, _c),
      _grad('s42', _mix(_c, _d, .55), _c, _t),
      _grad('s43', _d, _t, _c),
      _grad('s44', _mix(_c, _d, .30), _mix(_c, _t, .30), _t),
      _grad('s45', DarkTrust.surface, _mix(_c, _a, .55), _t),
    ],
  ];

  static NoteBubbleStyle? byId(String id) {
    for (final page in pages) {
      for (final s in page) {
        if (s.id == id) return s;
      }
    }
    return null;
  }

  static NoteBubbleStyle get defaultStyle => pages[0][0];

  /// The style a note renders with. A note written by an older build has no
  /// style id, only bg_hex / text_hex, so those still render as before.
  static NoteBubbleStyle resolve({
    required String styleId,
    required String bgHex,
    required String textHex,
  }) {
    final byStyle = byId(styleId);
    if (byStyle != null) return byStyle;
    final bg = _hex(bgHex);
    final fg = _hex(textHex);
    if (bg == null || fg == null) return defaultStyle;
    // The old default was white on near-black text. It is not a Dark Trust
    // colour, so it renders as the default style instead.
    if (bgHex.toUpperCase() == '#FFFFFF') return defaultStyle;
    return NoteBubbleStyle('legacy', bg, fg);
  }

  static Color? _hex(String hex) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      return v == null ? null : Color(v);
    }
    if (clean.length == 8) {
      final v = int.tryParse(clean, radix: 16);
      return v == null ? null : Color(v);
    }
    return null;
  }

  static String hexOf(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}
