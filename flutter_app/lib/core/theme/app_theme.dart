import 'package:material_ui/material_ui.dart';

import '../glass/glass_tokens.dart';
import 'editorial_tokens.dart';

/// Chat Pro bespoke design system — handcrafted dark-first theme blending
/// WhatsApp (#0B141A canvas), Telegram (#3390EC accents, capsule nav) and
/// Instagram/Facebook profile patterns. Zero blur/shader overhead.
class AppTheme {
  // Brand palette
  static const Color whatsappBg = Color(0xFF0B141A); // deep slate canvas
  static const Color panelBg = Color(0xFF0F1418); // app bars / composer
  static const Color elevatedCard = Color(0xFF161E24); // cards, bubbles (incoming)
  static const Color accentGreen = Color(0xFF00C2A8); // electric teal
  static const Color accentBlue = Color(0xFF3390EC); // Telegram blue
  static const Color primaryIndigo = Color(0xFF5B4BDB); // deep indigo/violet
  static const Color badgeCoral = Color(0xFFFF6B5E); // warm coral badges
  static const Color outgoingBubble = Color(0xFF3D348B); // indigo sender tint
  static const Color tickBlue = Color(0xFF53BDEB); // read receipts
  static const Color streakOrange = Color(0xFFFF6D00);

  static const Color primarySeed = primaryIndigo;
  static const Color secondaryAccent = accentGreen;

  static ThemeData light() => _buildTheme(Brightness.light);
  static ThemeData dark() => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: brightness,
      primary: primaryIndigo,
      secondary: accentGreen,
      surface: isDark ? whatsappBg : const Color(0xFFF0F2F5),
      surfaceContainerLowest: isDark ? panelBg : const Color(0xFFFFFFFF),
      surfaceContainerLow: isDark ? elevatedCard : const Color(0xFFE9EDEF),
      surfaceContainer: isDark ? const Color(0xFF1F2A31) : const Color(0xFFDFE4EA),
      surfaceContainerHigh: isDark ? const Color(0xFF27343C) : const Color(0xFFD2D9E2),
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoSansArabic'],
      scaffoldBackgroundColor: scheme.surface,
      dividerColor: isDark ? const Color(0xFF222D34) : const Color(0xFFE0E4EB),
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
            color: isDark ? const Color(0xFF222D34) : const Color(0xFFE2E6EE),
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
            color: isDark ? const Color(0xFF222D34) : const Color(0xFFE2E6EE),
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
          side: BorderSide(color: isDark ? const Color(0xFF2A383F) : const Color(0xFFD0D6E2)),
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
    final isDark = b == Brightness.dark;
    return ChatBubbleColors(
      outgoingBg: isDark ? AppTheme.outgoingBubble : AppTheme.primaryIndigo,
      outgoingFg: Colors.white,
      incomingBg: isDark ? AppTheme.elevatedCard : const Color(0xFFFFFFFF),
      incomingFg: scheme.onSurface,
      replyBarColor: AppTheme.accentGreen,
      ephemeralBadge: const Color(0xFFE53935),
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
    final border = isDark ? const Color(0xFF222D34) : const Color(0xFFE2E6EE);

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
