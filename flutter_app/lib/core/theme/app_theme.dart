import 'package:material_ui/material_ui.dart';

import '../glass/glass_tokens.dart';
import 'dark_trust.dart';
import 'editorial_tokens.dart';

/// Chat Pro's theme, built from Dark Trust.
///
/// Dark Trust is the single source of truth for colour: five values, and alpha
/// steps of those values for everything else. Every named colour below is an
/// alias into it, so a screen that still says `AppTheme.accentBlue` renders in
/// the palette instead of introducing a sixth colour. New code should use
/// [DarkTrust] directly.
///
/// The identity is dark-only: both brightnesses build the same Dark Trust
/// scheme, so the app looks the same whichever system setting the phone uses.
class AppTheme {
  // Brand palette — aliases into Dark Trust.
  static const Color whatsappBg = DarkTrust.canvas; // canvas
  static const Color panelBg = DarkTrust.canvas; // app bars / composer
  static const Color elevatedCard = DarkTrust.surface; // cards, bubbles
  static const Color accentGreen = DarkTrust.accent;
  static const Color accentBlue = DarkTrust.accent;
  static const Color primaryIndigo = DarkTrust.accent;
  static const Color badgeCoral = DarkTrust.accent;
  static const Color outgoingBubble = DarkTrust.surface;
  static const Color tickBlue = DarkTrust.accent;
  static const Color streakOrange = DarkTrust.accent;

  static const Color primarySeed = DarkTrust.accent;
  static const Color secondaryAccent = DarkTrust.accent;

  /// Raised fill: the surface lifted by an alpha step of the text colour.
  static const Color raised = Color(0xFF1D2125);
  static const Color raisedHigh = Color(0xFF25292E);

  /// The accent and the bubble corners come from the customisation screen.
  /// The defaults are Dark Trust's own: the brand teal and the capsule bubble.
  static ThemeData light({
    Color accent = DarkTrust.accent,
    double bubbleRadius = 22,
    double bubbleTailRadius = 22,
  }) => _buildTheme(
    accent: accent,
    bubbleRadius: bubbleRadius,
    bubbleTailRadius: bubbleTailRadius,
  );

  static ThemeData dark({
    Color accent = DarkTrust.accent,
    double bubbleRadius = 22,
    double bubbleTailRadius = 22,
  }) => _buildTheme(
    accent: accent,
    bubbleRadius: bubbleRadius,
    bubbleTailRadius: bubbleTailRadius,
  );

