import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/glass_test_theme.dart';

/// Visual harness for the liquid glass.
///
/// It renders the two real glass surfaces (bottom nav pill + input/send bar) on
/// top of Chat Pro's canvas, at every quality tier and in light/dark and
/// LTR/RTL, and writes PNGs to `/tmp/glass_shots` plus a machine checkable
/// `report.json`.
///
/// Run it on a machine that can paint (CI runner or a device host):
///
///     mkdir -p /tmp/glass_shots
///     flutter test test/glass_render_test.dart
///
/// Set `GLASS_REQUIRE_RENDER=1` to make the test fail when the GPU cannot
/// produce captures (so a CI runner never reports a silently empty harness).
Map<String, Object?>? _lastShotDiagnostics;

/// Global (logical px) rect of the first widget of [type].
Rect _globalRect(WidgetTester tester, Finder finder) {
  if (finder.evaluate().isEmpty) return Rect.zero;
  final box = tester.renderObject<RenderBox>(finder.first);
  return box.localToGlobal(Offset.zero) & box.size;
}

Rect _globalRectOf(WidgetTester tester, Type type) =>
    _globalRect(tester, find.byType(type));

List<double> _rect(Rect r) => [r.left, r.top, r.width, r.height];

/// Frames are captured at 2x; the report carries this so the refraction probe
/// can map logical widget rects onto frame pixels without guessing.
const double _capturePixelRatio = 2;

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _capturePixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) {
        return;
      }
      // Straight PNG of the composed frame (what refraction looks like).
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png != null) {
        File('/tmp/glass_shots/$name.png')
            .writeAsBytesSync(png.buffer.asUint8List());
      }
      // Diagnostic sidecar: the same frame as a PPM plus a JSON summary, so the
      // harness output can be inspected even where PNG encoding is limited.
      final bytes = data.buffer.asUint8List();
      final w = image.width;
      final h = image.height;
      final header = 'P6\n$w $h\n255\n';
      final ppm = BytesBuilder(copy: false)
        ..add(header.codeUnits)
        ..add(_rgbaToRgb(bytes));
      File('/tmp/glass_shots/$name.ppm').writeAsBytesSync(ppm.takeBytes());
      final diagnostics = <String, Object?>{
        'width': w,
        'height': h,
        'bytes': bytes.length,
        'meanLuma': _meanLuma(bytes),
        'distinctColors': _distinctColors(bytes),
      };
      _lastShotDiagnostics = diagnostics;
      File('/tmp/glass_shots/$name.json')
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(diagnostics));
    } finally {
      image.dispose();
    }
  });
}

/// Drops the alpha channel: Flutter renders premultiplied RGBA, and the frames
/// here are opaque, so a straight RGB copy is faithful.
Uint8List _rgbaToRgb(Uint8List rgba) {
  final out = Uint8List((rgba.length ~/ 4) * 3);
  var o = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    out[o++] = rgba[i];
    out[o++] = rgba[i + 1];
    out[o++] = rgba[i + 2];
  }
  return out;
}

double _meanLuma(Uint8List rgba) {
  if (rgba.isEmpty) return 0;
  var sum = 0.0;
  var n = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4 * 97) {
    sum += 0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2];
    n++;
  }
  return n == 0 ? 0 : sum / n;
}

/// How many distinct colours the frame contains. A flat-tint frame has very few;
/// a refracting glass edge over a patterned wallpaper produces many.
int _distinctColors(Uint8List rgba) {
  final seen = <int>{};
  for (var i = 0; i + 3 < rgba.length; i += 4 * 53) {
    seen.add((rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]);
    if (seen.length > 5000) break;
  }
  return seen.length;
}

