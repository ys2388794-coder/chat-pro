import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG contrast ratio between two colours.
///
/// The palette assertions below check that a colour is legible, not only that
/// it is a particular hex, so a future palette change that breaks readability
/// fails here even if someone updates the constants.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('Dark Trust palette', () {
    test('the five tokens are pinned', () {
      expect(DarkTrust.canvas, const Color(0xFF0B1220));
      expect(DarkTrust.surface, const Color(0xFF101418));
      expect(DarkTrust.accent, const Color(0xFF00D1A9));
      expect(DarkTrust.text, const Color(0xFFE6EAF2));
      expect(DarkTrust.danger, const Color(0xFFFF5C5C));
    });

    test('no pure white or pure black anywhere in the palette', () {
      const values = [
        DarkTrust.canvas,
        DarkTrust.surface,
        DarkTrust.accent,
        DarkTrust.text,
        DarkTrust.danger,
        DarkTrust.textSecondary,
        DarkTrust.textTertiary,
        DarkTrust.textMuted,
        DarkTrust.hairline,
      ];
      for (final c in values) {
        expect(c, isNot(const Color(0xFFFFFFFF)));
        expect(c, isNot(const Color(0xFF000000)));
      }
    });

    test('every app alias resolves onto a token, not a private hue', () {
      expect(AppTheme.ink, DarkTrust.text);
      expect(AppTheme.paper, DarkTrust.canvas);
      expect(AppTheme.rust, DarkTrust.accent);
      expect(AppTheme.sand, DarkTrust.accent);
      expect(AppTheme.whatsappBg, DarkTrust.canvas);
      expect(AppTheme.panelBg, DarkTrust.surface);
      expect(AppTheme.elevatedCard, DarkTrust.surface);
      expect(AppTheme.accentGreen, DarkTrust.accent);
      expect(AppTheme.accentBlue, DarkTrust.accent);
      expect(AppTheme.badgeCoral, DarkTrust.danger);
      expect(AppTheme.tickBlue, DarkTrust.accent);
      expect(AppTheme.streakOrange, DarkTrust.danger);
      expect(AppTheme.darkHairline, DarkTrust.hairline);
      expect(AppTheme.lightHairline, DarkTrust.hairline);
      expect(AppTheme.primarySeed, DarkTrust.accent);
    });

    test('text, accent and danger are legible on the canvas', () {
      expect(_contrast(DarkTrust.text, DarkTrust.canvas),
          greaterThanOrEqualTo(7.0));
      expect(_contrast(DarkTrust.accent, DarkTrust.canvas),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(DarkTrust.danger, DarkTrust.canvas),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(DarkTrust.text, DarkTrust.surface),
          greaterThanOrEqualTo(7.0));
    });

    test('the theme resolves to the one dark identity', () {
      final theme = AppTheme.dark();
      expect(theme.colorScheme.surface, DarkTrust.canvas);
      expect(theme.colorScheme.primary, DarkTrust.accent);
      expect(theme.colorScheme.onSurface, DarkTrust.text);
      expect(theme.colorScheme.error, DarkTrust.danger);
      // The light entry point is the same identity, not a second palette.
      expect(AppTheme.light().colorScheme.surface, DarkTrust.canvas);
      expect(AppTheme.light().colorScheme.primary, DarkTrust.accent);
    });

    test('bubbles carry direction through the accent, not a second fill', () {
      final scheme = AppTheme.dark().colorScheme;
      final bubbles = ChatBubbleColors.forBrightness(Brightness.dark, scheme);
      expect(bubbles.outgoingBg, DarkTrust.surface);
      expect(bubbles.incomingBg, DarkTrust.surface);
      expect(bubbles.outgoingFg, DarkTrust.text);
      expect(bubbles.replyBarColor, DarkTrust.accent);
      expect(bubbles.ephemeralBadge, DarkTrust.danger);
      expect(_contrast(bubbles.outgoingBg, bubbles.outgoingFg),
          greaterThanOrEqualTo(7.0));
    });
  });
}
