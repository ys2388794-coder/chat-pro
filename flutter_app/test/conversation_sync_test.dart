import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/network/relay_retry_policy.dart';
import 'package:chat_pro/core/sync/conversation_sync_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bug these tests guard: a chat opened on the sender's phone did not
/// exist on the receiver's phone until that person opened the same thread by
/// hand. The local row is what the list reads, so the row the sync service
/// builds from server data has to be right the first time.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Map<String, dynamic> message({
    String type = 'text',
    String body = 'هاي',
    String sender = 'peer-uid',
    String createdAt = '2026-12-18T18:30:00Z',
  }) =>
      {
        'id': 'm1',
        'sender_id': sender,
        'type': type,
        'body': body,
        'created_at': createdAt,
      };

  test('a chat the server knows and this phone does not becomes a visible row',
      () async {
    await db.chatsDao.upsertConversation(
      directConversationCompanion(
        ownerUid: 'me',
        peerUid: 'peer-uid',
        profile: {'display_name': 'Mona', 'avatar_url': '🦊'},
        lastMessage: message(),
        existing: null,
        unreadCount: 1,
      ),
    );

    final rows = await db.chatsDao.watchConversations('me').first;
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.id, 'peer-uid');
    expect(row.title, 'Mona');
    expect(row.avatar, '🦊');
    expect(row.kind, 'direct');
    expect(row.lastMessagePreview, 'هاي');
    expect(row.unreadCount, 1);
    expect(row.lastMessageAt!.isUtc, isFalse,
        reason: 'the list sorts on local time, like every other write');
    expect(row.lastMessageAt!.toUtc(), DateTime.utc(2026, 12, 18, 18, 30));
  });

  test('an existing chat keeps its nickname, pin, lock, mute and unread count',
      () async {
    await db.chatsDao.upsertConversation(ConversationsCompanion.insert(
      id: 'peer-uid',
      ownerUid: 'me',
      title: 'Mona 💛',
      avatar: const Value('🦊'),
      isPinned: const Value(true),
      isLocked: const Value(true),
      isMuted: const Value(true),
      unreadCount: const Value(4),
    ));
    final existing = await db.chatsDao.getConversation('me', 'peer-uid');

    await db.chatsDao.upsertConversation(
      directConversationCompanion(
        ownerUid: 'me',
        peerUid: 'peer-uid',
        profile: {'display_name': 'Mona Server', 'avatar_url': '🐱'},
        lastMessage: message(body: 'رسالة جديدة'),
        existing: existing,
        unreadCount: existing!.unreadCount,
      ),
    );

    final row = (await db.chatsDao.getConversation('me', 'peer-uid'))!;
    expect(row.title, 'Mona 💛', reason: 'a private nickname wins');
    expect(row.avatar, '🦊');
    expect(row.isPinned, isTrue);
    expect(row.isLocked, isTrue);
    expect(row.isMuted, isTrue);
    expect(row.unreadCount, 4);
    expect(row.lastMessagePreview, 'رسالة جديدة');
  });

  test('a fallback title and avatar are used when the profile is missing',
      () async {
    await db.chatsDao.upsertConversation(
      directConversationCompanion(
        ownerUid: 'me',
        peerUid: 'peer-uid',
        profile: null,
        lastMessage: message(),
        existing: null,
        unreadCount: 2,
      ),
    );
    final row = (await db.chatsDao.getConversation('me', 'peer-uid'))!;
    expect(row.title, 'Chat');
    expect(row.avatar, '💬');
    expect(row.unreadCount, 2);
  });

  test('media previews read like the ones the app already shows', () {
    expect(conversationPreviewFor(message(type: 'voice')), '🎤 Voice message');
    expect(conversationPreviewFor(message(type: 'image')), '📷 Photo');
    expect(conversationPreviewFor(message(type: 'file', body: 'cv.pdf')),
        '📎 File attachment');
    expect(conversationPreviewFor(message(type: 'location')), '📍 Live location');
    expect(conversationPreviewFor(message(body: 'تمام')), 'تمام');
    expect(conversationPreviewFor(null), '');
    final long = 'x' * 200;
    expect(conversationPreviewFor(message(body: long)).length, 91);
  });

  test('server timestamps are parsed and unreadable ones are refused', () {
    expect(conversationTimeFrom('2026-12-18T18:30:00Z')!.toUtc(),
        DateTime.utc(2026, 12, 18, 18, 30));
    expect(conversationTimeFrom(null), isNull);
    expect(conversationTimeFrom('not a date'), isNull);
    expect(conversationTimeFrom(12), isNull);
  });

  group('relay retry', () {
    test('retries a bounded number of times with growing delays', () {
      expect(RelayRetryPolicy.shouldRetry(0), isTrue);
      expect(RelayRetryPolicy.shouldRetry(RelayRetryPolicy.maxAttempts), isFalse);
      expect(RelayRetryPolicy.delayAfter(0), const Duration(seconds: 5));
      expect(RelayRetryPolicy.delayAfter(1), const Duration(seconds: 5));
      expect(RelayRetryPolicy.delayAfter(2),
          greaterThan(RelayRetryPolicy.delayAfter(1)));
      expect(
        RelayRetryPolicy.delayAfter(RelayRetryPolicy.maxAttempts),
        const Duration(seconds: 600),
      );
    });
  });
}
