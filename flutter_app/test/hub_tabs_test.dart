import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/communities/communities_screen.dart';
import 'package:chat_pro/features/social/stories_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The Communities & Updates hub shows one title bar. Each tab used to build its
/// own AppBar under the hub's, so a second Back arrow appeared and tapping it
/// popped the whole hub instead of switching tabs.
///
/// Nothing here opens a database. Both screens ask their database for the active
/// account on mount, and Stories also asks for the active stories stream, so
/// [_StubDatabase] answers exactly those two questions and nothing else: no
/// drift executor, no live query, no shared fixture, and nothing to close in a
/// teardown. The assertions are structural, which is all the title-bar contract
/// needs.
void main() {
  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(_StubDatabase(_me))],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, extensions: [EditorialTokens.light]),
          home: screen,
        ),
      ),
    );
    // The account future completes on a microtask; two frames let the
    // FutureBuilder rebuild with the account, so the branch that decides the
    // title bar is actually built.
    await tester.pump();
    await tester.pump();
  }

  testWidgets('an embedded Communities tab builds no title bar and keeps its create action',
      (tester) async {
    await pumpScreen(tester, const CommunitiesScreen(embedded: true));
    expect(find.byType(AppBar), findsNothing,
        reason: 'the Communities tab stacked a second app bar');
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
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Communities')),
        findsOneWidget);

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
        overrides: [appDatabaseProvider.overrideWithValue(_StubDatabase(_me))],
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
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(AppBar), findsOneWidget, reason: 'the hub should own the only title bar');
    expect(find.byTooltip('Back'), findsOneWidget, reason: 'the hub should own the only back arrow');
    expect(tester.widget<CommunitiesScreen>(find.byType(CommunitiesScreen)).embedded, isTrue,
        reason: 'the hub must pass embedded: true to its Communities tab');
  });
}

/// The active account both screens read on mount. Only the columns the screens
/// look at are meaningful; the rest are drift's defaults filled in by hand.
final _me = LocalAccount(
  uid: 'me',
  email: 'me@example.com',
  username: 'me',
  displayName: 'Yousef',
  avatar: '🦊',
  publicKey: 'pk',
  isActive: true,
  lastUsedAt: DateTime(2026, 1, 1),
);

/// Answers the two questions the screens ask on mount and refuses the rest, so
/// a test that starts reaching for real data fails loudly instead of quietly
/// opening a database.
class _StubDatabase implements AppDatabase {
  _StubDatabase(this.account);

  final LocalAccount? account;

  late final AccountsDao _accounts = _StubAccountsDao(account);
  late final SocialDao _social = _StubSocialDao();

  @override
  AccountsDao get accountsDao => _accounts;

  @override
  SocialDao get socialDao => _social;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('appDatabase.${invocation.memberName} is not stubbed');
}

class _StubAccountsDao implements AccountsDao {
  _StubAccountsDao(this.account);

  final LocalAccount? account;

  @override
  Future<LocalAccount?> getActiveAccount() async => account;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('accountsDao.${invocation.memberName} is not stubbed');
}

class _StubSocialDao implements SocialDao {
  @override
  Stream<List<LocalStory>> watchActiveStories() => Stream<List<LocalStory>>.value(const <LocalStory>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('socialDao.${invocation.memberName} is not stubbed');
}
