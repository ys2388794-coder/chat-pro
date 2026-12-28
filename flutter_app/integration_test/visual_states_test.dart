import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/storage/avatar_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/widgets/error_banner.dart';
import 'package:chat_pro/features/profile/profile_photo_section.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Captures the states that have to be judged on a real device: the error bar,
/// the message input bar and the bottom bar in real liquid glass (on a dark and
/// on a bright wallpaper), and the profile photo block.
///
/// Two things are printed so a fallback can never pass for the real thing:
///   GLASS_PATH|real|flat  which path the dock actually drew through
///   VISUAL_SHOTS ...      where the PNGs are, and whether Flutter GPU answered
///
/// The PNGs also travel out in the log as SHOTDATA base64 chunks, because
/// `flutter test` uninstalls the app when it exits and adb cannot read
/// /sdcard/Android/data on API 30+.
///
///   flutter test integration_test/visual_states_test.dart -d <device>
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory out;

  setUpAll(() async {
    final base = await getApplicationDocumentsDirectory();
    out = Directory('${base.path}/shots')..createSync(recursive: true);
  });

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    // ignore: avoid_print
    print('SHOTBEGIN|$name');
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image;
    try {
      image = await boundary.toImage(pixelRatio: 2.0);
    } catch (error) {
      // A capture that fails must say why, or the run reads as a mystery.
      // ignore: avoid_print
      print('SHOTFAIL|$name|$error');
      rethrow;
    }
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final png = bytes!.buffer.asUint8List();
    File('${out.path}/$name.png').writeAsBytesSync(png);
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

  /// A photo-like backdrop: glass refraction is only visible over something
  /// with structure and colour.
  Widget darkBackdrop() => Stack(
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

  /// The bright case: with the body tint at 70%, does the placeholder still
  /// read when the wallpaper behind it is almost white?
  Widget brightBackdrop() => Stack(
        fit: StackFit.expand,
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
        ],
      );

  /// The dock over [wallpaper], inside a real backdrop scope. Without the
  /// scope the dock takes its flat fallback, which is exactly the mistake this
  /// test made once: a solid bar photographed as if it were glass.
  Widget dockScene({
    required GlobalKey key,
    required Widget wallpaper,
    required GlassController controller,
    required TextEditingController textController,
    Widget? above,
  }) =>
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: AppTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: GlassBackdropScope(
              controller: controller,
              wallpaper: wallpaper,
              content: Scaffold(
                backgroundColor: Colors.transparent,
                body: Stack(
                  children: [
                    wallpaper,
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (above != null) above,
                          GlassDock(
                            textController: textController,
                            hint: 'اكتب رسالة…',
                            onSend: () {},
                            items: const [
                              (
                                icon: Icons.chat_bubble_outline_rounded,
                                label: 'المحادثات'
                              ),
                              (
                                icon: Icons.people_outline_rounded,
                                label: 'الأصدقاء'
                              ),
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
            ),
          ),
        ),
      );

  testWidgets('the dock, the error bar and the profile photo block',
      (tester) async {
    try {
      await precacheRealGlass();
    } catch (error) {
      // ignore: avoid_print
      print('PRECACHE_FAILED|$error');
    }
    final controller = GlassController();
    await probeRealGlass(controller);
    final real = controller.realGlass.value == true;
    // The dock's own rule: a null scope, reduced effects or the static tier
    // all draw the flat fallback instead of the lens.
    final flat = controller.reduceEffects ||
        controller.tier == GlassTier.staticTexture;
    // ignore: avoid_print
    print('GLASS_PATH|${flat ? 'flat' : 'real'}|gpu=$real');

    final text = TextEditingController();

    // The glass scenes are photographed from the device's own framebuffer: a
    // RepaintBoundary cannot capture the Flutter GPU layer. Each scene is
    // announced and held so the capture script knows when to shoot.
    Future<void> glassScene(String name, Widget scene) async {
      await tester.pumpWidget(scene);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      // ignore: avoid_print
      print('SCENE|$name');
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }

    await glassScene(
      'dock',
      dockScene(
        key: GlobalKey(),
        wallpaper: darkBackdrop(),
        controller: controller,
        textController: text,
      ),
    );
    await glassScene(
      'dock_bright',
      dockScene(
        key: GlobalKey(),
        wallpaper: brightBackdrop(),
        controller: controller,
        textController: text,
      ),
    );
    await glassScene(
      'error',
      dockScene(
        key: GlobalKey(),
        wallpaper: darkBackdrop(),
        controller: controller,
        textController: text,
        above: ErrorBanner(
          message: 'فشل إرسال الرسالة. تأكد من الاتصال وجرّب تاني.',
          onDismiss: () {},
        ),
      ),
    );

    // The profile photo block, in its idle state and in the state that tells
    // the truth when the server cannot hand the photo back.
    final previewService = AvatarService(
      SupabaseStorageService(SupabaseService()),
      AppDatabase(NativeDatabase.memory()),
    );
    final key4 = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key4,
        child: MaterialApp(
          theme: AppTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: const Color(0xFF0A0C10),
              body: Builder(
                builder: (context) => Container(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 40),
                      profilePhotoSection(
                        arabic: true,
                        service: previewService,
                        ctx: context,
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
                        ctx: context,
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
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, key4, 'profile_photo');

    // ignore: avoid_print
    print('VISUAL_SHOTS real_glass=$real flat=$flat dir=${out.path}');
    // One PNG from here (the profile block); the glass shots are pulled off
    // the framebuffer by scripts/capture_scenes.sh.
    expect(out.listSync().whereType<File>().length, greaterThanOrEqualTo(1));
  });
}