/// Bright backdrop for the refraction card: high-contrast grid over blobs, so a
/// bent edge is measurable.
class _RefractionBackdrop extends StatelessWidget {
  const _RefractionBackdrop({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _WallpaperPainter(dark),
        child: const SizedBox.expand(),
      );
}

/// The glass under test on the card: a rounded surface whose [child] is the glow
/// patch positioned *behind* it, so the glow is what gets refracted.
class _Glow extends StatelessWidget {
  const _Glow({super.key, required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 150,
          height: 48,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: dark
                  ? const [Color(0xFFFF4D8D), Color(0xFF4FE1C8)]
                  : const [Color(0xFFD81B60), Color(0xFF00897B)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
        ),
      );
}

/// Controlled refraction card.
///
/// Both the reference (`reduceEffects: true`, no glass) and the glass variants
/// render the identical backdrop + glow patch; only the glass surface differs.
/// Differencing the two frames localises what the shader changed, and block
/// matching between the frames measures *how far* the pattern moved — the
/// numbers the refraction probe reports.
Widget _refractionCard({required GlassController controller, required bool dark}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: glassTestTheme(dark ? Brightness.dark : Brightness.light),
    home: Directionality(
      textDirection: TextDirection.ltr,
      child: GlassBackdropScope(
        controller: controller,
        wallpaper: _RefractionBackdrop(dark: dark),
        content: SafeArea(
          child: Stack(
            children: [
              Positioned(
                left: 16,
                top: 24,
                child: _Glow(dark: dark),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Refraction card — the glow patch sits behind the glass',
                      style: TextStyle(
                        fontSize: 12,
                        color: dark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Stack(
                      alignment: AlignmentDirectional.center,
                      children: [
                        _Glow(dark: dark),
                        LiquidGlassSurface(
                          key: const Key('refraction-surface'),
                          borderRadius: 28,
                          width: 300,
                          height: 120,
                          child: const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _app({required GlassController controller, required bool dark, required bool rtl}) {
  final theme = glassTestTheme(dark ? Brightness.dark : Brightness.light);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    // The harness drives directionality explicitly so it does not depend on
    // the generated l10n bundle: the RTL case is about layout mirroring.
    home: Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: GlassBackdropScope(
          controller: controller,
          wallpaper: _Wallpaper(dark: dark),
          content: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Text(
                    rtl ? 'المحادثات' : 'Chats',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 190),
                    children: [
                      for (var i = 0; i < 9; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _Tile(
                            title: rtl
                                ? ['أحمد علي', 'مريم حسن', 'فريق التصميم', 'يوسف سامح'][i % 4]
                                : ['Ahmed Ali', 'Mariam Hassan', 'Design Team', 'Yousef Sameh'][i % 4],
                            subtitle: rtl
                                ? 'هل شاهدت التصميم الجديد؟ حجم التجربة على الزجاج'
                                : 'Did you see the new design? Text over glass stays flat.',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          overlay: Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: GlassInputBar(
                      borderRadius: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Row(
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(10),
                            child: Icon(Icons.emoji_emotions_outlined),
                          ),
                          Expanded(
                            child: Text(
                              rtl ? 'رسالة…' : 'Message…',
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.all(10),
                            child: Icon(Icons.mic_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: GlassNavPill(
                      height: 66,
                      borderRadius: 34,
                      child: Row(
                        children: [
                          for (var i = 0; i < 4; i++)
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    [Icons.chat_bubble_rounded, Icons.play_circle_rounded,
                                     Icons.call_rounded, Icons.person_rounded][i],
                                    size: 22,
                                    color: i == 0
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    rtl
                                        ? ['المحادثات', 'لحظات', 'المكالمات', 'حسابي'][i]
                                        : ['Chats', 'Instants', 'Calls', 'Profile'][i],
                                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 10.5),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          CircleAvatar(backgroundColor: theme.colorScheme.primaryContainer, child: Text(title.characters.first)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface)),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// High-contrast canvas: horizontal stripes + saturated blobs, so edge lensing
/// and magnification are obvious in the captures (a flat background would hide
/// whether anything refracts).
class _Wallpaper extends StatelessWidget {
  const _Wallpaper({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _WallpaperPainter(dark));
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF12122B), Color(0xFF3B1D5E), Color(0xFF0B3C49)]
              : const [Color(0xFFFFD6E8), Color(0xFFD3E4FF), Color(0xFFD1F7E4)],
        ).createShader(rect),
    );
    final blobs = <(Offset, double, Color)>[
      (Offset(size.width * 0.15, size.height * 0.2), 120,
          dark ? const Color(0xFFFF5C93) : const Color(0xFFFF7AA8)),
      (Offset(size.width * 0.85, size.height * 0.38), 150,
          dark ? const Color(0xFF4F7CFF) : const Color(0xFF6C9BFF)),
      (Offset(size.width * 0.3, size.height * 0.62), 130,
          dark ? const Color(0xFFFFB84D) : const Color(0xFFFFC857)),
      (Offset(size.width * 0.8, size.height * 0.85), 140,
          dark ? const Color(0xFF3DDC97) : const Color(0xFF35C48B)),
    ];
    for (final b in blobs) {
      canvas.drawCircle(b.$1, b.$2, Paint()..color = b.$3.withValues(alpha: 0.85));
    }
    final grid = Paint()
      ..color = (dark ? Colors.white : Colors.black).withValues(alpha: 0.16)
      ..strokeWidth = 1.5;
    for (double x = 0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(_WallpaperPainter old) => old.dark != dark;
}

/// Whether the render harness asks the binding to paint for real.
///
/// `flutter test` composes frames off-screen without a device renderer: the
/// fragment-program path cannot execute there (same reason the widget tests
/// only assert the tree, not the pixels). The harness therefore reports which
/// path it exercised instead of pretending. On a real device or under
/// `flutter test -d` the same harness renders actual refraction.
const bool _liveComposition = bool.fromEnvironment(
  'GLASS_LIVE_COMPOSITION',
  defaultValue: false,
);

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required GlassTier tier,
  bool dark = false,
  bool rtl = false,
  bool reduce = false,
  bool refractCard = false,
}) async {
  tester.view.physicalSize = const Size(824, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  final controller = GlassController(initialTier: tier, reduceEffects: reduce);
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: refractCard
          ? _refractionCard(controller: controller, dark: dark)
          : _app(controller: controller, dark: dark, rtl: rtl),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));

  // Force several backdrop captures so the composited frame is a settled one.
  for (var i = 0; i < 4; i++) {
    final state = tester.state<GlassBackdropScopeState>(find.byType(GlassBackdropScope));
    await tester.runAsync(() => state.captureNow());
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pump(const Duration(milliseconds: 300));
  await _shot(tester, key, name);

  // Record what this case actually exercised, so a flat/painted frame can never
  // be mistaken for a refraction proof.
  final scope = tester.state<GlassBackdropScopeState>(find.byType(GlassBackdropScope));
  // The refraction card has neither the pill nor the input bar, so anchor the
  // inherited lookup on whichever glass host exists.
  final anchor = find.byType(GlassInputBar).evaluate().isNotEmpty
      ? find.byType(GlassInputBar)
      : find.byKey(const Key('refraction-surface'));
  final data = anchor.evaluate().isEmpty
      ? null
      : GlassBackdropScope.maybeOf(tester.element(anchor));
  final diag = _lastShotDiagnostics;
  final pill = _globalRectOf(tester, GlassNavPill);
  final bar = _globalRectOf(tester, GlassInputBar);
  final shaderLoadable = scope.debugProgramLoaded;
  final String renderPath;
  if (reduce) {
    renderPath = 'flat-material3';
  } else if (!shaderLoadable) {
    renderPath = 'flat-material3(no-shader-runtime)';
  } else if (tier == GlassTier.staticTexture) {
    // Pre-rendered refraction: the texture is baked with the same shader, no
    // live capture needed.
    renderPath = 'static-glass-texture';
  } else {
    renderPath = scope.debugCaptureCount > 0
        ? 'refraction'
        : 'refraction(no-backdrop-yet)';
  }
  _report.add({
    'case': name,
    'png': '/tmp/glass_shots/$name.png',
    'imageWidth': diag?['width'],
    'imageHeight': diag?['height'],
    'capturePixelRatio': _capturePixelRatio,
    'refractionCard': refractCard,
    'meanLuma': diag?['meanLuma'],
    'distinctColors': diag?['distinctColors'],
    'tier': tier.name,
    'reduceEffects': reduce,
    'dark': dark,
    'brightness': dark ? 'dark' : 'light',
    'rtl': rtl,
    'shaderProgramLoaded': shaderLoadable,
    'liveCompositionRequested': _liveComposition,
    'backdropCaptureCount': scope.debugCaptureCount,
    'capturedBackdrop': data?.compositeImage() != null,
    'renderPath': renderPath,
    // Logical-pixel geometry of the two glass surfaces, so the refraction probe
    // knows exactly where to look (captures are 2x, so multiply by 2).
    'pillRect': _rect(pill),
    'barRect': _rect(bar),
    'glowRect': _rect(_globalRectOf(tester, _Glow)),
    'glassRect': refractCard
        ? _rect(_globalRect(tester, find.byKey(const Key('refraction-surface'))))
        : null,
  });

  // Unmount so the scope's idle-refresh timer is cancelled.
  await tester.pumpWidget(const SizedBox.shrink());
}

final List<Map<String, Object?>> _report = [];

void main() {
  // Automated binding here: `flutter test` cannot execute fragment programs, so
  // the harness renders the real widget tree and records which path each case
  // exercised. On a device (`flutter test -d <device>`) the live binding is used
  // automatically and the same harness emits true refraction frames.
  TestWidgetsFlutterBinding.ensureInitialized();
  final requireRender = Platform.environment['GLASS_REQUIRE_RENDER'] == '1';

  setUpAll(() async {
    Directory('/tmp/glass_shots').createSync(recursive: true);
    // Fonts come from the bundle (registered by test/flutter_test_config.dart,
    // which also disables google_fonts runtime fetching) so rendering works
    // offline on CI. Arabic falls back to whatever the host provides.
    Future<void> load(String family, List<String> paths) async {
      final loader = FontLoader(family);
      var any = false;
      for (final path in paths) {
        final file = File(path);
        if (!file.existsSync()) continue;
        any = true;
        loader.addFont(
          Future.value(ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer)),
        );
      }
      if (any) await loader.load();
    }

    await load('Inter', [
      'assets/google_fonts/Inter-Regular.ttf',
      'assets/google_fonts/Inter-Bold.ttf',
    ]);
    await load('NotoSansArabic', [
      '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf',
    ]);
    await load('MaterialIcons', [
      '/tmp/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  tearDownAll(() {
    final file = File('/tmp/glass_shots/report.json');
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_report));
    final refractive = _report.where((r) => r['renderPath'] == 'refraction').length;
    // ignore: avoid_print
    print('GLASS_REPORT cases=${_report.length} refracted=$refractive '
        'liveComposition=$_liveComposition -> ${file.path}');
  });

  final cases = <(String, GlassTier, bool, bool, bool)>[
    ('en_light_full', GlassTier.full, false, false, false),
    ('ar_dark_full', GlassTier.full, true, true, false),
    ('en_dark_full', GlassTier.full, true, false, false),
    ('en_light_reduced', GlassTier.reduced, false, false, false),
    ('en_light_static', GlassTier.staticTexture, false, false, false),
    ('en_light_flat_m3', GlassTier.full, false, false, true),
  ];

  const cardCases = <(String, GlassTier, bool)>[
    ('card_full_light', GlassTier.full, false),
    ('card_full_dark', GlassTier.full, true),
    ('card_reduced_light', GlassTier.reduced, false),
    ('card_static_light', GlassTier.staticTexture, false),
    ('card_flat_reference', GlassTier.full, false), // light control (no glass)
    ('card_flat_reference_dark', GlassTier.full, true), // dark control (no glass)
  ];

  for (final (name, tier, dark) in cardCases) {
    testWidgets('renders $name', (tester) async {
      await _capture(
        tester,
        name: name,
        tier: tier,
        dark: dark,
        // The control frame renders the very same pattern with no glass in the
        // tree, so the probe can difference the two and measure displacement.
        reduce: name.startsWith('card_flat_reference'),
        refractCard: true,
      );
      final file = File('/tmp/glass_shots/$name.png');
      // ignore: avoid_print
      print('GLASS_SHOT $name ${file.existsSync() ? file.lengthSync() : 0} bytes');
    });
  }

  for (final (name, tier, dark, rtl, reduce) in cases) {
    testWidgets('renders $name', (tester) async {
      // ignore: avoid_print
      print('GLASS_BINDING ${tester.binding.runtimeType} '
          'live=${tester.binding is LiveTestWidgetsFlutterBinding}');
      await _capture(tester, name: name, tier: tier, dark: dark, rtl: rtl, reduce: reduce);
      final file = File('/tmp/glass_shots/$name.png');
      final exists = file.existsSync();
      if (!exists && requireRender) {
        fail('GLASS_REQUIRE_RENDER is set but $name was not captured');
      }
      // ignore: avoid_print
      print('GLASS_SHOT $name ${exists ? file.lengthSync() : 0} bytes');
    });
  }
}
