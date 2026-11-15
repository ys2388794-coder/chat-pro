import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// "Liquid Glass" design system: translucent blurred surfaces over adaptive gradients.
class LiquidGlassTheme {
  static const _seed = Color(0xFF7C5CFF);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: b);
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b);
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      textTheme: GoogleFonts.interTextTheme(base.textTheme),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0),
      extensions: [GlassColors.forBrightness(b)],
    );
  }
}

@immutable
class GlassColors extends ThemeExtension<GlassColors> {
  const GlassColors({required this.fill, required this.border, required this.gradient});
  final Color fill;
  final Color border;
  final List<Color> gradient;

  factory GlassColors.forBrightness(Brightness b) => b == Brightness.dark
      ? GlassColors(
          fill: Colors.white.withValues(alpha: 0.08),
          border: Colors.white.withValues(alpha: 0.18),
          gradient: const [Color(0xFF0F0C29), Color(0xFF302B63), Color(0xFF24243E)])
      : GlassColors(
          fill: Colors.white.withValues(alpha: 0.55),
          border: Colors.white.withValues(alpha: 0.8),
          gradient: const [Color(0xFFE0C3FC), Color(0xFF8EC5FC), Color(0xFFFBD3E9)]);

  @override
  GlassColors copyWith({Color? fill, Color? border, List<Color>? gradient}) =>
      GlassColors(fill: fill ?? this.fill, border: border ?? this.border, gradient: gradient ?? this.gradient);

  @override
  GlassColors lerp(ThemeExtension<GlassColors>? other, double t) => this;
}

/// Full-screen adaptive gradient background.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = Theme.of(context).extension<GlassColors>()!;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g.gradient),
      ),
      child: child,
    );
  }
}

/// Blurred translucent card.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 24});
  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final g = Theme.of(context).extension<GlassColors>()!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: g.fill,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: g.border, width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}
