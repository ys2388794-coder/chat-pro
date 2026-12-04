import 'package:chat_pro/core/crypto/e2ee_service.dart';
import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/network/relay_repository.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/chats/contact_info_screen.dart';
import 'package:chat_pro/l10n/app_localizations.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/glass_test_theme.dart';

/// A peer profile as the relay would return it: the fields the info rows read.
const Map<String, dynamic> _profile = {
  'uid': 'peer-1',
  'username': 'amina',
  'displayName': 'Amina',
  'avatar': '🦊',
  'identityKey': 'cHVibGljLWtleS1mb3ItdGVzdHM=',
  'bio': 'Building small things',
  'details': {
    'phone': '+1 (650) 870-2892',
    'work': 'Instinct',
    'education': 'Cairo University',
    'location': 'Cairo',
    'socialLinks': {'website': 'https://instinct.co/'},
  },
};

class _FakeRelay extends RelayRepository {
  _FakeRelay(AppDatabase db)
      : super(supabase: SupabaseService(), db: db, e2ee: E2eeService());

  @override
  Future<Map<String, dynamic>?> fetchAndCachePeerProfile(
    String myUid,
    String peerUid, {
    bool forceRefresh = false,
  }) async =>
      _profile;
}

Future<AppDatabase> _seedDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.accountsDao.upsertAndActivate(
    LocalAccountsCompanion.insert(
      uid: 'me',
      email: 'me@example.com',
      username: 'me',
      displayName: 'Me',
      publicKey: 'my-public-key',
    ),
  );
  await db.chatsDao.upsertConversation(
    ConversationsCompanion.insert(
      id: 'peer-1',
      ownerUid: 'me',
      title: 'Amina',
      avatar: const Value('🦊'),
    ),
  );
  await db.messagesDao.insertMessage(
    MessagesCompanion.insert(
      id: 'm1',
      ownerUid: 'me',
      conversationId: 'peer-1',
      senderUid: 'peer-1',
      senderName: const Value('Amina'),
      body: 'Look at https://instinct.co/blog',
      fileSizeBytes: const Value(4096),
      createdAt: DateTime(2026, 12, 1, 9, 30),
    ),
  );
  return db;
}

Widget _app(
  AppDatabase db, {
  Locale locale = const Locale('en'),
  String? peerUid = 'peer-1',
  String? kind,
  VoidCallback? onSearchRequested,
  Widget? home,
}) {
  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      relayRepositoryProvider.overrideWithValue(_FakeRelay(db)),
    ],
    child: MaterialApp(
      theme: glassTestTheme(Brightness.dark),
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home ??
          ContactInfoScreen(
            conversationId: 'peer-1',
            peerUid: peerUid,
            title: 'Amina',
            avatar: '🦊',
            kind: kind,
            onSearchRequested: onSearchRequested ?? () {},
          ),
    ),
  );
}

/// The info screen is taller than the default test surface, and a ListView
/// only builds the children on screen.
void _tallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 5400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps the screen and lets the async profile/DB reads land before asserting.
Future<void> _pumpScreen(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

/// Drift keeps a coalescing timer for its stream queries; disposing the tree
/// and closing the database inside the test body leaves no timer pending.
Future<void> _dispose(WidgetTester tester, AppDatabase db) async {
  // Let any SnackBar timer finish and the stream queries close their timers.
  for (var i = 0; i < 50; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
  await db.close();
}

void main() {
  testWidgets('shows the hero, the actions and the rows it can back with data',
      (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db));

    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('Building small things'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);

    expect(find.textContaining('+1 (650) 870-2892'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.textContaining('https://instinct.co/'), findsOneWidget);
    expect(find.text('Media, links and docs'), findsOneWidget);
    expect(find.text('Manage storage'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Chat lock'), findsOneWidget);
    expect(find.text('Block'), findsOneWidget);
    expect(find.text('Report'), findsOneWidget);

    // Rows with nothing real behind them stay out.
    expect(find.text('Media visibility'), findsNothing);
    expect(find.text('Business Account'), findsNothing);
    expect(find.text('Add to list'), findsNothing);
    expect(find.text('Add to groups'), findsNothing);

    await _dispose(tester, db);
  });

  testWidgets('Other expands into the profile details', (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db));

    expect(find.textContaining('Instinct'), findsNothing);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Instinct'), findsOneWidget);
    expect(find.textContaining('Cairo University'), findsOneWidget);
    expect(find.textContaining('@amina'), findsOneWidget);

    await _dispose(tester, db);
  });

  testWidgets('the chat lock switch writes the conversation flag',
      (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final conversation = await db.chatsDao.getConversation('me', 'peer-1');
    expect(conversation?.isLocked, isTrue);

    await _dispose(tester, db);
  });

  testWidgets('clearing the chat from the menu empties the thread',
      (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db));

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    final messages = await db.select(db.messages).get();
    expect(messages, isEmpty);

    await _dispose(tester, db);
  });

  testWidgets('Search closes the screen and hands over to the thread search',
      (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    var searched = false;
    await _pumpScreen(
      tester,
      _app(db, onSearchRequested: () => searched = true, home: const SizedBox()),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ContactInfoScreen(
          conversationId: 'peer-1',
          peerUid: 'peer-1',
          title: 'Amina',
          avatar: '🦊',
          onSearchRequested: () => searched = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(searched, isTrue);
    expect(find.byType(ContactInfoScreen), findsNothing);

    await _dispose(tester, db);
  });

  testWidgets('renders in Arabic RTL without overflowing', (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db, locale: const Locale('ar')));

    expect(find.text('مشاركة'), findsOneWidget);
    expect(find.text('بحث'), findsOneWidget);
    expect(find.text('أخرى'), findsOneWidget);
    expect(find.text('الوسائط والروابط والمستندات'), findsOneWidget);
    expect(find.text('قفل المحادثة'), findsOneWidget);
    expect(find.text('حظر'), findsOneWidget);
    expect(find.text('إبلاغ'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _dispose(tester, db);
  });

  testWidgets('a group conversation hides the contact-only rows',
      (tester) async {
    _tallSurface(tester);
    final db = await _seedDatabase();
    await _pumpScreen(tester, _app(db, peerUid: null, kind: 'group'));

    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    expect(find.textContaining('+1 (650) 870-2892'), findsNothing);
    expect(find.text('Block'), findsNothing);
    expect(find.text('Report'), findsNothing);
    expect(find.text('Chat lock'), findsOneWidget);

    await _dispose(tester, db);
  });
}
