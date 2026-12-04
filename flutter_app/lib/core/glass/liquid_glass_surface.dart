import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glass_backdrop.dart';
import 'glass_tier.dart';
import 'glass_tokens.dart';
import 'static_glass_cache.dart';

/// Writes the uniform block of `shaders/liquid_glass.frag`.
///
/// Kept in one place so the live surface and the static bake cannot drift: the
/// order here *is* the uniform order of the shader.
class LiquidGlassShader {
  const LiquidGlassShader._();

  /// Floats written for the reference uniform block:
  /// uSize/uOrigin/uBackdropSize (2+2+2), uRadius..uDispersion (7 scalars),
  /// uLight (2), uTint (4), uRim (4) = 23.
  static const int baseUniformCount = 23;

  /// Plus the three integration guards: uCoordScale, uSmooth, uEdgeContrast.
  static const int guardUniformCount = 3;

  /// Total floats per draw call.
  static const int uniformCount = baseUniformCount + guardUniformCount;

  static void writeUniforms(
    ui.FragmentShader shader, {
    required Size size,
    required Offset origin,
    required Size backdrop,
    required double radius,
    required GlassTokens tokens,
    required bool dispersion,
    double coordScale = 1.0,
    double smooth = 0.0,
    double edgeContrast = 0.25,
  }) {
    final lightDistance = tokens.lightDirection.distance;
    final l = lightDistance == 0
        ? const Offset(-0.6, -0.8)
        : tokens.lightDirection / lightDistance;
    var i = 0;
    void f(double v) => shader.setFloat(i++, v);
    f(size.width);
    f(size.height);
    f(origin.dx);
    f(origin.dy);
    f(backdrop.width);
    f(backdrop.height);
    f(radius);
    f(tokens.thickness);
    f(tokens.lensing);
    f(tokens.magnify);
    f(tokens.specular);
    f(tokens.shininess);
    f(dispersion ? tokens.dispersion : 0);
    f(l.dx);
    f(l.dy);
    f(tokens.tint.r / 255);
    f(tokens.tint.g / 255);
    f(tokens.tint.b / 255);
    f(tokens.tint.a / 255);
    f(tokens.rim.r / 255);
    f(tokens.rim.g / 255);
    f(tokens.rim.b / 255);
    f(tokens.rim.a / 255);
    f(coordScale);
    f(smooth);
    f(edgeContrast);
    assert(i == uniformCount, 'liquid_glass.frag expects 26 floats');
  }
}

/// Reusable liquid-glass surface for Chat Pro.
///
/// * **full / reduced tier** — the refraction shader samples the captured
///   backdrop: edge pixels bend along the shape normal (lensing), the interior
///   is magnified, and specular highlights follow the shape's edge normals.
/// * **staticTexture tier** — a pre-rendered glass texture (see
///   [StaticGlassCache]); still refracting, just baked.
/// * **"Reduce visual effects"** — flat Material 3 surface, no glass at all.
///
/// [thickness], [lensing], [specular] and the optional extras override the
/// shared [GlassTokens] for this surface only; when they are null the surface
/// is driven entirely by the light/dark theme tokens.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    this.child,
    this.borderRadius = 24,
    this.thickness,
    this.lensing,
    this.specular,
    this.magnify,
    this.shininess,
    this.layer = GlassLayer.composite,
    this.padding,
    this.width,
    this.height,
  });

  final Widget? child;
  final double borderRadius;

  /// Refraction thickness: width of the lensing edge band in logical px.
  final double? thickness;

  /// Edge lensing strength.
  final double? lensing;

  /// Specular highlight intensity.
  final double? specular;
  final double? magnify;
  final double? shininess;
  final GlassLayer layer;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final base = GlassTokens.of(context);
    final tokens = base.copyWith(
      thickness: thickness,
      lensing: lensing,
      specular: specular,
      magnify: magnify,
      shininess: shininess,
    );
    final data = GlassBackdropScope.maybeOf(context);
    final content = padding == null ? child : Padding(padding: padding!, child: child);
    // AlignmentDirectional in the glass stack needs a Directionality ancestor;
    // assert it in debug so a mis-mounted surface fails loudly instead of
    // silently painting at the wrong edge in RTL.
    if (data != null && !data.controller.reduceEffects) {
      debugCheckHasDirectionality(context);
    }

    Widget body;
    if (data == null || data.controller.reduceEffects) {
      // No glass host above us, or the user asked for flat Material 3.
      body = _FlatSurface(radius: borderRadius, tokens: base, child: content);
    } else {
      final tier = data.controller.tier;
      final glass = tier == GlassTier.staticTexture
          ? _StaticGlass(data: data, tokens: tokens, radius: borderRadius)
          : _LiveGlass(
              data: data,
              tokens: tokens,
              radius: borderRadius,
              layer: layer,
              tier: tier,
            );
      body = Stack(
        alignment: AlignmentDirectional.center,
        children: [
          Positioned.fill(child: IgnorePointer(child: glass)),
          if (content != null) content,
        ],
      );
    }
    if (width != null || height != null) {
      body = SizedBox(width: width, height: height, child: body);
    }
    return body;
  }
}

