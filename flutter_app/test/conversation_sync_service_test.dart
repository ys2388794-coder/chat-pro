import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/sync/conversation_sync_service.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory stand-in for Supabase.
class FakeRemote implements ConversationSyncRemote {
  final List<RemoteDirectConversation> conversations = [];
  final Map<String, List<Map<String, dynamic>>> messages = {};
  // conversationId -> peer uid for conversations the current user is a member of
  final Map<String, String> membership = {};
  void Function(Map<String, dynamic> row)? _onInsert;
  int liveLookups = 0;
  int cancelCalls = 0;
  int subscribeCalls = 0;
  int failSubscribeTimes = 0;

  @override
  Future<List<RemoteDirectConversation>> fetchDirectConversations(String myUid) async =>
      List.of(conversations);

  @override
  Future<RemoteDirectConversation?> fetchDirectConversation(
    String myUid,
    String conversationId,
  ) async {
    liveLookups++;
    final peer = membership[conversationId];
    if (peer == null) return null;
    return RemoteDirectConversation(conversationId: conversationId, peerUid: peer);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchRecentMessages(
    String conversationId, {
    int limit = 50,
  }) async =>
      List.of(messages[conversationId] ?? const []);

  @override
  Future<void Function()> subscribeToMessages(
    void Function(Map<String, dynamic> row) onInsert,
  ) async {
    subscribeCalls++;
    if (failSubscribeTimes > 0) {
      failSubscribeTimes--;
      throw Exception('backend not ready');
    }
    _onInsert = onInsert;
    return () async {
      cancelCalls++;
      _onInsert = null;
    };
  }

  void emit(Map<String, dynamic> row) => _onInsert?.call(row);
}

Map<String, dynamic> msg({
  required String id,
  required String conv,
  required String sender,
  String body = 'hello',
  String type = 'text',
  DateTime? at,
}) =>
    {
      'id': id,
      'conversation_id': conv,
      'sender_id': sender,
      'type': type,
      'body': body,
      'created_at': (at ?? DateTime.now().toUtc()).toIso8601String(),
    };

void main() {
  const me = 'user_b';
  const alice = 'user_a';
  const convAB = '00000000-0000-0000-0000-0000000000a1';

  late AppDatabase db;
  late FakeRemote remote;
  late ConversationSyncService service;
  var profileCalls = 0;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    remote = FakeRemote();
    profileCalls = 0;
    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion(
        uid: const Value(me),
        email: const Value('b@example.com'),
        username: const Value('bee'),
        displayName: const Value('Bee'),
        publicKey: const Value('pk'),
      ),
    );
    service = ConversationSyncService(
      db: db,
      remote: remote,
      fetchProfile: (myUid, peerUid) async {
        profileCalls++;
        // Same side effect as RelayRepository.fetchAndCachePeerProfile.
        await db.contactsDao.upsertContact(
          ContactsCompanion(
            ownerUid: Value(myUid),
            peerUid: Value(peerUid),
            username: const Value('alice'),
            displayName: const Value('Alice A'),
            avatar: const Value('🦊'),
            identityKey: const Value('ik'),
          ),
        );
        return {'uid': peerUid, 'displayName': 'Alice A', 'avatar': '🦊'};
      },
      refreshInterval: const Duration(hours: 1),
    );
  });

  tearDown(() async {
    service.dispose();
    await db.close();
  });

  test('live message in an unknown conversation creates the chat-list row', () async {
    remote.membership[convAB] = alice;
    await service.start(me);

    remote.emit(msg(id: 'm1', conv: convAB, sender: alice, body: 'hi Bee'));
    await service.idle;

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv, isNotNull);
    expect(conv!.title, 'Alice A');
    expect(conv.kind, 'direct');
    expect(conv.lastMessagePreview, 'hi Bee');
    expect(conv.unreadCount, 1);

    final stored = await (db.select(db.messages)
          ..where((t) => t.ownerUid.equals(me) & t.id.equals('m1')))
        .getSingle();
    expect(stored.conversationId, alice);
    expect(stored.senderUid, alice);
    expect(stored.deliveryStatus, 'delivered');
    expect(await db.settingsDao.getString('remote_conv_$alice'), convAB);
    expect(await db.contactsDao.getContact(me, alice), isNotNull);
  });

  test('the same row delivered twice is stored once and counted once', () async {
    remote.membership[convAB] = alice;
    await service.start(me);

    final row = msg(id: 'm1', conv: convAB, sender: alice);
    remote.emit(row);
    remote.emit(row);
    await service.idle;

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv!.unreadCount, 1);
    final all = await db.select(db.messages).get();
    expect(all.length, 1);
  });

  test('a message in a conversation the user is not a member of is ignored', () async {
    await service.start(me); // membership map is empty: nobody is "mine"

    remote.emit(msg(id: 'x1', conv: 'someone-elses-conversation', sender: 'user_c'));
    remote.emit(msg(id: 'x2', conv: 'someone-elses-conversation', sender: 'user_c'));
    await service.idle;

    expect(await db.select(db.conversations).get(), isEmpty);
    expect(await db.select(db.messages).get(), isEmpty);
    // negative answer is cached: only one membership lookup for that conversation
    expect(remote.liveLookups, 1);
  });

  test('my own message from another device does not add unread', () async {
    remote.membership[convAB] = alice;
    await service.start(me);

    remote.emit(msg(id: 'm1', conv: convAB, sender: me, body: 'sent elsewhere'));
    await service.idle;

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv, isNotNull);
    expect(conv!.unreadCount, 0);
    final stored = await (db.select(db.messages)..where((t) => t.id.equals('m1'))).getSingle();
    expect(stored.senderName, 'Bee');
    expect(stored.deliveryStatus, 'sent');
  });

  test('a message in the chat that is open on screen is not counted as unread', () async {
    remote.membership[convAB] = alice;
    await service.start(me);
    service.openChatPeerUid = alice;

    remote.emit(msg(id: 'm1', conv: convAB, sender: alice));
    await service.idle;

    expect((await db.chatsDao.getConversation(me, alice))!.unreadCount, 0);
  });

  test('first backfill creates rows from history and marks nothing unread', () async {
    final t0 = DateTime.now().toUtc().subtract(const Duration(days: 2));
    remote.conversations.add(const RemoteDirectConversation(conversationId: convAB, peerUid: alice));
    remote.messages[convAB] = [
      msg(id: 'h1', conv: convAB, sender: alice, body: 'old 1', at: t0),
      msg(id: 'h2', conv: convAB, sender: alice, body: 'old 2', at: t0.add(const Duration(minutes: 1))),
    ];

    await service.start(me);

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv!.lastMessagePreview, 'old 2');
    expect(conv.unreadCount, 0);
    expect((await db.select(db.messages).get()).length, 2);
    expect(await db.settingsDao.getString(ConversationSyncService.conversationCursorKey(me)), isNotNull);
  });

  test('a later backfill counts only messages newer than the last sync as unread', () async {
    remote.conversations.add(const RemoteDirectConversation(conversationId: convAB, peerUid: alice));
    remote.messages[convAB] = [
      msg(id: 'h1', conv: convAB, sender: alice, at: DateTime.now().toUtc().subtract(const Duration(days: 1))),
    ];
    await service.start(me); // first sync sets the cursor, h1 is not unread
    expect((await db.chatsDao.getConversation(me, alice))!.unreadCount, 0);

    // A message arrives while the app was closed (no live event), then a refresh runs.
    remote.messages[convAB]!.add(
      msg(id: 'h2', conv: convAB, sender: alice, body: 'while you were away',
          at: DateTime.now().toUtc().add(const Duration(seconds: 5))),
    );
    await service.refresh();

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv!.unreadCount, 1);
    expect(conv.lastMessagePreview, 'while you were away');
  });

  test('existing local state (pin, title, unread) is preserved', () async {
    await db.contactsDao.upsertContact(
      ContactsCompanion(
        ownerUid: const Value(me),
        peerUid: const Value(alice),
        username: const Value('alice'),
        displayName: const Value('Alice A'),
        privateNickname: const Value('Ally'),
        identityKey: const Value('ik'),
      ),
    );
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: const Value(alice),
        ownerUid: const Value(me),
        title: const Value('My custom title'),
        isPinned: const Value(true),
        isMuted: const Value(true),
        unreadCount: const Value(2),
        lastMessagePreview: const Value('earlier'),
        lastMessageAt: Value(DateTime.now().subtract(const Duration(hours: 1))),
      ),
    );
    remote.membership[convAB] = alice;
    await service.start(me);

    remote.emit(msg(id: 'm9', conv: convAB, sender: alice, body: 'new one'));
    await service.idle;

    final conv = (await db.chatsDao.getConversation(me, alice))!;
    expect(conv.title, 'My custom title');
    expect(conv.isPinned, isTrue);
    expect(conv.isMuted, isTrue);
    expect(conv.unreadCount, 3);
    expect(conv.lastMessagePreview, 'new one');
    expect(profileCalls, 0); // contact and conversation both existed: no profile fetch
  });

  test('an older message does not move the conversation preview backwards', () async {
    remote.membership[convAB] = alice;
    await service.start(me);
    final now = DateTime.now().toUtc();
    remote.emit(msg(id: 'm2', conv: convAB, sender: alice, body: 'newer', at: now));
    remote.emit(msg(id: 'm1', conv: convAB, sender: alice, body: 'older', at: now.subtract(const Duration(minutes: 5))));
    await service.idle;

    final conv = (await db.chatsDao.getConversation(me, alice))!;
    expect(conv.lastMessagePreview, 'newer');
    expect((await db.select(db.messages).get()).length, 2);
  });

  test('a failed subscription at startup is retried on the next refresh', () async {
    remote.membership[convAB] = alice;
    remote.failSubscribeTimes = 1;
    await service.start(me);
    expect(remote.subscribeCalls, 1);

    await service.refresh();
    expect(remote.subscribeCalls, 2);

    remote.emit(msg(id: 'm1', conv: convAB, sender: alice));
    await service.idle;
    expect(await db.chatsDao.getConversation(me, alice), isNotNull);
  });

  test('stop() cancels the live subscription and ignores later rows', () async {
    remote.membership[convAB] = alice;
    await service.start(me);
    service.stop();

    expect(remote.cancelCalls, 1);
    remote.emit(msg(id: 'late', conv: convAB, sender: alice)); // no-op: subscription is gone
    await service.idle;
    expect(await db.select(db.messages).get(), isEmpty);
  });

  test('profile lookup failure falls back to a generic title instead of dropping the message', () async {
    final failing = ConversationSyncService(
      db: db,
      remote: remote,
      fetchProfile: (_, __) async => throw Exception('offline'),
      refreshInterval: const Duration(hours: 1),
    );
    addTearDown(failing.dispose);
    remote.membership[convAB] = alice;
    await failing.start(me);

    remote.emit(msg(id: 'm1', conv: convAB, sender: alice));
    await failing.idle;

    final conv = await db.chatsDao.getConversation(me, alice);
    expect(conv, isNotNull);
    expect(conv!.title, 'Chat');
  });
}
