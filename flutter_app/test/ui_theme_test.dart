import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('brand palette consistency', () {
    test('light outgoing bubble follows the indigo brand (not WhatsApp green)', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: AppTheme.primaryIndigo,
        brightness: Brightness.light,
      );
      final bubbles = ChatBubbleColors.forBrightness(Brightness.light, scheme);
      expect(bubbles.outgoingBg, AppTheme.primaryIndigo);
      expect(bubbles.outgoingFg, Colors.white);
    });

    test('dark outgoing bubble keeps the deep indigo tint', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: AppTheme.primaryIndigo,
        brightness: Brightness.dark,
      );
      final bubbles = ChatBubbleColors.forBrightness(Brightness.dark, scheme);
      expect(bubbles.outgoingBg, AppTheme.outgoingBubble);
      expect(bubbles.outgoingFg, Colors.white);
    });

    test('brand constants stay pinned to the owner palette', () {
      expect(AppTheme.primaryIndigo, const Color(0xFF5B4BDB));
      expect(AppTheme.accentGreen, const Color(0xFF00C2A8));
      expect(AppTheme.badgeCoral, const Color(0xFFFF6B5E));
    });
  });
}