class _FlatSurface extends StatelessWidget {
  const _FlatSurface({required this.radius, required this.tokens, this.child});

  final double radius;
  final GlassTokens tokens;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: tokens.flatSurface,
      surfaceTintColor: scheme.surfaceTint,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: tokens.flatOutline.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child ?? const SizedBox.shrink(),
    );
  }
}

class _StaticGlass extends StatefulWidget {
  const _StaticGlass({required this.data, required this.tokens, required this.radius});

  final GlassBackdropData data;
  final GlassTokens tokens;
  final double radius;

  @override
  State<_StaticGlass> createState() => _StaticGlassState();
}

class _StaticGlassState extends State<_StaticGlass> {
  ui.Image? _image;
  String _key = '';

  void _ensure(Size size, double dpr, Brightness b) {
    if (size.isEmpty) return;
    // Wait for the program (or for the definite failure flag) so we never bake
    // the fallback texture and then replace it a frame later.
    if (widget.data.program == null && !widget.data.shaderFailed) return;
    final key = '${size.width.round()}x${size.height.round()}/'
        '${widget.radius}/${widget.tokens.hashCode}/${b.name}/$dpr';
    if (key == _key) return;
    _key = key;
    StaticGlassCache.instance
        .textureFor(
          program: widget.data.program,
          size: size,
          radius: widget.radius,
          tokens: widget.tokens,
          brightness: b,
          devicePixelRatio: dpr,
        )
        .then((img) {
      if (mounted && _key == key) setState(() => _image = img);
    });
  }

  @override
  void didUpdateWidget(_StaticGlass old) {
    super.didUpdateWidget(old);
    if (old.data.program != widget.data.program) _key = '';
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final b = Theme.of(context).brightness;
    return LayoutBuilder(builder: (context, c) {
      _ensure(c.biggest, dpr, b);
      return CustomPaint(painter: _StaticPainter(_image));
    });
  }
}

class _StaticPainter extends CustomPainter {
  _StaticPainter(this.image);

  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img == null) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_StaticPainter old) => old.image != image;
}

class _LiveGlass extends LeafRenderObjectWidget {
  const _LiveGlass({
    required this.data,
    required this.tokens,
    required this.radius,
    required this.layer,
    required this.tier,
  });

  final GlassBackdropData data;
  final GlassTokens tokens;
  final double radius;
  final GlassLayer layer;
  final GlassTier tier;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLiveGlass()..update(data, tokens, radius, layer, tier);

  @override
  void updateRenderObject(BuildContext context, _RenderLiveGlass ro) =>
      ro.update(data, tokens, radius, layer, tier);
}

class _RenderLiveGlass extends RenderBox {
  GlassBackdropData? _data;
  GlassTokens _tokens = GlassTokens.light;
  double _radius = 24;
  GlassLayer _layer = GlassLayer.composite;
  GlassTier _tier = GlassTier.full;
  ui.FragmentShader? _shader;
  ui.FragmentProgram? _shaderProgram;

  void update(GlassBackdropData d, GlassTokens t, double r, GlassLayer l, GlassTier tier) {
    if (!identical(_data?.repaint, d.repaint)) {
      if (attached) _data?.repaint.removeListener(markNeedsPaint);
      if (attached) d.repaint.addListener(markNeedsPaint);
    }
    _data = d;
    _tokens = t;
    _radius = r;
    _layer = l;
    _tier = tier;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints c) =>
      c.biggest.isFinite ? c.biggest : c.constrain(Size.zero);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _data?.repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _data?.repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final d = _data;
    final program = d?.program;
    final image = d?.imageFor(_layer);
    final root = d?.rootBox();
    if (d == null || program == null || image == null || root == null || !root.attached) {
      return;
    }
    if (_shader == null || _shaderProgram != program) {
      _shader?.dispose();
      _shader = program.fragmentShader();
      _shaderProgram = program;
    }
    final s = _shader!;
    final origin = localToGlobal(Offset.zero) - root.localToGlobal(Offset.zero);
    final backdrop = d.logicalSize();
    if (backdrop.isEmpty) return;
    // The captured image is smaller than the logical backdrop by the capture
    // ratio; smooth the taps by about one captured texel so blob edges do not
    // stair-step. The wallpaper layer is captured sharper, so its kernel is
    // narrower.
    final ratio = d.pixelRatioFor(_layer);
    final texel = ratio <= 0 ? 0.0 : 1.0 / ratio;
    LiquidGlassShader.writeUniforms(
      s,
      size: size,
      origin: origin,
      backdrop: backdrop,
      radius: _radius,
      tokens: _tier == GlassTier.full
          ? _tokens
          : _tokens.copyWith(thickness: _tokens.thickness * 0.85),
      dispersion: _tier.shaderDispersion,
      coordScale: d.coordScale,
      smooth: _tier == GlassTier.full ? texel * 0.5 : texel,
      edgeContrast: 0.25,
    );
    s.setImageSampler(0, image);
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.drawRect(Offset.zero & size, Paint()..shader = s);
    canvas.restore();
  }
}
