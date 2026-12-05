import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const conversationId = 'aaaaaaaa-0000-0000-0000-000000000001';
  const senderId = 'user-me';
  const peerId = 'user-peer';
  const messageId = '11111111-1111-1111-1111-111111111111';

  group('SupabaseChatService.buildMessageInsert', () {
    test('a direct message carries to_id, the other member', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        toId: peerId,
        type: 'text',
        body: 'hello',
      );

      expect(row['to_id'], peerId);
      expect(row['conversation_id'], conversationId);
      expect(row['sender_id'], senderId);
      expect(row['type'], 'text');
      expect(row['body'], 'hello');
    });

    test('a message with no recipient has no to_id key at all', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        type: 'text',
        body: 'group hello',
      );

      expect(row.containsKey('to_id'), isFalse);
    });

    test('an empty recipient is not written as an empty string', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        toId: '',
        type: 'text',
        body: 'hello',
      );

      expect(row.containsKey('to_id'), isFalse);
    });

    test('media and reply fields ride along unchanged', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        toId: peerId,
        type: 'image',
        body: 'caption',
        mediaUrl: 'chats/me/photo.jpg',
        fileName: 'photo.jpg',
        fileSizeBytes: 2048,
        durationMs: 3000,
        replyToId: messageId,
        metadata: const {'max_views': 1},
      );

      expect(row['media_key'], 'chats/me/photo.jpg');
      expect(row['file_name'], 'photo.jpg');
      expect(row['file_size_bytes'], 2048);
      expect(row['duration_ms'], 3000);
      expect(row['reply_to_id'], messageId);
      expect(row['metadata'], const {'max_views': 1});
    });

    test('a non-uuid reply id is dropped instead of failing the insert', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        toId: peerId,
        type: 'text',
        body: 'reply',
        replyToId: 'local-draft-7',
      );

      expect(row.containsKey('reply_to_id'), isFalse);
    });

    test('empty metadata is not sent', () {
      final row = SupabaseChatService.buildMessageInsert(
        conversationId: conversationId,
        senderId: senderId,
        toId: peerId,
        type: 'text',
        body: 'hello',
        metadata: const {},
      );

      expect(row.containsKey('metadata'), isFalse);
    });
  });

  group('a refused direct send is permanent, not transient', () {
    test('the database error name is recognised', () {
      expect(
        SupabaseChatService.isMissingRecipient(
          Exception('PostgrestException(message: direct_message_needs_recipient)'),
        ),
        isTrue,
      );
      expect(
        SupabaseChatService.isMissingRecipient(Exception('socket closed')),
        isFalse,
      );
    });

    test('the rejection reads as a sentence in both languages', () {
      const rejected = MessageRejectedException();
      expect(rejected.messageFor(false), contains('not sent'));
      expect(rejected.messageFor(true), contains('لم تُرسل'));
    });
  });

  group('SupabaseChatService.pickPeer', () {
    test('picks the member who is not me', () {
      final peer = SupabaseChatService.pickPeer(const [
        {'user_id': senderId},
        {'user_id': peerId},
      ], senderId);

      expect(peer, peerId);
    });

    test('never returns me, even when I am the only member', () {
      final peer = SupabaseChatService.pickPeer(const [
        {'user_id': senderId},
      ], senderId);

      expect(peer, isNull);
    });

    test('returns null for an empty membership', () {
      expect(SupabaseChatService.pickPeer(const [], senderId), isNull);
    });

    test('ignores rows without a usable uid', () {
      final peer = SupabaseChatService.pickPeer(const [
        {'user_id': ''},
        {'user_id': null},
        {'user_id': peerId},
      ], senderId);

      expect(peer, peerId);
    });
  });
}
