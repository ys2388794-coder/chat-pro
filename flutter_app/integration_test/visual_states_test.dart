import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/storage/avatar_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/core/widgets/error_banner.dart';
import 'package:chat_pro/features/profile/profile_photo_section.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Captures the states that have to be looked at on a real device: the error
/// bar, the message input bar and the bottom bar in real liquid glass.
///
/// It writes PNGs to the app's external files dir, which the workflow pulls
/// with adb. The file name records whether Flutter GPU was actually available,
/// so a fallback can never be mistaken for real glass:
///
///   dock_real.png   Flutter GPU answered and the shader path drew
///   dock_fake.png   the package fell back to FakeGlass (no refraction)
///
///   flutter test integration_test/visual_states_test.dart -d <device>
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory out;

  setUpAll(() async {
    // The app's private documents dir, not the shared external one: adb
    // cannot read /sdcard/Android/data on API 30+, but `run-as` can read this.
    final base = await getApplicationDocumentsDirectory();
    out = Directory('${base.path}/shots')..createSync(recursive: true);
  });

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final png = bytes!.buffer.asUint8List();
    File('${out.path}/$name.png').writeAsBytesSync(png);
    // The app is uninstalled when `flutter test` exits, so adb can no longer
    // reach that file. Emit the image on stdout as well; the workflow rebuilds
    // it from the log. Chunked so no single log line is huge.
    final encoded = base64Encode(png);
    const chunk = 900;
    for (var i = 0; i < encoded.length; i += chunk) {
      final end = (i + chunk < encoded.length) ? i + chunk : encoded.length;
      // ignore: avoid_print
      print('SHOTDATA|$name|${encoded.substring(i, end)}');
    }
    // ignore: avoid_print
    print('SHOTEND|$name');
  }

  /// A photo-like backdrop, because glass refraction is only visible over
  /// something with structure and colour.
  Widget backdrop() => Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1B3B6F), Color(0xFF7A4B2A)],
              ),
            ),
          ),
          Positioned(
            top: 140,
            left: 40,
            child: Container(
              width: 180,
              height: 180,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF00D1A9),
              ),
            ),
          ),
          Positioned(
            top: 380,
            right: 30,
            child: Container(
              width: 240,
              height: 240,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFE0663C),
              ),
            ),
          ),
          const Positioned(
            top: 620,
            left: 24,
            right: 24,
            child: Text(
              'رسالة من كريم: الصور وصلت، شكراً يا صاحبي.',
              style: TextStyle(color: Colors.white, fontSize: 20),
            ),
          ),
        ],
      );

  Widget app(GlobalKey key, Widget body) => RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: AppTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(backgroundColor: Colors.black, body: body),
          ),
        ),
      );

  testWidgets('the dock and the error bar, in real glass', (tester) async {
    // Loads the shaders and the geometry bundle before the first glass mounts,
    // so the captured frame is not the fallback.
    await precacheRealGlass();
    final controller = GlassController();
    await probeRealGlass(controller);
    final real = controller.realGlass.value == true;
    final suffix = real ? 'real' : 'fake';

    final controllerText = TextEditingController();
    final key = GlobalKey();
    await tester.pumpWidget(
      app(
        key,
        Stack(
          children: [
            backdrop(),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GlassDock(
                textController: controllerText,
                hint: 'اكتب رسالة…',
                onSend: () {},
                items: const [
                  (icon: Icons.chat_bubble_outline_rounded, label: 'المحادثات'),
                  (icon: Icons.people_outline_rounded, label: 'الأصدقاء'),
                  (icon: Icons.explore_outlined, label: 'اكتشف'),
                  (icon: Icons.person_outline_rounded, label: 'أنا'),
                ],
                selectedIndex: 0,
                onSelected: (_) {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shoot(tester, key, 'dock_$suffix');

    final key2 = GlobalKey();
    await tester.pumpWidget(
      app(
        key2,
        Stack(
          children: [
            backdrop(),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ErrorBanner(
                    message: 'فشل إرسال الرسالة. تأكد من الاتصال وجرّب تاني.',
                    onDismiss: () {},
                  ),
                  const SizedBox(height: 8),
                  GlassDock(
                    textController: controllerText,
                    hint: 'اكتب رسالة…',
                    onSend: () {},
                    items: const [
                      (
                        icon: Icons.chat_bubble_outline_rounded,
                        label: 'المحادثات'
                      ),
                      (icon: Icons.people_outline_rounded, label: 'الأصدقاء'),
                      (icon: Icons.explore_outlined, label: 'اكتشف'),
                      (icon: Icons.person_outline_rounded, label: 'أنا'),
                    ],
                    selectedIndex: 0,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shoot(tester, key2, 'error_$suffix');

    // The same dock over a bright wallpaper. With the body tint at 70% the bar
    // takes on the backdrop's brightness, so this is where a white placeholder
    // would stop reading if the glass were too open.
    final key4 = GlobalKey();
    await tester.pumpWidget(
      app(
        key4,
        Stack(
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFF7F8FA), Color(0xFFE6E9EF)],
                ),
              ),
            ),
            Positioned(
              top: 120,
              left: 30,
              child: Container(
                width: 220,
                height: 220,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFDCE3EC),
                ),
              ),
            ),
            const Positioned(
              top: 520,
              left: 24,
              right: 24,
              child: Text(
                'رسالة من كريم: الصور وصلت، شكراً يا صاحبي.',
                style: TextStyle(color: Color(0xFF1B2027), fontSize: 20),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GlassDock(
                textController: controllerText,
                hint: 'اكتب رسالة…',
                onSend: () {},
                items: const [
                  (icon: Icons.chat_bubble_outline_rounded, label: 'المحادثات'),
                  (icon: Icons.people_outline_rounded, label: 'الأصدقاء'),
                  (icon: Icons.explore_outlined, label: 'اكتشف'),
                  (icon: Icons.person_outline_rounded, label: 'أنا'),
                ],
                selectedIndex: 0,
                onSelected: (_) {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shoot(tester, key4, 'dock_bright_$suffix');

    // The profile photo block: the idle state and the state that tells the
    // truth when the server cannot hand the photo back. It is the screen's own
    // widget, imported, not a copy.
    final previewService = AvatarService(
      SupabaseStorageService(SupabaseService()),
      AppDatabase(NativeDatabase.memory()),
    );
    final key3 = GlobalKey();
    await tester.pumpWidget(
      app(
        key3,
        Container(
          color: const Color(0xFF0A0C10),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 40),
              profilePhotoSection(
                arabic: true,
                service: previewService,
                ctx: tester.element(find.byType(Scaffold)),
                uid: 'preview',
                current: '🦊',
                uploading: false,
                error: null,
                onStart: () {},
                onDone: (_) {},
                onCancelled: () {},
                onFailed: (_) {},
              ),
              const SizedBox(height: 28),
              const Divider(color: Color(0x1FE6EAF2)),
              const SizedBox(height: 20),
              profilePhotoSection(
                arabic: true,
                service: previewService,
                ctx: tester.element(find.byType(Scaffold)),
                uid: 'preview',
                current: '🦊',
                uploading: false,
                error: 'الصورة اتحفظت على جهازك بس، ومتحدّثتش أونلاين. '
                    'أصحابك لسه شايفين صورتك القديمة. جرّب تختارها تاني.',
                onStart: () {},
                onDone: (_) {},
                onCancelled: () {},
                onFailed: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, key3, 'profile_photo_$suffix');

    debugPrint('VISUAL_SHOTS real_glass=$real dir=${out.path}');
    // Fails loudly only if nothing was written at all.
    expect(out.listSync().whereType<File>().length, greaterThanOrEqualTo(4));
  });
}
