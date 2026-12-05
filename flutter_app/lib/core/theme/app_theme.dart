import 'package:material_ui/material_ui.dart';

import '../glass/glass_tokens.dart';
import 'dark_trust.dart';
import 'dark_trust_type.dart';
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

  /// Pressed, hovered and focused wash for every interactive Material control.
  static final WidgetStateProperty<Color?> _wash = WidgetStateProperty.resolveWith((s) {
    if (s.contains(WidgetState.pressed)) return DarkTrust.accentGlow;
    if (s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)) return DarkTrust.hairlineSoft;
    return null;
  });

  static final WidgetStateProperty<BorderSide?> _focusRing = WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.focused) ? const BorderSide(color: DarkTrust.accent, width: 2) : null,
  );

  /// The Dark Trust scale ([DarkTrustType]) applied to Material's slots, with
  /// every weight capped at w500: that is the heaviest face the app bundles, so
  /// anything above it is a synthesised fake bold.
  static TextTheme _scale(TextTheme t) {
    TextStyle? cap(TextStyle? s, {double? size, double? height}) {
      if (s == null) return null;
      final w = s.fontWeight;
      return s.copyWith(
        fontSize: size,
        height: height,
        fontWeight: (w != null && w.value > 500) ? FontWeight.w500 : w,
      );
    }

    return t.copyWith(
      displayLarge: cap(t.displayLarge),
      displayMedium: cap(t.displayMedium),
      displaySmall: cap(t.displaySmall, size: DarkTrustType.displaySize, height: 1.15),
      headlineLarge: cap(t.headlineLarge),
      headlineMedium: cap(t.headlineMedium),
      headlineSmall: cap(t.headlineSmall),
      titleLarge: cap(t.titleLarge, size: DarkTrustType.titleSize, height: 1.25),
      titleMedium: cap(t.titleMedium, size: DarkTrustType.bodySize, height: 1.4),
      titleSmall: cap(t.titleSmall, size: DarkTrustType.secondarySize, height: 1.4),
      bodyLarge: cap(t.bodyLarge, size: DarkTrustType.bodySize, height: 1.4),
      bodyMedium: cap(t.bodyMedium, size: DarkTrustType.secondarySize, height: 1.4),
      bodySmall: cap(t.bodySmall, size: DarkTrustType.captionSize, height: 1.3),
      labelLarge: cap(t.labelLarge, size: DarkTrustType.secondarySize, height: 1.3),
      labelMedium: cap(t.labelMedium, size: DarkTrustType.captionSize, height: 1.3),
      labelSmall: cap(t.labelSmall, size: DarkTrustType.captionSize, height: 1.3),
    );
  }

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
      splashFactory: InkRipple.splashFactory,
      splashColor: DarkTrust.accentGlow,
      highlightColor: DarkTrust.hairlineSoft,
      hoverColor: DarkTrust.hairlineSoft,
      focusColor: DarkTrust.hairline,
      disabledColor: DarkTrust.textMuted,
    );

    final applied = base.textTheme.apply(
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final textTheme = _scale(applied);

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? panelBg : scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w500,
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
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: DarkTrust.hairlineSoft),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: DarkTrust.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: DarkTrust.danger, width: 2),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget)),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? DarkTrust.textMuted : DarkTrust.text,
          ),
          overlayColor: _wash,
          side: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? const BorderSide(color: DarkTrust.accent, width: 2) : null,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget)),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? DarkTrust.textMuted : DarkTrust.accent,
          ),
          overlayColor: _wash,
          side: _focusRing,
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) {
            return s.contains(WidgetState.selected) ? DarkTrust.accentGlow : DarkTrust.hairlineSoft;
          }
          return s.contains(WidgetState.selected) ? DarkTrust.accent : DarkTrust.hairline;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.focused)
              ? DarkTrust.accent
              : s.contains(WidgetState.selected)
                  ? const Color(0x00000000)
                  : DarkTrust.hairline,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? DarkTrust.textMuted
              : s.contains(WidgetState.selected)
                  ? DarkTrust.canvas
                  : DarkTrust.textSecondary,
        ),
        overlayColor: _wash,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? DarkTrust.hairlineSoft
              : s.contains(WidgetState.selected)
                  ? DarkTrust.accent
                  : null,
        ),
        checkColor: const WidgetStatePropertyAll(DarkTrust.canvas),
        side: const BorderSide(color: DarkTrust.hairline, width: 1.5),
        overlayColor: _wash,
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? DarkTrust.textMuted
              : s.contains(WidgetState.selected)
                  ? DarkTrust.accent
                  : DarkTrust.textTertiary,
        ),
        overlayColor: _wash,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: DarkTrust.accent,
        circularTrackColor: DarkTrust.hairlineSoft,
        linearTrackColor: DarkTrust.hairlineSoft,
        strokeCap: StrokeCap.round,
      ),
      dividerTheme: const DividerThemeData(color: DarkTrust.hairlineSoft, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DarkTrust.surface,
        contentTextStyle: textTheme.bodyMedium,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: DarkTrust.hairline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
          disabledBackgroundColor: DarkTrust.hairlineSoft,
          disabledForegroundColor: DarkTrust.textMuted,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
          side: BorderSide(color: isDark ? darkHairline : lightHairline),
        ).copyWith(overlayColor: _wash),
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
