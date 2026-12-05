import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/communities/communities_screen.dart';
import 'package:chat_pro/features/social/stories_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Communities & Updates hub shows one title bar. Each tab used to build
/// its own AppBar under the hub's, so a second Back arrow appeared and tapping
/// it popped the whole hub instead of switching tabs.
///
/// The tabs are pumped directly rather than by tapping tab labels: the switch
/// animation and the label hit area are noise here, and the thing under test is
/// which title bar a tab builds.
void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    // Both screens only build their content once an account is active.
    await db.accountsDao.upsertAndActivate(LocalAccountsCompanion.insert(
      uid: 'me',
      email: 'me@example.com',
      username: 'me',
      displayName: 'Yousef',
      publicKey: 'pk',
    ));
  });

  // Deliberately not closed: the screens ask for the active account from
  // build(), so a query is always in flight when a test ends and closing the
  // database here would surface it as an error in the test zone. The in-memory
  // database goes away with the process.

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, extensions: [EditorialTokens.light]),
          home: screen,
        ),
      ),
    );
    // The active-account future resolves on a microtask; give it a few frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('an embedded Communities tab builds no title bar of its own', (tester) async {
    await pumpScreen(tester, const CommunitiesScreen(embedded: true));
    expect(find.byType(AppBar), findsNothing, reason: 'the Communities tab stacked a second app bar');
    expect(find.byIcon(Icons.add_business_rounded), findsOneWidget,
        reason: 'the create action should survive the missing app bar');
  });

  testWidgets('an embedded Stories tab builds no title bar and keeps its actions', (tester) async {
    await pumpScreen(tester, const StoriesScreen(embedded: true));
    expect(find.byType(AppBar), findsNothing, reason: 'the Stories tab stacked a second app bar');
    expect(find.byIcon(Icons.add_a_photo_outlined), findsOneWidget);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
    expect(find.byIcon(Icons.edit_note_rounded), findsOneWidget);
  });

  testWidgets('outside the hub both screens keep their own title bar', (tester) async {
    await pumpScreen(tester, const CommunitiesScreen());
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Mega-Communities'), findsOneWidget);

    await pumpScreen(tester, const StoriesScreen());
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Status & Stories'), findsOneWidget);
  });

  testWidgets('the hub builds one title bar and passes the flag to its tabs', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, extensions: [EditorialTokens.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CommunitiesHubScreen()),
                  ),
                  child: const Text('open hub'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open hub'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(AppBar), findsOneWidget, reason: 'the hub should own the only title bar');
    expect(find.byTooltip('Back'), findsOneWidget, reason: 'the hub should own the only back arrow');
    expect(tester.widget<CommunitiesScreen>(find.byType(CommunitiesScreen)).embedded, isTrue,
        reason: 'the hub must pass embedded: true to its Communities tab');
  });
}
