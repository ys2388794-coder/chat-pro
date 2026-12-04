import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'glass_tokens.dart';

/// Pre-rendered glass textures for the lowest tier.
///
/// Each texture is baked once per (size, radius, theme) by running the same
/// refraction shader over a synthetic, high-contrast backdrop, so edge lensing,
/// interior magnification and specular highlights are already *in the image* —
/// this is still real refraction, just computed once instead of every frame.
///
/// If the shader cannot load at all (no fragment-program support), a hand-drawn
/// bake with the same optical cues (refracting edge band, offset inner
/// highlights, specular arcs) is used. There is no blur and no flat tint
/// anywhere in this path.
class StaticGlassCache {
  StaticGlassCache._();
  static final StaticGlassCache instance = StaticGlassCache._();

  final Map<String, Future<ui.Image>> _cache = {};

  Future<ui.Image> textureFor({
    required ui.FragmentProgram? program,
    required Size size,
    required double radius,
    required GlassTokens tokens,
    required Brightness brightness,
    required double devicePixelRatio,
  }) {
    final key = '${size.width.round()}x${size.height.round()}'
        '@${radius.round()}/${tokens.hashCode}/${brightness.name}/'
        '${devicePixelRatio.toStringAsFixed(2)}';
    return _cache.putIfAbsent(
      key,
      () => _bake(program, size, radius, tokens, brightness, devicePixelRatio),
    );
  }

  void clear() => _cache.clear();

  Future<ui.Image> _syntheticBackdrop(Size size, Brightness b) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final dark = b == Brightness.dark;
    final rect = Offset.zero & size;
    c.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          dark
              ? const [Color(0xFF1B1F3B), Color(0xFF3A2A5C), Color(0xFF0F3B4C)]
              : const [Color(0xFFBFD7FF), Color(0xFFE7D4FF), Color(0xFFBFEFE6)],
          const [0.0, 0.5, 1.0],
        ),
    );
    final line = Paint()
      ..color = (dark ? Colors.white : Colors.black).withValues(alpha: 0.10)
      ..strokeWidth = 2;
    for (double x = -size.height; x < size.width; x += 14) {
      c.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
    }
    final dot = Paint()
      ..color = (dark ? const Color(0xFF7C9CFF) : const Color(0xFF5B7CFF))
          .withValues(alpha: 0.35);
    final rnd = math.Random(7);
    for (var i = 0; i < 18; i++) {
      c.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        6 + rnd.nextDouble() * 14,
        dot,
      );
    }
    return rec.endRecording().toImage(size.width.ceil(), size.height.ceil());
  }

  Future<ui.Image> _bake(
    ui.FragmentProgram? program,
    Size size,
    double radius,
    GlassTokens t,
    Brightness b,
    double dpr,
  ) async {
    final w = math.max(1, (size.width * dpr).ceil());
    final h = math.max(1, (size.height * dpr).ceil());
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(dpr);
    if (program != null) {
      const pad = 40.0;
      final backdropSize = Size(size.width + pad * 2, size.height + pad * 2);
      final backdrop = await _syntheticBackdrop(backdropSize, b);
      final s = program.fragmentShader();
      // Same uniform order as LiquidGlassShader.writeUniforms() *without* the
      // three Android/Impeller guards, which the bake pins to their defaults.
      var i = 0;
      void f(double v) => s.setFloat(i++, v);
      f(size.width);
      f(size.height);
      f(pad);
      f(pad);
      f(backdropSize.width);
      f(backdropSize.height);
      f(radius);
      f(t.thickness);
      f(t.lensing);
      f(t.magnify);
      f(t.specular);
      f(t.shininess);
      f(t.dispersion);
      final l = t.lightDirection / t.lightDirection.distance;
      f(l.dx);
      f(l.dy);
      f(t.tint.r / 255);
      f(t.tint.g / 255);
      f(t.tint.b / 255);
      f(t.tint.a / 255);
      f(t.rim.r / 255);
      f(t.rim.g / 255);
      f(t.rim.b / 255);
      f(t.rim.a / 255);
      f(1.0); // uCoordScale
      f(0.0); // uSmooth
      f(0.25); // uEdgeContrast
      s.setImageSampler(0, backdrop);
      final rect = Offset.zero & size;
      c.saveLayer(rect, Paint());
      c.drawRect(rect, Paint()..shader = s);
      // Keep the refracting edge band strong and let the interior stay mostly
      // transparent, so live content still shows through the static glass.
      c.saveLayer(rect, Paint()..blendMode = BlendMode.dstIn);
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      c.drawRRect(rr, Paint()..color = const Color(0x2EFFFFFF));
      const steps = 10;
      for (var k = 0; k < steps; k++) {
        final a = 0.95 * (1 - k / steps);
        c.drawRRect(
          rr.deflate(t.thickness * k / steps + 0.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = t.thickness / steps + 0.8
            ..color = const Color(0xFFFFFFFF).withValues(alpha: a),
        );
      }
      c.restore();
      c.restore();
      s.dispose();
      backdrop.dispose();
    } else {
      _drawHandBake(c, size, radius, t);
    }
    return rec.endRecording().toImage(w, h);
  }

  void _drawHandBake(Canvas c, Size size, double radius, GlassTokens t) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    c.save();
    c.clipRRect(rr);
    // Edge band that darkens and shifts, the way a thick lens bends the scene.
    final band = t.thickness;
    final inner = rr.deflate(band * 0.5);
    c.drawDRRect(
      rr,
      inner,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [
            t.tint.withValues(alpha: 0.35),
            t.rim.withValues(alpha: 0.10),
          ],
        ),
    );
    final spec = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [
          t.rim.withValues(alpha: 0.95),
          t.rim.withValues(alpha: 0.0),
          t.rim.withValues(alpha: 0.55),
        ],
        const [0.0, 0.5, 1.0],
      );
    c.drawRRect(rr.deflate(1.2), spec);
    c.drawRRect(
      rr.deflate(band * 0.45),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = t.rim.withValues(alpha: 0.35),
    );
    c.restore();
  }
}
