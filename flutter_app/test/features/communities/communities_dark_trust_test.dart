import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/communities/communities_repository.dart';
import 'package:chat_pro/features/communities/communities_screen.dart';
import 'package:chat_pro/features/communities/community_detail_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Tab loading and channel rows, with a fake repository and a stub database:
/// no Supabase, no drift executor, nothing live.
void main() {
  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(_StubDatabase(_me))],
        child: MaterialApp(theme: ThemeData(useMaterial3: true), home: screen),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  group('Communities tab', () {
    testWidgets('loads communities from the repository and renders a row for each', (tester) async {
      final repo = _FakeRepo(communities: [
        {'id': 'c1', 'name': 'Cairo Devs', 'member_count': 120, 'description': 'Flutter talk'},
        {'id': 'c2', 'name': 'Book Club', 'member_count': 7},
      ]);
      await pump(tester, CommunitiesScreen(embedded: true, repository: repo));

      expect(repo.listCommunitiesCalls, 1);
      expect(find.text('Cairo Devs'), findsOneWidget);
      expect(find.text('120 / 5,000 · Flutter talk'), findsOneWidget);
      expect(find.text('Book Club'), findsOneWidget);
      expect(find.text('7 / 5,000 members'), findsOneWidget);
      expect(find.text('Your groups'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, DarkTrust.canvas);
    });

    testWidgets('an empty list shows the empty state, not an error', (tester) async {
      await pump(tester, CommunitiesScreen(embedded: true, repository: _FakeRepo()));
      expect(find.byType(CommunitiesEmptyState), findsOneWidget);
      expect(find.text("Couldn't load. Tap to retry."), findsNothing);
    });

    testWidgets('a failed load says so and a retry loads the rows', (tester) async {
      final repo = _FakeRepo(
        communities: [
          {'id': 'c1', 'name': 'Cairo Devs', 'member_count': 3},
        ],
        failFirst: true,
      );
      await pump(tester, CommunitiesScreen(embedded: true, repository: repo));
      expect(find.text("Couldn't load. Tap to retry."), findsOneWidget);
      expect(find.byType(CommunitiesEmptyState), findsNothing);

      await tester.tap(find.text("Couldn't load. Tap to retry."));
      await tester.pump();
      await tester.pump();
      expect(repo.listCommunitiesCalls, 2);
      expect(find.text('Cairo Devs'), findsOneWidget);
      expect(find.text("Couldn't load. Tap to retry."), findsNothing);
    });

    testWidgets('outside the hub it keeps its own app bar', (tester) async {
      await pump(tester, CommunitiesScreen(repository: _FakeRepo()));
      expect(find.byType(AppBar), findsOneWidget);
    });
  });

  group('Community channels', () {
    final community = {'id': 'c1', 'name': 'Cairo Devs', 'member_count': 120, 'description': 'Flutter talk'};

    testWidgets('renders one row per channel with the right kind line', (tester) async {
      final repo = _FakeRepo(channels: [
        {'id': 'a', 'name': 'Announcements', 'kind': 'announcement'},
        {'id': 'g', 'name': 'General', 'kind': 'discussion'},
      ]);
      await pump(tester, CommunityDetailScreen(community: community, repository: repo));

      expect(find.text('Announcements'), findsOneWidget);
      expect(find.text('Announcements · admins post'), findsOneWidget);
      expect(find.text('General'), findsOneWidget);
      expect(find.text('Group · open to members'), findsOneWidget);
      expect(find.byIcon(Icons.campaign_outlined), findsOneWidget);
      expect(find.byIcon(Icons.tag_outlined), findsOneWidget);
      expect(find.text('Join community'), findsOneWidget, reason: 'not a member yet');
    });

    testWidgets('a member sees no join button', (tester) async {
      final repo = _FakeRepo(channels: const [], member: true);
      await pump(tester, CommunityDetailScreen(community: community, repository: repo));
      expect(find.text('Join community'), findsNothing);
      expect(find.text('No groups yet'), findsOneWidget);
    });

    testWidgets('channel rows are at least 48dp tall', (tester) async {
      final repo = _FakeRepo(channels: [
        {'id': 'g', 'name': 'General', 'kind': 'discussion'},
      ]);
      await pump(tester, CommunityDetailScreen(community: community, repository: repo));
      expect(tester.getSize(find.text('General').first).height, greaterThan(0));
      final row = find.ancestor(of: find.text('General'), matching: find.byType(Container)).first;
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    });

    testWidgets('does not imply encryption or disappearing messages', (tester) async {
      final repo = _FakeRepo(channels: [
        {'id': 'g', 'name': 'General', 'kind': 'discussion'},
      ]);
      await pump(tester, CommunityDetailScreen(community: community, repository: repo));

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
        expect(find.byIcon(icon), findsNothing, reason: '$icon implies privacy these chats lack');
      }
      expect(find.textContaining('disappear', findRichText: true), findsOneWidget,
          reason: 'only the plaintext note may mention it, and it says they do not');
      expect(
        find.text('Messages in community groups are not end-to-end encrypted and do not disappear.'),
        findsOneWidget,
      );
    });

    testWidgets('a failed channel load shows a retry banner', (tester) async {
      final repo = _FakeRepo(failFirst: true, channels: [
        {'id': 'g', 'name': 'General', 'kind': 'discussion'},
      ]);
      await pump(tester, CommunityDetailScreen(community: community, repository: repo));
      expect(find.text("Couldn't load. Tap to retry."), findsOneWidget);
      await tester.tap(find.text("Couldn't load. Tap to retry."));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('General'), findsOneWidget);
    });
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

class _FakeRepo implements CommunitiesRepository {
  _FakeRepo({
    this.communities = const [],
    this.channels = const [],
    this.member = false,
    this.failFirst = false,
  });

  final List<Map<String, dynamic>> communities;
  final List<Map<String, dynamic>> channels;
  final bool member;
  final bool failFirst;
  int listCommunitiesCalls = 0;
  int listChannelsCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> listCommunities() async {
    listCommunitiesCalls++;
    if (failFirst && listCommunitiesCalls == 1) throw Exception('offline');
    return communities;
  }

  @override
  Future<List<Map<String, dynamic>>> listChannels(String communityId) async {
    listChannelsCalls++;
    if (failFirst && listChannelsCalls == 1) throw Exception('offline');
    return channels;
  }

  @override
  Future<bool> isMember(String communityId, String userId) async => member;

  @override
  Future<void> createCommunity({
    required String name,
    required String description,
    required String ownerId,
  }) async {}

  @override
  Future<void> join({
    required String communityId,
    required String userId,
    required int newMemberCount,
  }) async {}

  @override
  Future<void> createChannel(String communityId, String name) async {}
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
