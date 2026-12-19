import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/appearance/appearance_screen.dart';
import 'package:chat_pro/features/appearance/appearance_settings.dart';
import 'package:chat_pro/features/appearance/chat_wallpaper.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The customisation screen: it opens on the user's current look, every tap
/// applies at once (and is stored), and the preview at the top is what the
/// thread will draw. The last two tests write the Arabic renders.
void main() {
  setUpAll(loadRenderFonts);

  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion.insert(
        uid: 'u1',
        email: 'u1@example.com',
        username: 'u1',
        displayName: 'يوسف',
        publicKey: 'key-u1',
      ),
    );
  });
  tearDown(() async => db.close());

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    GlobalKey? boundary,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final app = ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: screen,
      ),
    );
    await tester.pumpWidget(
      boundary == null ? app : RepaintBoundary(key: boundary, child: app),
    );
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 160));
  }

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    final outDir = Directory(
      '${Directory.systemTemp.path}/chat_pro_appearance_renders',
    )..createSync(recursive: true);
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2.75));
    final bytes = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.png),
    );
    File('${outDir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    expect(File('${outDir.path}/$name.png').existsSync(), isTrue);
  }

  testWidgets('opens on the saved look, in Arabic', (tester) async {
    await pump(
      tester,
      const AppearanceScreen(conversationId: 'chat-a', conversationTitle: 'سارة'),
    );

    expect(find.text('المظهر'), findsOneWidget);
    expect(find.text('الخلفية'), findsOneWidget);
    expect(find.text('حجم الخط'), findsOneWidget);
    expect(find.text('شكل الفقاعة'), findsOneWidget);
    expect(find.text('لون التمييز'), findsOneWidget);
    expect(find.text('للمحادثة دي'), findsOneWidget);
    // The preview shows a real exchange, not placeholder boxes.
    expect(find.text('إزيك يا يوسف، أخبارك إيه؟'), findsOneWidget);
  });

  testWidgets('a wallpaper tap applies to this chat and is stored', (tester) async {
    await pump(
      tester,
      const AppearanceScreen(conversationId: 'chat-a', conversationTitle: 'سارة'),
    );

    await tester.tap(find.text('وهج'));
    await tester.pump(const Duration(milliseconds: 60));

    final controller = ProviderScope.containerOf(
      tester.element(find.byType(AppearanceScreen)),
    ).read(appearanceProvider);
    expect(controller.value.wallpaperFor('chat-a').id, WallpaperSpec.glowId);
    expect(controller.value.hasOwnWallpaper('chat-a'), isTrue);
    await tester.runAsync(() async {
      expect(
        await db.settingsDao.getString('appearance.u1.wallpaper.chat-a'),
        WallpaperSpec.glowId,
      );
    });
  });

  testWidgets('the font size and the accent apply app-wide', (tester) async {
    await pump(tester, const AppearanceScreen());

    await tester.ensureVisible(find.text('نعناعي'));
    await tester.pump();
    await tester.tap(find.text('نعناعي'));
    await tester.pump(const Duration(milliseconds: 60));

    await tester.ensureVisible(find.text('كبير'));
    await tester.pump();
    await tester.tap(find.text('كبير'));
    await tester.pump(const Duration(milliseconds: 60));

    final controller = ProviderScope.containerOf(
      tester.element(find.byType(AppearanceScreen)),
    ).read(appearanceProvider);
    expect(controller.value.accent, AccentChoice.mint);
    expect(controller.value.fontStep, FontStep.large);
    await tester.runAsync(() async {
      expect(await db.settingsDao.getString('appearance.u1.accent'), 'mint');
      expect(await db.settingsDao.getString('appearance.u1.font'), 'large');
    });
  });

  testWidgets('the bubble shape reaches the thread tokens', (tester) async {
    await pump(tester, const AppearanceScreen());

    await tester.ensureVisible(find.text('ناعمة'));
    await tester.pump();
    await tester.tap(find.text('ناعمة'));
    await tester.pump(const Duration(milliseconds: 60));

    final controller = ProviderScope.containerOf(
      tester.element(find.byType(AppearanceScreen)),
    ).read(appearanceProvider);
    expect(controller.value.bubbleShape, BubbleShape.soft);
    // The shape reaches the thread through the theme, so the bubble it draws is
    // the one the user picked.
    final theme = AppTheme.dark(
      accent: controller.value.accent.color,
      bubbleRadius: controller.value.bubbleShape.radius,
      bubbleTailRadius: controller.value.bubbleShape.tailRadius,
    );
    final tokens = theme.extension<EditorialTokens>()!;
    expect(tokens.bubbleRadius, 18);
    expect(tokens.bubbleTailRadius, 6);
    expect(tokens.accent, AccentChoice.teal.color);
    expect(
      tokens.bubbleCorners(mine: true, direction: TextDirection.rtl).bottomLeft,
      const Radius.circular(6),
    );
  });

  testWidgets('renders the customisation screen in Arabic', (tester) async {
    final key = GlobalKey();
    await pump(
      tester,
      const AppearanceScreen(conversationId: 'chat-a', conversationTitle: 'سارة'),
      boundary: key,
    );
    await shoot(tester, key, 'appearance_screen_ar');

    // A second render with the other shapes and a wallpaper applied, so the
    // difference the choices make is visible in one pair of images.
    final controller = ProviderScope.containerOf(
      tester.element(find.byType(AppearanceScreen)),
    ).read(appearanceProvider);
    controller.setWallpaper('chat-a', const WallpaperSpec.curated(WallpaperSpec.glowId));
    controller.setBubbleShape(BubbleShape.soft);
    controller.setAccent(AccentChoice.mint);
    controller.setFontStep(FontStep.large);
    await tester.pump(const Duration(milliseconds: 200));
    await shoot(tester, key, 'appearance_screen_ar_applied');
  });
}

/// The render needs the app's icon font and an Arabic face; without them the
/// PNG shows empty squares instead of a screen.
Future<void> loadRenderFonts() async {
  Future<void> register(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var added = false;
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
      added = true;
    }
    if (added) await loader.load();
  }

  final material =
      '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/';
  await register('MaterialIcons', ['${material}MaterialIcons-Regular.otf']);
  await register('NotoSansArabic', [
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Medium.ttf',
  ]);
}
