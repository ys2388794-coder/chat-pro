import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/chats/conversation_sync.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The account-level sync is the only path that brings a conversation the
/// other person started onto this device. It had no coverage at all, so these
/// tests pin the three things it must do: write the conversation, write the
/// message, and never lose what the device already has.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const me = 'user-me';
  const peer = 'user-peer';
  const remoteConv = '11111111-1111-1111-1111-111111111111';

  late AppDatabase db;
  late ConversationSyncService sync;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    sync = ConversationSyncService(db, SupabaseService());
  });

  tearDown(() async {
    await db.close();
  });

  Map<String, dynamic> messageRow({
    String id = 'msg-1',
    String sender = peer,
    String? to = me,
    String conversation = remoteConv,
    String body = 'hello',
    String type = 'text',
    String? deletedAt,
    String createdAt = '2026-12-23T10:00:00.000Z',
  }) =>
      <String, dynamic>{
        'id': id,
        'sender_id': sender,
        'to_id': to,
        'conversation_id': conversation,
        'body': body,
        'type': type,
        'deleted_at': deletedAt,
        'created_at': createdAt,
      };

  group('local conversation ids', () {
    test('a direct chat is keyed by the other person', () {
      expect(
        ConversationSyncService.localConversationId(
          kind: 'direct',
          remoteConversationId: remoteConv,
          peerUid: peer,
        ),
        peer,
      );
    });

    test('a group is keyed by grp_ plus the server id', () {
      expect(
        ConversationSyncService.localConversationId(
          kind: 'group',
          remoteConversationId: remoteConv,
        ),
        'grp_$remoteConv',
      );
    });

    test('a direct chat with no other member maps to nothing', () {
      expect(
        ConversationSyncService.localConversationId(
          kind: 'direct',
          remoteConversationId: remoteConv,
        ),
        '',
      );
    });
  });

  group('pull', () {
    test('a conversation created on the other phone appears in the list', () async {
      final outcome = await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {
            'id': remoteConv,
            'kind': 'direct',
            'title': '',
            'last_message_at': '2026-12-23T09:59:00.000Z',
          },
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );

      expect(outcome.created, 1);
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv, isNotNull);
      expect(conv!.kind, 'direct');
      expect(conv.lastMessageAt, isNotNull);
      // The thread and the archive mirror find the server row through this.
      final mapped = await db.settingsDao.getString('remote_conv_$peer');
      expect(mapped, remoteConv);
    });

    test('the peer name comes from the cached contact', () async {
      await db.contactsDao.upsertContact(
        ContactsCompanion.insert(
          ownerUid: me,
          peerUid: peer,
          username: 'peer',
          displayName: 'Peer Name',
          identityKey: 'key',
        ),
      );
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': ''},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.title, 'Peer Name');
    });

    test('a group keeps the server title and the grp_ id', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'group', 'title': 'Trip'},
        ],
        peerRows: const [],
      );
      final conv = await db.chatsDao.getConversation(me, 'grp_$remoteConv');
      expect(conv, isNotNull);
      expect(conv!.kind, 'group');
      expect(conv.title, 'Trip');
    });

    test('a second pull does not reset pins, unread or the local title', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': 'Server Title'},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );
      await db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: const Value(peer),
          ownerUid: const Value(me),
          kind: const Value('direct'),
          title: const Value('My Nickname'),
          unreadCount: const Value(3),
          isPinned: const Value(true),
        ),
      );

      final outcome = await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': 'Server Title'},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );

      expect(outcome.created, 0);
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.title, 'My Nickname');
      expect(conv.unreadCount, 3);
      expect(conv.isPinned, isTrue);
    });

    test('community conversations are left to their own screen', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'community', 'title': 'Channel'},
        ],
        peerRows: const [],
      );
      expect(await db.chatsDao.getConversation(me, 'grp_$remoteConv'), isNull);
    });
  });

  group('group push targets', () {
    test('every member but the sender gets one push', () {
      final targets = SupabaseChatService.groupPushTargets(
        memberUids: const ['a', 'b', 'c', 'a'],
        senderId: 'b',
      );
      expect(targets, ['a', 'c']);
    });

    test('an empty member id is not a recipient', () {
      expect(
        SupabaseChatService.groupPushTargets(
          memberUids: const ['', 'a'],
          senderId: 'me',
        ),
        ['a'],
      );
    });

    test('a huge group is capped instead of storming OneSignal', () {
      final members = [for (var i = 0; i < 500; i++) 'u$i'];
      final targets = SupabaseChatService.groupPushTargets(
        memberUids: members,
        senderId: 'me',
      );
      expect(targets, hasLength(SupabaseChatService.pushFanOutCap));
      expect(targets.first, 'u0');
    });

    test('a self-only conversation pushes to nobody', () {
      expect(
        SupabaseChatService.groupPushTargets(
          memberUids: const ['me'],
          senderId: 'me',
        ),
        isEmpty,
      );
    });
  });

  group('what the list shows for a conversation it just learned about', () {
    test('a nameless direct conversation never shows an internal id', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': ''},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.title, ConversationSyncService.unknownNameLabel);
      expect(conv.title, isNot(peer));
    });

    test('the placeholder is replaced once the name arrives', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': ''},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );
      await db.contactsDao.upsertContact(
        ContactsCompanion.insert(
          ownerUid: me,
          peerUid: peer,
          username: 'peer',
          displayName: 'Peer Name',
          identityKey: 'key',
        ),
      );
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'direct', 'title': ''},
        ],
        peerRows: [
          {'conversation_id': remoteConv, 'user_id': peer},
        ],
      );
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.title, 'Peer Name');
    });

    test('a group with no server title is still readable', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'group', 'title': ''},
        ],
        peerRows: const [],
      );
      final conv = await db.chatsDao.getConversation(me, 'grp_$remoteConv');
      expect(conv!.title, ConversationSyncService.untitledGroupLabel);
    });
  });

  group('rows that are not this user\'s are refused', () {
    test('a direct row addressed to someone else', () async {
      final stored = await sync.ingestMessage(
        uid: me,
        row: messageRow(to: 'someone-else'),
      );
      expect(stored, isFalse);
      expect(await db.messagesDao.getMessage(me, 'msg-1'), isNull);
    });

    test('a group row for a conversation with no membership here', () async {
      final stored = await sync.ingestMessage(
        uid: me,
        row: messageRow(to: null, body: 'not mine'),
      );
      expect(stored, isFalse);
      expect(await db.messagesDao.getMessage(me, 'msg-1'), isNull);
    });

    test('a group row for a conversation this device is in is accepted',
        () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'group', 'title': 'Trip'},
        ],
        peerRows: const [],
      );
      final stored = await sync.ingestMessage(
        uid: me,
        row: messageRow(to: null, body: 'mine'),
      );
      expect(stored, isTrue);
    });
  });

  group('an incoming message', () {
    test('lands in the thread, in the list, and counts as unread', () async {
      final stored = await sync.ingestMessage(uid: me, row: messageRow());
      expect(stored, isTrue);

      final messages = await db.messagesDao.watchMessages(me, peer).first;
      expect(messages, hasLength(1));
      expect(messages.single.body, 'hello');
      expect(messages.single.deliveryStatus, 'delivered');

      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.unreadCount, 1);
      expect(conv.lastMessagePreview, 'hello');
    });

    test('is not counted twice when its thread is on screen', () async {
      final stored = await sync.ingestMessage(
        uid: me,
        row: messageRow(),
        activeThreadId: peer,
      );
      expect(stored, isFalse);
      expect(await db.chatsDao.getConversation(me, peer), isNull);
    });

    test('a message I sent never raises my own unread', () async {
      await sync.ingestMessage(
        uid: me,
        row: messageRow(sender: me, to: peer, body: 'mine'),
      );
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.unreadCount, 0);
      expect(conv.lastMessagePreview, 'mine');
    });

    test('a group row goes to the group thread and counts as unread', () async {
      await sync.applySnapshot(
        uid: me,
        conversationRows: [
          {'id': remoteConv, 'kind': 'group', 'title': 'Trip'},
        ],
        peerRows: const [],
      );
      await sync.ingestMessage(
        uid: me,
        row: messageRow(to: null, body: 'group hi'),
      );
      final messages =
          await db.messagesDao.watchMessages(me, 'grp_$remoteConv').first;
      expect(messages.single.body, 'group hi');
      final conv = await db.chatsDao.getConversation(me, 'grp_$remoteConv');
      expect(conv!.unreadCount, 1);
    });

    test('from a blocked contact is dropped', () async {
      await db.contactsDao.upsertContact(
        ContactsCompanion.insert(
          ownerUid: me,
          peerUid: peer,
          username: 'peer',
          displayName: 'Peer',
          identityKey: 'key',
          isBlocked: const Value(true),
        ),
      );
      final stored = await sync.ingestMessage(uid: me, row: messageRow());
      expect(stored, isFalse);
      expect(await db.messagesDao.getMessage(me, 'msg-1'), isNull);
    });

    test('deleted for everyone turns the stored copy into a tombstone', () async {
      await sync.ingestMessage(uid: me, row: messageRow());
      await sync.ingestMessage(
        uid: me,
        row: messageRow(deletedAt: '2026-12-23T10:05:00.000Z', body: ''),
      );
      final message = await db.messagesDao.getMessage(me, 'msg-1');
      expect(message!.type, 'deleted');
      expect(message.body, isEmpty);
    });

    test('sealed to a key this device does not hold is stored as unreadable',
        () async {
      await sync.ingestMessage(
        uid: me,
        row: messageRow(body: 'e2ee:v1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'),
        keyOf: (_) async => null,
      );
      final message = await db.messagesDao.getMessage(me, 'msg-1');
      expect(message!.body, contains('Encrypted message'));
      // The raw envelope never reaches the bubble or the list preview.
      expect(message.body, isNot(contains('e2ee:v1:')));
    });

    test('never overwrites a copy the device can already read', () async {
      await sync.ingestMessage(uid: me, row: messageRow(body: 'readable'));
      final stored = await sync.ingestMessage(
        uid: me,
        row: messageRow(body: 'e2ee:v1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'),
        keyOf: (_) async => null,
      );
      expect(stored, isFalse);
      final message = await db.messagesDao.getMessage(me, 'msg-1');
      expect(message!.body, 'readable');
    });

    test('a photo shows as a photo in the list, not as an empty preview',
        () async {
      await sync.ingestMessage(
        uid: me,
        row: messageRow(type: 'image', body: ''),
      );
      final conv = await db.chatsDao.getConversation(me, peer);
      expect(conv!.lastMessagePreview, contains('Photo'));
    });
  });
}
