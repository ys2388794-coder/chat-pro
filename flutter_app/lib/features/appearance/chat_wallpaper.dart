import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/dark_trust.dart';

/// What a conversation draws behind its messages.
///
/// Either one of the curated surfaces the app paints itself, or a photo from
/// the user's own gallery. The curated ones are drawn from Dark Trust values at
/// low alpha, so a wallpaper never introduces a colour the palette does not
/// already have.
class WallpaperSpec {
  const WallpaperSpec._(this.id, this.photoPath);

  const WallpaperSpec.curated(String id) : this._(id, null);

  const WallpaperSpec.photo(String path) : this._(photoId, path);

  static const String canvasId = 'canvas';
  static const String dotsId = 'dots';
  static const String glowId = 'glow';
  static const String wavesId = 'waves';
  static const String gridId = 'grid';
  static const String photoId = 'photo';

  /// The curated surfaces, in the order the picker shows them.
  static const List<String> curatedIds = [
    canvasId,
    dotsId,
    glowId,
    wavesId,
    gridId,
  ];

  final String id;
  final String? photoPath;

  bool get isPhoto => id == photoId && (photoPath?.isNotEmpty ?? false);

  /// The stored form: `glow`, or `photo:/path/to/photo.jpg`.
  String encode() => isPhoto ? '$photoId:$photoPath' : id;

  static WallpaperSpec parse(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return const WallpaperSpec.curated(canvasId);
    if (value.startsWith('$photoId:')) {
      final path = value.substring(photoId.length + 1);
      if (path.isNotEmpty) return WallpaperSpec.photo(path);
      return const WallpaperSpec.curated(canvasId);
    }
    if (!curatedIds.contains(value)) return const WallpaperSpec.curated(canvasId);
    return WallpaperSpec.curated(value);
  }

  String label(bool arabic) => switch (id) {
    dotsId => arabic ? 'نقاط' : 'Dots',
    glowId => arabic ? 'وهج' : 'Glow',
    wavesId => arabic ? 'موجات' : 'Waves',
    gridId => arabic ? 'شبكة' : 'Grid',
    photoId => arabic ? 'صورتك' : 'Your photo',
    _ => arabic ? 'سادة' : 'Plain',
  };
}

/// Paints the wallpaper, and puts [child] (the thread) on top of it.
class ChatWallpaperView extends StatelessWidget {
  const ChatWallpaperView({super.key, required this.spec, this.child});

  final WallpaperSpec spec;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final paint = _WallpaperPaint(spec: spec);
    final content = child;
    if (content == null) return paint;
    return Stack(fit: StackFit.expand, children: [paint, content]);
  }
}

/// A small square of a wallpaper, for the picker.
class WallpaperSwatch extends StatelessWidget {
  const WallpaperSwatch({
    super.key,
    required this.spec,
    this.size = 64,
    this.radius = 16,
  });

  final WallpaperSpec spec;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: _WallpaperPaint(spec: spec, photoFit: BoxFit.cover),
      ),
    );
  }
}

class _WallpaperPaint extends StatelessWidget {
  const _WallpaperPaint({required this.spec, this.photoFit = BoxFit.cover});

  final WallpaperSpec spec;
  final BoxFit photoFit;

  @override
  Widget build(BuildContext context) {
    if (spec.isPhoto) {
      final file = File(spec.photoPath!);
      if (!file.existsSync()) return const ColoredBox(color: DarkTrust.canvas);
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            file,
            fit: photoFit,
            // A photo is not a Dark Trust value: it is dimmed until the thread
            // on top of it reads exactly as it does on the plain canvas.
            color: const Color(0x99000000),
            colorBlendMode: BlendMode.srcOver,
            errorBuilder: (_, _, _) =>
                const ColoredBox(color: DarkTrust.canvas),
          ),
        ],
      );
    }
    final painter = switch (spec.id) {
      WallpaperSpec.dotsId => _DotsPainter(),
      WallpaperSpec.glowId => _GlowPainter(),
      WallpaperSpec.wavesId => _WavesPainter(),
      WallpaperSpec.gridId => _GridPainter(),
      _ => null,
    };
    if (painter == null) return const ColoredBox(color: DarkTrust.canvas);
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: DarkTrust.canvas),
        CustomPaint(painter: painter),
      ],
    );
  }
}

class _DotsPainter extends CustomPainter {
  static final Paint _dot = Paint()
    ..color = DarkTrust.text.withValues(alpha: 0.06);

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 26.0;
    for (var y = gap / 2; y < size.height; y += gap) {
      for (var x = gap / 2; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.4, _dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final accent = Paint()
      ..shader = RadialGradient(
        colors: [
          DarkTrust.accent.withValues(alpha: 0.16),
          DarkTrust.accent.withValues(alpha: 0),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.78, size.height * 0.86),
          radius: size.longestSide * 0.62,
        ),
      );
    canvas.drawRect(Offset.zero & size, accent);

    final lift = Paint()
      ..shader = RadialGradient(
        colors: [
          DarkTrust.text.withValues(alpha: 0.05),
          DarkTrust.text.withValues(alpha: 0),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.1, size.height * 0.08),
          radius: size.longestSide * 0.5,
        ),
      );
    canvas.drawRect(Offset.zero & size, lift);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WavesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = DarkTrust.accent.withValues(alpha: 0.10);
    for (var i = 0; i < 3; i++) {
      final path = Path();
      final base = size.height * (0.32 + i * 0.22);
      final amplitude = 26.0 + i * 10;
      path.moveTo(-20, base);
      path.cubicTo(
        size.width * 0.25,
        base - amplitude,
        size.width * 0.65,
        base + amplitude,
        size.width + 20,
        base - amplitude / 2,
      );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GridPainter extends CustomPainter {
  static final Paint _line = Paint()
    ..strokeWidth = 0.6
    ..color = DarkTrust.text.withValues(alpha: 0.05);

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 30.0;
    for (var x = 0.0; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), _line);
    }
    for (var y = 0.0; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), _line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
