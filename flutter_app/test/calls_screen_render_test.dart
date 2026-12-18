import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/calls/calls_screen.dart';

String _iso(DateTime d) => d.toUtc().toIso8601String();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The rows draw real avatars through UserAvatar, whose photo path uses the
  // image cache; without a temp dir the plugin throws and fails the render.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
  );
  final now = DateTime.now();
  final preview = CallsPreview(
    meUid: 'me',
    peers: const [
      CallsPreviewPeer('a', 'Mariam Hassan', avatar: '🦊', favorite: true),
      CallsPreviewPeer('c', 'أحمد علي'),
      CallsPreviewPeer('d', 'Sara Mahmoud', avatar: 'https://example.com/a.jpg'),
    ],
    names: const {'a': 'Mariam Hassan', 'b': 'Design Team', 'c': 'أحمد علي', 'd': 'Sara Mahmoud'},
    calls: [
      {
        'caller_id': 'me',
        'callee_id': 'a',
        'kind': 'voice',
        'status': 'completed',
        'created_at': _iso(now.subtract(const Duration(minutes: 5))),
      },
      {
        'caller_id': 'me',
        'callee_id': 'b',
        'kind': 'voice',
        'status': 'failed',
        'duration_sec': 0,
        'created_at': _iso(now.subtract(const Duration(minutes: 9))),
      },
      {
        'caller_id': 'me',
        'callee_id': 'a',
        'kind': 'voice',
        'status': 'completed',
        'duration_sec': 252,
        'created_at': _iso(now.subtract(const Duration(minutes: 20))),
      },
      {
        'caller_id': 'b',
        'callee_id': 'me',
        'kind': 'video',
        'status': 'completed',
        'duration_sec': 1324,
        'created_at': _iso(now.subtract(const Duration(hours: 1))),
      },
      {
        'caller_id': 'c',
        'callee_id': 'me',
        'kind': 'voice',
        'status': 'missed',
        'duration_sec': 0,
        'created_at': _iso(now.subtract(const Duration(days: 1))),
      },
      {
        'caller_id': 'me',
        'callee_id': 'd',
        'kind': 'voice',
        'status': 'completed',
        'duration_sec': 31,
        'created_at': _iso(now.subtract(const Duration(days: 3))),
      },
      {
        'caller_id': 'd',
        'callee_id': 'me',
        'kind': 'voice',
        'status': 'completed',
        'duration_sec': 108,
        'created_at': _iso(now.subtract(const Duration(days: 20))),
      },
    ],
  );

  // Renders are written to a temp dir: CI runners have no /downloads and
  // /downloads is not creatable there, which failed every test in this file.
  final outDir = Directory('${Directory.systemTemp.path}/chat_pro_calls_renders')
    ..createSync(recursive: true);

  Future<void> loadFonts() async {
    Future<void> reg(String fam, List<String> paths) async {
      final l = FontLoader(fam);
      var added = false;
      for (final p in paths) {
        final f = File(p);
        // Font packages differ between machines; a missing file must not fail
        // the layout assertions below.
        if (!f.existsSync()) continue;
        l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        added = true;
      }
      if (added) await l.load();
    }

    final m = '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/';
    await reg('MaterialIcons', ['${m}MaterialIcons-Regular.otf']);
    const d = '/usr/share/fonts/truetype/noto/';
    await reg('NotoSansArabic', [
      '${d}NotoSansArabic-Regular.ttf',
      '${d}NotoSansArabic-Medium.ttf',
    ]);
  }

  for (final st in ['loading', 'empty', 'failure']) {
    testWidgets('calls_state_$st', (tester) async {
      await loadFonts();
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final base = AppTheme.light();
      await tester.pumpWidget(
        ProviderScope(
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: base.copyWith(
                textTheme: base.textTheme.apply(fontFamilyFallback: const ['NotoSansArabic']),
              ),
              locale: const Locale('ar'),
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: CallsScreen.preview(
                preview: CallsPreview(
                  meUid: 'me',
                  names: const {},
                  calls: const [],
                  loading: st == 'loading',
                  failed: st == 'failure',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (st == 'failure') {
        expect(find.text('إعادة المحاولة'), findsOneWidget);
      } else {
        expect(find.text('إعادة المحاولة'), findsNothing);
      }
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await tester.runAsync(() => b.toImage(pixelRatio: 1));
      final bytes = await tester.runAsync(() => img!.toByteData(format: ui.ImageByteFormat.png));
      File('${outDir.path}/real_calls_state_${st}_ar.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final dark in [false, true]) {
    for (final ar in [false, true]) {
      final name = 'calls_${dark ? 'dark' : 'light'}_${ar ? 'ar' : 'en'}';
      testWidgets(name, (tester) async {
        await loadFonts();
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        final base = dark ? AppTheme.dark() : AppTheme.light();
        await tester.pumpWidget(
          ProviderScope(
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: base.copyWith(
                  textTheme: base.textTheme.apply(fontFamilyFallback: const ['NotoSansArabic']),
                ),
                locale: Locale(ar ? 'ar' : 'en'),
                supportedLocales: const [Locale('en'), Locale('ar')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                home: DefaultTextStyle.merge(
                  style: const TextStyle(fontFamilyFallback: ['NotoSansArabic']),
                  child: CallsScreen.preview(preview: preview),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final e in tester.widgetList<InkWell>(find.byType(InkWell))) {
          final s = tester.getSize(find.byWidget(e));
          expect(s.height >= 48 && s.width >= 48, true, reason: 'target $s');
        }
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await tester.runAsync(() => b.toImage(pixelRatio: 1));
        final bytes = await tester.runAsync(() => img!.toByteData(format: ui.ImageByteFormat.png));
        File('${outDir.path}/real_$name.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  }
}
