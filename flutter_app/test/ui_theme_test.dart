import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('brand palette consistency', () {
    test('the five Dark Trust values are the only hues', () {
      expect(DarkTrust.canvas, const Color(0xFF0B1220));
      expect(DarkTrust.surface, const Color(0xFF101418));
      expect(DarkTrust.accent, const Color(0xFF00D1A9));
      expect(DarkTrust.text, const Color(0xFFE6EAF2));
      expect(DarkTrust.danger, const Color(0xFFFF5C5C));
    });

    test('the old palette names are aliases into Dark Trust, not new colours', () {
      // Screens that still say accentGreen / accentBlue / primaryIndigo render
      // in the accent, so no screen can introduce a sixth colour.
      expect(AppTheme.accentGreen, DarkTrust.accent);
      expect(AppTheme.accentBlue, DarkTrust.accent);
      expect(AppTheme.primaryIndigo, DarkTrust.accent);
      expect(AppTheme.badgeCoral, DarkTrust.accent);
      expect(AppTheme.tickBlue, DarkTrust.accent);
      expect(AppTheme.streakOrange, DarkTrust.accent);
      expect(AppTheme.whatsappBg, DarkTrust.canvas);
      expect(AppTheme.elevatedCard, DarkTrust.surface);
    });

    test('both brightnesses build the same Dark Trust theme', () {
      final light = AppTheme.light();
      final dark = AppTheme.dark();
      expect(light.brightness, Brightness.dark);
      expect(dark.brightness, Brightness.dark);
      expect(light.scaffoldBackgroundColor, DarkTrust.canvas);
      expect(dark.scaffoldBackgroundColor, DarkTrust.canvas);
      expect(light.colorScheme.primary, DarkTrust.accent);
      expect(dark.colorScheme.primary, DarkTrust.accent);
      expect(dark.colorScheme.error, DarkTrust.danger);
      expect(dark.colorScheme.surface, DarkTrust.canvas);
      expect(dark.colorScheme.onSurface, DarkTrust.text);
    });

    test('bubbles are surface fill with text ink, in both directions', () {
      final scheme = ColorScheme.fromSeed(seedColor: DarkTrust.accent);
      for (final b in [Brightness.light, Brightness.dark]) {
        final bubbles = ChatBubbleColors.forBrightness(b, scheme);
        expect(bubbles.outgoingBg, DarkTrust.surface);
        expect(bubbles.incomingBg, DarkTrust.surface);
        expect(bubbles.outgoingFg, DarkTrust.text);
        expect(bubbles.incomingFg, DarkTrust.text);
        expect(bubbles.replyBarColor, DarkTrust.accent);
      }
    });
  });
}
