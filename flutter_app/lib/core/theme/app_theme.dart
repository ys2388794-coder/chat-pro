import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// High-performance Material 3 Flat Adaptive Theme (60/120fps on 32/64-bit devices).
/// Replaces Liquid Glass completely: zero BackdropFilter, zero expensive shaders.
class AppTheme {
  static const Color primarySeed = Color(0xFF5B4BDB);
  static const Color secondaryAccent = Color(0xFF00A884);
  static const Color streakOrange = Color(0xFFFF6D00);

  static ThemeData light() => _buildTheme(Brightness.light);
  static ThemeData dark() => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: brightness,
      surface: isDark ? const Color(0xFF0E1117) : const Color(0xFFF7F8FA),
      surfaceContainerLowest: isDark ? const Color(0xFF090B0F) : const Color(0xFFFFFFFF),
      surfaceContainerLow: isDark ? const Color(0xFF151922) : const Color(0xFFF0F2F5),
      surfaceContainer: isDark ? const Color(0xFF1C212E) : const Color(0xFFE8ECF2),
      surfaceContainerHigh: isDark ? const Color(0xFF242B3B) : const Color(0xFFDFE4EC),
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      dividerColor: isDark ? const Color(0xFF262D3D) : const Color(0xFFE0E4EB),
      splashFactory: InkSparkle.splashFactory,
    );

    final textTheme = base.textTheme.apply(
      fontFamily: GoogleFonts.inter().fontFamily,
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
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
            color: isDark ? const Color(0xFF262D3D) : const Color(0xFFE2E6EE),
            width: 1,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFF262D3D) : const Color(0xFFE2E6EE),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: BorderSide(color: isDark ? const Color(0xFF2F374A) : const Color(0xFFD0D6E2)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      extensions: [
        ChatBubbleColors.forBrightness(brightness, scheme),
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
      outgoingBg: isDark ? const Color(0xFF4B3EC4) : const Color(0xFF5B4BDB),
      outgoingFg: Colors.white,
      incomingBg: isDark ? const Color(0xFF1C212E) : const Color(0xFFFFFFFF),
      incomingFg: scheme.onSurface,
      replyBarColor: isDark ? const Color(0xFF00C49A) : const Color(0xFF00A884),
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
    final border = isDark ? const Color(0xFF262D3D) : const Color(0xFFE2E6EE);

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
