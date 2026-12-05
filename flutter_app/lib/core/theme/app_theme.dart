import 'package:material_ui/material_ui.dart';

import '../glass/glass_tokens.dart';
import 'dark_trust.dart';
import 'editorial_tokens.dart';

/// Chat Pro design system: print identity — ink on paper, one rust accent —
/// with a capsule nav. One warm neutral ramp serves both brightnesses and the
/// accent comes from the seed, so no screen needs a colour of its own. Zero
/// blur/shader overhead.
class AppTheme {
  // ── Identity ────────────────────────────────────────────────────────────
  // The identity is print: ink on paper with a rust accent, the same four
  // values EditorialTokens already uses for the chat list. Everything Material
  // derives from `primary` — chips, buttons, text links, the dock's selected
  // pill, focus rings — follows them from here. The seed is the accent, not a
  // brand violet, so a new surface inherits the identity instead of needing a
  // patch of its own.
  static const Color ink = DarkTrust.text; // text, never pure white
  static const Color paper = DarkTrust.canvas; // canvas
  static const Color rust = DarkTrust.accent; // primary accent
  static const Color sand = DarkTrust.accent; // primary accent

  // ── Surfaces ────────────────────────────────────────────────────────────
  // Names are kept so the rest of the app keeps compiling; every value is now
  // one of the five tokens or an alpha step of one.
  static const Color whatsappBg = DarkTrust.canvas; // canvas
  static const Color panelBg = DarkTrust.surface; // bars / composer
  static const Color elevatedCard = DarkTrust.surface; // cards, bubbles
  static const Color darkHairline = DarkTrust.hairline; // 12% text
  static const Color lightHairline = DarkTrust.hairline; // 12% text

  // Secondary accents, kept for meaning rather than decoration.
  static const Color accentGreen = DarkTrust.accent; // presence
  static const Color accentBlue = DarkTrust.accent; // links
  static const Color badgeCoral = DarkTrust.danger; // danger only
  static const Color outgoingBubble = DarkTrust.surface; // own-message fill
  static const Color tickBlue = DarkTrust.accent; // read receipts
  static const Color streakOrange = DarkTrust.danger;

  static const Color primarySeed = DarkTrust.accent;
  static const Color secondaryAccent = DarkTrust.accent;

  // One identity, dark. Both entry points resolve to the same scheme so a
  // system light setting cannot bring back a second palette.
  static ThemeData light() => _buildTheme(Brightness.dark);
  static ThemeData dark() => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    // No `primary`/`secondary` overrides: fromSeed's tone mapping is what
    // makes a sand accent legible on near-black and a rust accent legible on
    // paper. Overriding primary is exactly what kept every chip, link and pill
    // violet while the rest of the app was already warm.
    final scheme = ColorScheme.fromSeed(
      seedColor: DarkTrust.accent,
      brightness: Brightness.dark,
      primary: DarkTrust.accent,
      onPrimary: DarkTrust.canvas,
      secondary: DarkTrust.accent,
      onSecondary: DarkTrust.canvas,
      surface: DarkTrust.canvas,
      onSurface: DarkTrust.text,
      onSurfaceVariant: DarkTrust.textSecondary,
      surfaceContainerLowest: DarkTrust.surface,
      surfaceContainerLow: DarkTrust.surface,
      surfaceContainer: DarkTrust.surface,
      surfaceContainerHigh: DarkTrust.surface,
      surfaceContainerHighest: DarkTrust.surface,
      error: DarkTrust.danger,
      onError: DarkTrust.canvas,
      outline: DarkTrust.hairline,
      outlineVariant: DarkTrust.hairlineSoft,
      inverseSurface: DarkTrust.text,
      onInverseSurface: DarkTrust.canvas,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      scaffoldBackgroundColor: scheme.surface,
      dividerColor: isDark ? darkHairline : lightHairline,
      splashFactory: InkSparkle.splashFactory,
    );

    final textTheme = base.textTheme.apply(
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? panelBg : scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark ? darkHairline : lightHairline,
            width: 1,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(
            color: isDark ? darkHairline : lightHairline,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          side: BorderSide(color: isDark ? darkHairline : lightHairline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primary,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.22),
        elevation: 0,
        height: 62,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? panelBg : scheme.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? elevatedCard : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      extensions: [
        ChatBubbleColors.forBrightness(brightness, scheme),
        // Drives every liquid-glass surface (bottom nav pill + message input
        // bar): refraction thickness, edge lensing and specular parameters for
        // this brightness.
        isDark ? GlassTokens.dark : GlassTokens.light,
        // Editorial chat-list layout: paper, ink, accent and hairlines.
        isDark ? EditorialTokens.dark : EditorialTokens.light,
      ],
    );
  }
}

@immutable
class ChatBubbleColors extends ThemeExtension<ChatBubbleColors> {
  const ChatBubbleColors({
    required this.outgoingBg,
    required this.outgoingFg,
    required this.incomingBg,
    required this.incomingFg,
    required this.replyBarColor,
    required this.ephemeralBadge,
  });

  final Color outgoingBg;
  final Color outgoingFg;
  final Color incomingBg;
  final Color incomingFg;
  final Color replyBarColor;
  final Color ephemeralBadge;

  factory ChatBubbleColors.forBrightness(Brightness b, ColorScheme scheme) {
    // Both bubbles share the surface token; direction is carried by the accent
    // border and glow that the bubble widget draws, not by a second fill.
    return ChatBubbleColors(
      outgoingBg: DarkTrust.surface,
      outgoingFg: DarkTrust.text,
      incomingBg: DarkTrust.surface,
      incomingFg: DarkTrust.text,
      replyBarColor: DarkTrust.accent,
      ephemeralBadge: DarkTrust.danger,
    );
  }

  @override
  ChatBubbleColors copyWith({
    Color? outgoingBg,
    Color? outgoingFg,
    Color? incomingBg,
    Color? incomingFg,
    Color? replyBarColor,
    Color? ephemeralBadge,
  }) {
    return ChatBubbleColors(
      outgoingBg: outgoingBg ?? this.outgoingBg,
      outgoingFg: outgoingFg ?? this.outgoingFg,
      incomingBg: incomingBg ?? this.incomingBg,
      incomingFg: incomingFg ?? this.incomingFg,
      replyBarColor: replyBarColor ?? this.replyBarColor,
      ephemeralBadge: ephemeralBadge ?? this.ephemeralBadge,
    );
  }

  @override
  ChatBubbleColors lerp(ThemeExtension<ChatBubbleColors>? other, double t) {
    if (other is! ChatBubbleColors) return this;
    return ChatBubbleColors(
      outgoingBg: Color.lerp(outgoingBg, other.outgoingBg, t)!,
      outgoingFg: Color.lerp(outgoingFg, other.outgoingFg, t)!,
      incomingBg: Color.lerp(incomingBg, other.incomingBg, t)!,
      incomingFg: Color.lerp(incomingFg, other.incomingFg, t)!,
      replyBarColor: Color.lerp(replyBarColor, other.replyBarColor, t)!,
      ephemeralBadge: Color.lerp(ephemeralBadge, other.ephemeralBadge, t)!,
    );
  }
}

/// Clean flat container replacing GlassCard with zero GPU blur overhead.
class FlatSurfaceCard extends StatelessWidget {
  const FlatSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
    this.color,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = color ?? theme.colorScheme.surfaceContainerLowest;
    final border = isDark ? AppTheme.darkHairline : AppTheme.lightHairline;

    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
      ),
      child: child,
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: content,
      ),
    );
  }
}
