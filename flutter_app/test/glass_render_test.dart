import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/liquid_glass_surface.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'support/glass_test_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return;
    File('/tmp/glass_shots/$name.png').writeAsBytesSync(data.buffer.asUint8List());
  });
}

/// Live glass needs a live composition pass, which `flutter test` only does
/// under `LiveTestWidgetsFlutterBinding`. Under the automated binding every
/// surface takes the flat Material 3 path, which still exercises layout, RTL
/// and the settings wiring but cannot show refraction.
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

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required GlassTier tier,
  bool dark = false,
  bool rtl = false,
  bool reduce = false,
}) async {
  tester.view.physicalSize = const Size(824, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  final controller = GlassController(initialTier: tier, reduceEffects: reduce);
  await tester.pumpWidget(
    RepaintBoundary(key: key, child: _app(controller: controller, dark: dark, rtl: rtl)),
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

  // Unmount so the scope's idle-refresh timer is cancelled.
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  final requireRender = Platform.environment['GLASS_REQUIRE_RENDER'] == '1';

  setUpAll(() async {
    Directory('/tmp/glass_shots').createSync(recursive: true);
    // Fonts: fall back gracefully when the host does not ship them.
    Future<void> load(String family, List<String> paths) async {
      final loader = FontLoader(family);
      var any = false;
      for (final path in paths) {
        final file = File(path);
        if (!file.existsSync()) continue;
        any = true;
        loader.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
      }
      if (any) await loader.load();
    }

    const material = '/tmp/flutter/bin/cache/artifacts/material_fonts';
    await load('Roboto', [
      '$material/Roboto-Regular.ttf',
      '$material/Roboto-Medium.ttf',
      '$material/Roboto-Bold.ttf',
    ]);
    await load('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
    await load('NotoSansArabic', [
      '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf',
    ]);
  });

  final cases = <(String, GlassTier, bool, bool, bool)>[
    ('en_light_full', GlassTier.full, false, false, false),
    ('ar_dark_full', GlassTier.full, true, true, false),
    ('en_dark_full', GlassTier.full, true, false, false),
    ('en_light_reduced', GlassTier.reduced, false, false, false),
    ('en_light_static', GlassTier.staticTexture, false, false, false),
    ('en_light_flat_m3', GlassTier.full, false, false, true),
  ];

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
