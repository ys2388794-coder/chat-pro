import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/chats/find_friends_screen.dart';
import 'package:chat_pro/features/social/friend_service.dart';

/// The Search tab renders in the Editorial language: a small title, an
/// underlined field, hairline rows with one small-caps action, and no Message
/// action for anyone who is not a friend.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path,
      );

  final users = <Map<String, dynamic>>[
    {
      'uid': 'u1',
      'displayName': 'Mariam Hassan',
      'username': 'mariam',
      'avatar': '🦊',
      'bio': 'Designer in Cairo',
    },
    {
      'uid': 'u2',
      'displayName': 'أحمد علي',
      'username': 'ahmed',
      'avatar': '',
      'bio': '',
    },
    {
      'uid': 'u3',
      'displayName': 'Sara Mahmoud',
      'username': 'sara_m',
      'avatar': 'https://example.com/a.jpg',
      'bio': 'Runner',
    },
    {
      'uid': 'u4',
      'displayName': 'Omar Adel',
      'username': 'omar',
      'avatar': '',
      'bio': 'Reads a lot',
    },
  ];
  const statuses = <String, FriendStatus>{
    'u1': FriendStatus.friends,
    'u2': FriendStatus.requestedIn,
    'u3': FriendStatus.requestedOut,
    'u4': FriendStatus.none,
  };

  final outDir = Directory(
    '${Directory.systemTemp.path}/chat_pro_search_renders',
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

  for (final ar in [false, true]) {
    testWidgets('search_rows_${ar ? 'ar' : 'en'}', (tester) async {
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
              locale: Locale(ar ? 'ar' : 'en'),
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: DefaultTextStyle.merge(
                style: const TextStyle(fontFamilyFallback: ['NotoSansArabic']),
                child: FindFriendsScreen.preview(
                  preview: FindFriendsPreview(users: users, statuses: statuses),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Every action keeps a 48dp target, the same check the Calls render makes.
      for (final e in tester.widgetList<InkWell>(find.byType(InkWell))) {
        final s = tester.getSize(find.byWidget(e));
        expect(s.height >= 48 && s.width >= 48, true, reason: 'target $s');
      }

      // Message exists only for the friend; nobody else offers to open a chat.
      final message = ar ? 'مراسلة' : 'Message';
      expect(find.text(message.toUpperCase()), findsOneWidget);

      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await tester.runAsync(() => b.toImage(pixelRatio: 1));
      final bytes = await tester.runAsync(
        () => img!.toByteData(format: ui.ImageByteFormat.png),
      );
      File('${outDir.path}/real_search_rows_${ar ? 'ar' : 'en'}.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final st in ['loading', 'empty', 'failure']) {
    testWidgets('search_state_$st', (tester) async {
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
              home: FindFriendsScreen.preview(
                preview: FindFriendsPreview(
                  users: const [],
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
      } else if (st == 'empty') {
        // The empty state offers a real way out, not a blank page.
        expect(find.text('تحديث'), findsOneWidget);
      }
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await tester.runAsync(() => b.toImage(pixelRatio: 1));
      final bytes = await tester.runAsync(
        () => img!.toByteData(format: ui.ImageByteFormat.png),
      );
      File('${outDir.path}/real_search_state_${st}_ar.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}
