import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/communities/communities_screen.dart';
import 'package:chat_pro/features/social/groups/groups_screen.dart';

/// The list screens used to open on a bare spinner (and Communities showed its
/// "nothing here yet" line over a request that had failed). These renders show
/// the shapes they open on now: the same row skeleton the lists use, and a
/// failure that says so with a retry.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path,
      );

  final outDir = Directory(
    '${Directory.systemTemp.path}/chat_pro_polish_renders',
  )..createSync(recursive: true);

  Future<void> loadFonts() async {
    Future<void> reg(String fam, List<String> paths) async {
      final l = FontLoader(fam);
      var added = false;
      for (final p in paths) {
        final f = File(p);
        if (!f.existsSync()) continue;
        l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        added = true;
      }
      if (added) await l.load();
    }

    final m =
        '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/';
    await reg('MaterialIcons', ['${m}MaterialIcons-Regular.otf']);
    const d = '/usr/share/fonts/truetype/noto/';
    await reg('NotoSansArabic', [
      '${d}NotoSansArabic-Regular.ttf',
      '${d}NotoSansArabic-Medium.ttf',
    ]);
  }

  Future<void> shoot(WidgetTester tester, String name, Widget screen) async {
    await loadFonts();
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final base = AppTheme.dark();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: base.copyWith(
              textTheme: base.textTheme.apply(
                fontFamilyFallback: const ['NotoSansArabic'],
              ),
            ),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: screen,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await tester.runAsync(() => b.toImage(pixelRatio: 1));
    final bytes = await tester.runAsync(
      () => img!.toByteData(format: ui.ImageByteFormat.png),
    );
    File('${outDir.path}/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  }

  testWidgets('communities_loading', (tester) async {
    await shoot(
      tester,
      'polish_communities_loading',
      const CommunitiesScreen.preview(loading: true),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('communities_failure', (tester) async {
    await shoot(
      tester,
      'polish_communities_failure',
      const CommunitiesScreen.preview(failed: true),
    );
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });

  testWidgets('communities_empty', (tester) async {
    await shoot(
      tester,
      'polish_communities_empty',
      const CommunitiesScreen.preview(),
    );
    expect(
      find.text('No Mega-Communities yet. Create one up to 5,000 members!'),
      findsOneWidget,
    );
  });

  testWidgets('groups_loading', (tester) async {
    await shoot(tester, 'polish_groups_loading', const GroupsScreen.preview());
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
