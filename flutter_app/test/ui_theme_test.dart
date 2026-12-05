import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG contrast ratio between two colours.
///
/// The palette assertions below check that a colour is *legible*, not only that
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
  group('brand palette consistency', () {
    test('light outgoing bubble follows the rust brand (not WhatsApp green)', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: AppTheme.primarySeed,
        brightness: Brightness.light,
      );
      final bubbles = ChatBubbleColors.forBrightness(Brightness.light, scheme);
      expect(bubbles.outgoingBg, AppTheme.rust);
      expect(bubbles.outgoingFg, Colors.white);
      expect(_contrast(bubbles.outgoingBg, bubbles.outgoingFg),
          greaterThanOrEqualTo(4.5));
    });

    test('dark outgoing bubble keeps the deep rust tint', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: AppTheme.primarySeed,
        brightness: Brightness.dark,
      );
      final bubbles = ChatBubbleColors.forBrightness(Brightness.dark, scheme);
      expect(bubbles.outgoingBg, AppTheme.outgoingBubble);
      expect(bubbles.outgoingFg, Colors.white);
      expect(_contrast(bubbles.outgoingBg, bubbles.outgoingFg),
          greaterThanOrEqualTo(4.5));
    });

    test('brand constants stay pinned to the owner palette', () {
      expect(AppTheme.rust, const Color(0xFF9A3412));
      expect(AppTheme.sand, const Color(0xFFE8C07A));
      expect(AppTheme.accentGreen, const Color(0xFF00C2A8));
      expect(AppTheme.badgeCoral, const Color(0xFFFF6B5E));
      expect(AppTheme.primarySeed, AppTheme.rust);
    });

    test('the seed tone-maps to a warm primary, never the old violet', () {
      // fromSeed is what makes a sand accent legible on near-black and a rust
      // accent legible on paper, so the theme deliberately does not override
      // primary. This pins that decision: the derived primary is not violet.
      final light = ColorScheme.fromSeed(
        seedColor: AppTheme.rust,
        brightness: Brightness.light,
      );
      final dark = ColorScheme.fromSeed(
        seedColor: AppTheme.sand,
        brightness: Brightness.dark,
      );
      const oldViolet = Color(0xFF5B4BDB);
      expect(light.primary, isNot(oldViolet));
      expect(dark.primary, isNot(oldViolet));
      expect(light.primary.r, greaterThan(light.primary.b),
          reason: 'a warm primary should carry more red than blue');
      expect(dark.primary.r, greaterThan(dark.primary.b),
          reason: 'a warm primary should carry more red than blue');
    });
  });
}
