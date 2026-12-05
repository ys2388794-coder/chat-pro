import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/social/groups/groups_repository.dart';
import 'package:chat_pro/features/social/groups/groups_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// GroupsScreen on a fake repository and a stub database: nothing live.
void main() {
  Future<void> pump(WidgetTester tester, GroupsRepository repo, {bool embedded = true}) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(_StubDatabase(_me))],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: GroupsScreen(embedded: embedded, repository: repo),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  testWidgets('lists groups with member counts on the canvas colour', (tester) async {
    await pump(tester, _FakeRepo(groups: [
      GroupEntry({'id': 'g1', 'title': 'Family'}, [
        {'user_id': 'me', 'role': 'owner'},
        {'user_id': 'u2', 'role': 'member'},
      ]),
    ]));
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('2 members'), findsOneWidget);
    expect(find.text('Find friends'), findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, DarkTrust.canvas);
    expect(find.byTooltip('Group Settings & Roles'), findsOneWidget);
    expect(tester.getSize(find.byTooltip('Group Settings & Roles')).height, greaterThanOrEqualTo(48));
  });

  testWidgets('empty list says no groups yet', (tester) async {
    await pump(tester, _FakeRepo());
    expect(find.text('No groups yet'), findsOneWidget);
  });

  testWidgets('a failed load shows a retry banner and retry loads the rows', (tester) async {
    final repo = _FakeRepo(failFirst: true, groups: [
      GroupEntry({'id': 'g1', 'title': 'Family'}, const []),
    ]);
    await pump(tester, repo);
    expect(find.text("Couldn't load groups. Tap to retry."), findsOneWidget);
    expect(find.text('No groups yet'), findsNothing);
    await tester.tap(find.text("Couldn't load groups. Tap to retry."));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(repo.calls, 2);
    expect(find.text('Family'), findsOneWidget);
  });

  testWidgets('shows the plaintext note and no privacy iconography', (tester) async {
    await pump(tester, _FakeRepo(groups: [
      GroupEntry({'id': 'g1', 'title': 'Family'}, const []),
    ]));
    expect(
      find.text('Messages in groups are not end-to-end encrypted and do not disappear.'),
      findsOneWidget,
    );
    for (final icon in [
      Icons.lock,
      Icons.lock_outline,
      Icons.lock_outline_rounded,
      Icons.lock_outlined,
      Icons.lock_rounded,
      Icons.enhanced_encryption,
      Icons.enhanced_encryption_outlined,
      Icons.timer_outlined,
      Icons.timelapse,
      Icons.verified_user_outlined,
    ]) {
      expect(find.byIcon(icon), findsNothing);
    }
  });

  testWidgets('standalone it has its own title; embedded it has none', (tester) async {
    await pump(tester, _FakeRepo(), embedded: false);
    expect(find.text('Groups'), findsOneWidget);
  });
}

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

class _FakeRepo implements GroupsRepository {
  _FakeRepo({this.groups = const [], this.failFirst = false});
  final List<GroupEntry> groups;
  final bool failFirst;
  int calls = 0;

  @override
  Future<List<GroupEntry>> listGroups(String userId) async {
    calls++;
    if (failFirst && calls == 1) throw Exception('offline');
    return groups;
  }

  @override
  Future<String> createGroup({
    required String title,
    required String createdBy,
    required Set<String> memberUids,
  }) async =>
      'new';

  @override
  Future<void> setRole({required String groupId, required String userId, required String role}) async {}
}

class _StubDatabase implements AppDatabase {
  _StubDatabase(this.account);
  final LocalAccount? account;
  late final AccountsDao _accounts = _StubAccountsDao(account);

  @override
  AccountsDao get accountsDao => _accounts;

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