  /// The one Dark Trust colour scheme.
  static const ColorScheme scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: DarkTrust.accent,
    onPrimary: DarkTrust.canvas,
    primaryContainer: DarkTrust.accentGlow,
    onPrimaryContainer: DarkTrust.text,
    secondary: DarkTrust.accent,
    onSecondary: DarkTrust.canvas,
    secondaryContainer: DarkTrust.accentGlow,
    onSecondaryContainer: DarkTrust.text,
    tertiary: DarkTrust.accent,
    onTertiary: DarkTrust.canvas,
    error: DarkTrust.danger,
    onError: DarkTrust.canvas,
    surface: DarkTrust.canvas,
    onSurface: DarkTrust.text,
    onSurfaceVariant: DarkTrust.textSecondary,
    surfaceContainerLowest: DarkTrust.surface,
    surfaceContainerLow: DarkTrust.surface,
    surfaceContainer: raised,
    surfaceContainerHigh: raised,
    surfaceContainerHighest: raisedHigh,
    outline: DarkTrust.hairline,
    outlineVariant: DarkTrust.hairlineSoft,
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: DarkTrust.text,
    onInverseSurface: DarkTrust.canvas,
    inversePrimary: DarkTrust.canvas,
    surfaceTint: Color(0x00000000),
  );

  static ThemeData _buildTheme({
    required Color accent,
    required double bubbleRadius,
    required double bubbleTailRadius,
  }) {
    // One accent drives every themed control: buttons, switches, sliders,
    // chips, selection and progress. The chosen colour is a step of the brand
    // teal, so the scheme stays inside Dark Trust.
    final scheme = AppTheme.scheme.copyWith(
      primary: accent,
      secondary: accent,
      tertiary: accent,
      primaryContainer: accent.withValues(alpha: 0.18),
      secondaryContainer: accent.withValues(alpha: 0.18),
      inversePrimary: DarkTrust.canvas,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      scaffoldBackgroundColor: DarkTrust.canvas,
      canvasColor: DarkTrust.canvas,
      dividerColor: DarkTrust.hairline,
      splashColor: accent.withValues(alpha: 0.18),
      highlightColor: DarkTrust.hairlineSoft,
      splashFactory: InkSparkle.splashFactory,
    );

    final textTheme = base.textTheme.apply(
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      bodyColor: DarkTrust.text,
      displayColor: DarkTrust.text,
    );

    return base.copyWith(
      textTheme: textTheme,
      iconTheme: const IconThemeData(color: DarkTrust.text),
      appBarTheme: AppBarTheme(
        backgroundColor: DarkTrust.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DarkTrust.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: DarkTrust.text, size: 22),
        titleTextStyle: textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: DarkTrust.text,
        ),
      ),
      cardTheme: CardThemeData(
        color: DarkTrust.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: DarkTrust.hairline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DarkTrust.surface,
        hintStyle: const TextStyle(color: DarkTrust.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: DarkTrust.hairlineSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: DarkTrust.canvas,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DarkTrust.text,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          side: const BorderSide(color: DarkTrust.hairline),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: DarkTrust.text),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: DarkTrust.canvas,
        elevation: 0,
        highlightElevation: 0,
        extendedTextStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: DarkTrust.surface,
        selectedColor: accent.withValues(alpha: 0.18),
        labelStyle: const TextStyle(color: DarkTrust.text, fontSize: 13),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: accent.withValues(alpha: 0.18),
        elevation: 0,
        height: 62,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: DarkTrust.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: DarkTrust.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: DarkTrust.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: const TextStyle(color: DarkTrust.text, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: DarkTrust.hairline),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: DarkTrust.textSecondary,
        textColor: DarkTrust.text,
      ),
      dividerTheme: const DividerThemeData(
        color: DarkTrust.hairline,
        thickness: 0.5,
        space: 0.5,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppTheme.raisedHigh,
        contentTextStyle: const TextStyle(color: DarkTrust.text),
        actionTextColor: accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : DarkTrust.textTertiary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? accent.withValues(alpha: 0.30)
              : DarkTrust.hairline,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : Colors.transparent,
        ),
        checkColor: WidgetStateProperty.all(DarkTrust.canvas),
        side: const BorderSide(color: DarkTrust.textMuted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : DarkTrust.textMuted,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: DarkTrust.hairline,
        circularTrackColor: DarkTrust.hairline,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: DarkTrust.hairline,
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: 0.18),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accent,
        unselectedLabelColor: DarkTrust.textTertiary,
        indicatorColor: accent,
        dividerColor: DarkTrust.hairline,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppTheme.raisedHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(color: DarkTrust.text, fontSize: 12),
      ),
      extensions: [
        ChatBubbleColors.darkTrust,
        // Drives every liquid-glass surface (bottom nav pill + message input
        // bar): refraction thickness, edge lensing and specular parameters for
        // this brightness.
        GlassTokens.dark,
        // Editorial chat-list layout: paper, ink, accent and hairlines. Aliases
        // into Dark Trust, so the list and Settings share the same five values.
        // The accent and the bubble corners are the user's own choice.
        EditorialTokens.dark.copyWith(
          accent: accent,
          bubbleRadius: bubbleRadius,
          bubbleTailRadius: bubbleTailRadius,
        ),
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

  /// Dark Trust bubbles: surface fill, accent-tinted edge for what the user
  /// sent, text colour for both directions.
  static const ChatBubbleColors darkTrust = ChatBubbleColors(
    outgoingBg: DarkTrust.surface,
    outgoingFg: DarkTrust.text,
    incomingBg: DarkTrust.surface,
    incomingFg: DarkTrust.text,
    replyBarColor: DarkTrust.accent,
    ephemeralBadge: DarkTrust.danger,
  );

  factory ChatBubbleColors.forBrightness(Brightness b, ColorScheme scheme) =>
      darkTrust;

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

/// Rounded flat card: surface fill, hairline edge, 18 radius. Kept for the
/// screens that still call it; it now draws in Dark Trust.
class FlatSurfaceCard extends StatelessWidget {
  const FlatSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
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
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? DarkTrust.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: DarkTrust.hairline, width: 1),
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
