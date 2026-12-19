import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/media/conversation_media_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The media page of one conversation: everything shared in it, grouped, with a
/// filter that narrows the page and an empty state that says so instead of
/// showing a blank sheet.
void main() {
  setUpAll(loadRenderFonts);

  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Future<void> seedAccount() => db.accountsDao.upsertAndActivate(
    LocalAccountsCompanion.insert(
      uid: 'u1',
      email: 'u1@example.com',
      username: 'u1',
      displayName: 'يوسف',
      publicKey: 'key-u1',
    ),
  );

  Future<void> seed({
    required String id,
    required String type,
    String body = '',
    String metadata = '{}',
    String? fileName,
    int? fileSizeBytes,
    int maxViews = 0,
    int minutesAgo = 0,
  }) => db.messagesDao.insertMessage(
    MessagesCompanion.insert(
      id: id,
      ownerUid: 'u1',
      conversationId: 'chat-a',
      senderUid: 'peer',
      senderName: Value('سارة'),
      type: Value(type),
      body: body,
      metadataJson: Value(metadata),
      fileName: Value(fileName),
      fileSizeBytes: Value(fileSizeBytes),
      maxViews: Value(maxViews),
      createdAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
    ),
  );

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: screen,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 150));
    // Drift closes a query stream through a zero-duration timer; unmounting the
    // screen and letting one frame pass keeps it out of the pending-timer check.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  }

  Widget screen() => const ConversationMediaScreen(
    conversationId: 'chat-a',
    title: 'سارة',
  );

  testWidgets('groups what the chat carries, one count per kind', (tester) async {
    await seedAccount();
    await seed(id: 'm1', type: 'image', body: '', minutesAgo: 40);
    await seed(
      id: 'm2',
      type: 'file',
      body: '',
      fileName: 'report.pdf',
      fileSizeBytes: 2048,
      minutesAgo: 30,
    );
    await seed(
      id: 'm3',
      type: 'text',
      body: 'شوف اللينك ده https://example.com/a',
      minutesAgo: 20,
    );
    await seed(id: 'm4', type: 'text', body: 'تمام', minutesAgo: 10);
    // A view-once photo is not part of the archive.
    await seed(id: 'm5', type: 'image', body: '', maxViews: 1, minutesAgo: 5);

    await pump(tester, screen());

    expect(find.text('الوسائط والملفات'), findsOneWidget);
    expect(find.text('الكل · 3'), findsOneWidget);
    expect(find.text('صور · 1'), findsOneWidget);
    expect(find.text('ملفات · 1'), findsOneWidget);
    expect(find.text('روابط · 1'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('https://example.com/a'), findsOneWidget);
  });

  testWidgets('a filter narrows the page to that kind', (tester) async {
    await seedAccount();
    await seed(id: 'm1', type: 'image', body: '');
    await seed(
      id: 'm2',
      type: 'file',
      body: '',
      fileName: 'report.pdf',
      fileSizeBytes: 2048,
    );
    await seed(id: 'm3', type: 'text', body: 'https://example.com/a');

    await pump(tester, screen());
    await tester.tap(find.text('ملفات · 1'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('https://example.com/a'), findsNothing);
    expect(find.text('الصور والفيديو'), findsNothing);
    expect(find.text('الروابط'), findsNothing);
  });

  testWidgets('a filter with nothing under it says so', (tester) async {
    await seedAccount();
    await seed(id: 'm1', type: 'image', body: '');
    await pump(tester, screen());

    await tester.tap(find.text('روابط · 0'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('مفيش روابط في المحادثة دي.'), findsOneWidget);
  });

  testWidgets('an empty chat explains itself instead of showing a blank page',
      (tester) async {
    await seedAccount();
    await pump(tester, screen());

    expect(find.text('لسه مفيش حاجة هنا'), findsOneWidget);
    expect(
      find.text('أي صورة أو ملف أو لينك يتبادل في المحادثة دي هيظهر هنا.'),
      findsOneWidget,
    );
  });

  testWidgets('renders the media page in Arabic', (tester) async {
    final outDir = Directory(
      '${Directory.systemTemp.path}/chat_pro_appearance_renders',
    )..createSync(recursive: true);

    Message row({
      required String id,
      required String type,
      String body = '',
      String? fileName,
      String? localPath,
      int? size,
      int minutesAgo = 0,
    }) => Message(
      id: id,
      ownerUid: 'u1',
      conversationId: 'chat-a',
      senderUid: 'peer',
      senderName: 'سارة',
      type: type,
      body: body,
      localFilePath: localPath,
      fileName: fileName,
      fileSizeBytes: size,
      durationMs: null,
      metadataJson: '{}',
      replyToId: null,
      mentionsJson: '[]',
      isStarred: false,
      isPinned: false,
      maxViews: 0,
      viewCount: 0,
      deliveryStatus: 'read',
      createdAt: DateTime(2026, 12, 19, 20, 0).subtract(Duration(minutes: minutesAgo)),
    );

    final page = ConversationMediaScreen.preview(
      title: 'سارة',
      messages: [
        // The render harness has no storage-backed media, so the tiles show the
        // placeholder the app draws when a photo's bytes are not on the device.
        row(id: 'm1', type: 'image', minutesAgo: 40),
        row(id: 'm2', type: 'image', minutesAgo: 35),
        row(
          id: 'm3',
          type: 'file',
          fileName: 'تقرير-الاجتماع.pdf',
          size: 240000,
          minutesAgo: 30,
        ),
        row(
          id: 'm4',
          type: 'text',
          body: 'شوف اللينك ده https://chatpro.app/download',
          minutesAgo: 20,
        ),
      ],
    );

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: page,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2.75));
    final bytes = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.png),
    );
    File('${outDir.path}/media_screen_ar.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    expect(File('${outDir.path}/media_screen_ar.png').existsSync(), isTrue);
  });
}

/// The render test needs the app's icon font and an Arabic face; without them
/// the PNG shows empty squares instead of a screen.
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
