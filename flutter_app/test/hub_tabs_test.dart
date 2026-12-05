import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Communities & Updates hub shows one title bar. Each tab used to build
/// its own AppBar under the hub's, so a second Back arrow appeared and tapping
/// it popped the whole hub instead of switching tabs.
void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    // The tabs build their own content only once an account is active.
    await db.accountsDao.upsertAndActivate(LocalAccountsCompanion.insert(
      uid: 'me',
      email: 'me@example.com',
      username: 'me',
      displayName: 'Yousef',
      publicKey: 'pk',
    ));
  });

  tearDown(() => db.close());

  Future<void> pumpHub(WidgetTester tester) async {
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
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // The tab body resolves its active-account future after the first frame;
    // without this the actions row is still behind the loading spinner.
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('every hub tab shows one title bar and one back arrow', (tester) async {
    await pumpHub(tester);

    for (final label in ['Communities', 'Groups', 'Stories']) {
      await openTab(tester, label);
      expect(find.byType(AppBar), findsOneWidget, reason: 'the $label tab stacked a second app bar');
      expect(find.byTooltip('Back'), findsOneWidget, reason: 'the $label tab added its own back arrow');
    }
  });

  testWidgets('the create actions stay reachable inside the hub', (tester) async {
    await pumpHub(tester);
    expect(find.byIcon(Icons.add_business_rounded), findsOneWidget);

    await openTab(tester, 'Stories');
    expect(find.byIcon(Icons.add_a_photo_outlined), findsOneWidget);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
    expect(find.byIcon(Icons.edit_note_rounded), findsOneWidget);
  });
}
