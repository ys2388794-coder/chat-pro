import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/chats/editorial_thread.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The pieces added to the thread: a voice note with its waveform and length, a
/// reply that carries the quoted message inside the bubble, and a search hit
/// marked in place with a counter to move between hits.
void main() {
  setUpAll(loadRenderFonts);

  Widget host(Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(backgroundColor: const Color(0xFF080A0E), body: child),
      );

  EditorialMessage text(String id, String body, {bool mine = false}) =>
      EditorialMessage(
        id: id,
        body: body,
        mine: mine,
        createdAt: DateTime(2026, 12, 19, 20, 4),
      );

  testWidgets('a voice note shows its length and a play control',
      (tester) async {
    var played = 0;
    await tester.pumpWidget(
      host(
        EditorialThread(
          isGroup: false,
          messages: [
            EditorialMessage(
              id: 'v1',
              body: '',
              mine: true,
              type: 'voice',
              durationMs: 12000,
              createdAt: DateTime(2026, 12, 19, 20, 4),
              onTap: () => played++,
            ),
          ],
        ),
      ),
    );

    expect(find.text('0:12'), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_fill_rounded), findsOneWidget);
    // The old generic line is gone: the bubble is the player.
    expect(find.textContaining('رسالة صوتية'), findsNothing);

    await tester.tap(find.byIcon(Icons.play_circle_fill_rounded));
    expect(played, 1);
  });

  testWidgets('a playing voice note shows pause', (tester) async {
    await tester.pumpWidget(
      host(
        EditorialThread(
          isGroup: false,
          messages: [
            EditorialMessage(
              id: 'v1',
              body: '',
              mine: false,
              type: 'voice',
              durationMs: 64000,
              playing: true,
              createdAt: DateTime(2026, 12, 19, 20, 4),
            ),
          ],
        ),
      ),
    );

    expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
    expect(find.text('1:04'), findsOneWidget);
  });

  testWidgets('a reply carries the quoted message, and tapping it goes back',
      (tester) async {
    String? jumpedTo;
    await tester.pumpWidget(
      host(
        EditorialThread(
          isGroup: false,
          onQuoteTap: (m) => jumpedTo = m.replyTo?.messageId,
          messages: [
            EditorialMessage(
              id: 'r1',
              body: 'تمام، هبعتلك الملف',
              mine: true,
              replyTo: const EditorialQuote(
                messageId: 'm0',
                sender: 'سارة',
                text: 'الملف وصل؟',
              ),
              createdAt: DateTime(2026, 12, 19, 20, 6),
            ),
          ],
        ),
      ),
    );

    expect(find.text('سارة'), findsOneWidget);
    expect(find.text('الملف وصل؟'), findsOneWidget);
    expect(find.text('تمام، هبعتلك الملف'), findsOneWidget);

    await tester.tap(find.text('الملف وصل؟'));
    expect(jumpedTo, 'm0');
  });

  testWidgets('a search hit is marked inside the bubble', (tester) async {
    await tester.pumpWidget(
      host(
        EditorialThread(
          isGroup: false,
          highlightQuery: 'الملف',
          activeId: 's1',
          messages: [
            text('s1', 'الملف وصل يا يوسف'),
            text('s2', 'أيوه وصل', mine: true),
          ],
        ),
      ),
    );

    final rich = tester.widgetList<RichText>(find.byType(RichText)).toList();
    final marked = rich.where((r) {
      final span = r.text;
      if (span is! TextSpan || span.children == null) return false;
      return span.children!.any(
        (child) => child is TextSpan && child.style?.backgroundColor != null,
      );
    });
    expect(marked, isNotEmpty);
  });

  test('mark unread puts the chat back in the unread state, locally only',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.chatsDao.upsertConversation(
      ConversationsCompanion.insert(
        id: 'chat-a',
        ownerUid: 'u1',
        title: 'سارة',
      ),
    );

    await db.chatsDao.markUnread('u1', 'chat-a');
    expect((await db.chatsDao.getConversation('u1', 'chat-a'))!.unreadCount, 1);

    await db.chatsDao.clearUnread('u1', 'chat-a');
    expect((await db.chatsDao.getConversation('u1', 'chat-a'))!.unreadCount, 0);

    await db.chatsDao.togglePinChat('u1', 'chat-a', true);
    expect((await db.chatsDao.getConversation('u1', 'chat-a'))!.isPinned, isTrue);
  });

  testWidgets('renders the thread pieces in Arabic', (tester) async {
    final outDir = Directory(
      '${Directory.systemTemp.path}/chat_pro_chat_basics',
    )..createSync(recursive: true);

    tester.view.physicalSize = const Size(1080, 1800);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final key = GlobalKey();

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: host(
          EditorialThread(
            isGroup: false,
            highlightQuery: 'الملف',
            activeId: 's3',
            onQuoteTap: (_) {},
            messages: [
              text('s1', 'الملف وصل يا يوسف؟'),
              EditorialMessage(
                id: 'v1',
                body: '',
                mine: true,
                type: 'voice',
                durationMs: 27000,
                createdAt: DateTime(2026, 12, 19, 20, 2),
              ),
              EditorialMessage(
                id: 's3',
                body: 'أيوه، الملف معايا وهبعته دلوقتي',
                mine: true,
                replyTo: const EditorialQuote(
                  messageId: 's1',
                  sender: 'سارة',
                  text: 'الملف وصل يا يوسف؟',
                ),
                createdAt: DateTime(2026, 12, 19, 20, 5),
              ),
            ],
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
    File('${outDir.path}/thread_pieces_ar.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    expect(File('${outDir.path}/thread_pieces_ar.png').existsSync(), isTrue);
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
