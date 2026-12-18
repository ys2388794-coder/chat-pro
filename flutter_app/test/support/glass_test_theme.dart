import 'package:chat_pro/core/glass/glass_tokens.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Deterministic theme for tests and the render harness.
///
/// It mirrors [AppTheme]'s colours and registers the real [GlassTokens]
/// extension (the tokens are what the glass renders with), but it does not go
/// through `AppTheme.light()`/`dark()`, which build their text theme with
/// `GoogleFonts.inter()` and therefore need network access on first use —
/// unavailable in CI. `test/glass_tier_test.dart` separately asserts that the
/// real [AppTheme] registers the same tokens.
ThemeData glassTestTheme([Brightness brightness = Brightness.light]) {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppTheme.primarySeed,
    brightness: brightness,
    primary: AppTheme.primaryIndigo,
    secondary: AppTheme.accentGreen,
    surface: brightness == Brightness.dark
        ? AppTheme.whatsappBg
        : const Color(0xFFF0F2F5),
    surfaceContainerLowest: brightness == Brightness.dark
        ? AppTheme.panelBg
        : const Color(0xFFFFFFFF),
    surfaceContainerLow: brightness == Brightness.dark
        ? AppTheme.elevatedCard
        : const Color(0xFFE9EDEF),
    surfaceContainerHigh: brightness == Brightness.dark
        ? const Color(0xFF27343C)
        : const Color(0xFFD2D9E2),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    extensions: <ThemeExtension<dynamic>>[
      brightness == Brightness.dark ? GlassTokens.dark : GlassTokens.light,
      brightness == Brightness.dark
          ? EditorialTokens.dark
          : EditorialTokens.light,
    ],
  );
}
