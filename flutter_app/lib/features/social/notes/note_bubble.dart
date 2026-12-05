import 'package:material_ui/material_ui.dart';

import 'note_style.dart';

/// A note bubble: the clipped silhouette, filled with a [NoteBubbleStyle]. The
/// tray, the composer, the style editor and the note sheet all draw through
/// this, so a style looks the same everywhere.
///
/// The fill is opaque on purpose. The bubble is stacked above the avatar and
/// overlaps its ring by design; an opaque fill is what keeps that overlap from
/// depending on how long the text is.
class NoteBubbleShell extends StatelessWidget {
  const NoteBubbleShell({
    super.key,
    required this.style,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(10, 7, 10, 16),
  });

  final NoteBubbleStyle style;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final clipper = NoteBubbleClipper(rtl: rtl);
    return CustomPaint(
      painter: NoteBubbleSurfacePainter(
        clipper: clipper,
        fill: style.fill,
        stroke: style.border,
        shadowAlpha: 0.35,
      ),
      child: ClipPath(
        clipper: clipper,
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(color: style.fill, gradient: style.gradient),
          child: child,
        ),
      ),
    );
  }
}

class NoteBubbleClipper extends CustomClipper<Path> {
  const NoteBubbleClipper({required this.rtl});

  final bool rtl;

  static const double radius = 18;
  static const double tailHeight = 12;
  static const double tailWidth = 18;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height - tailHeight;
    final r = radius;
    final base = rtl ? w - 12 : 12.0;
    final tip = rtl ? w - 22 : 22.0;
    final farBase = rtl ? base - tailWidth : base + tailWidth;

    return Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(farBase, h)
      ..cubicTo(
        rtl ? farBase + tailWidth * 0.25 : farBase - tailWidth * 0.25,
        h + tailHeight * 0.6,
        tip,
        h + tailHeight * 0.5,
        tip,
        h + tailHeight,
      )
      ..cubicTo(tip, h + tailHeight * 0.3, base, h + tailHeight * 0.2, base, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
  }

  @override
  bool shouldReclip(NoteBubbleClipper old) => old.rtl != rtl;
}

/// Fills, shadows and strokes the single note-bubble path, so the edge and the
/// shadow survive the clip. The tail height is part of the body padding, so no
/// text sits under the tail.
class NoteBubbleSurfacePainter extends CustomPainter {
  const NoteBubbleSurfacePainter({
    required this.clipper,
    required this.fill,
    required this.stroke,
    required this.shadowAlpha,
  });

  final NoteBubbleClipper clipper;
  final Color fill;
  final Color stroke;
  final double shadowAlpha;

  @override
  void paint(Canvas canvas, Size size) {
    final path = clipper.getClip(size);
    canvas.drawShadow(path, Colors.black.withValues(alpha: shadowAlpha), 3, false);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = stroke,
    );
  }

  @override
  bool shouldRepaint(NoteBubbleSurfacePainter old) =>
      old.fill != fill || old.stroke != stroke || old.shadowAlpha != shadowAlpha;
}
