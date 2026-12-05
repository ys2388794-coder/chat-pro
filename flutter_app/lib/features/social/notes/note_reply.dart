import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/supabase/supabase_chat_service.dart';
import '../friend_service.dart';

/// Result of [sendNoteReply]. 'sent_unsynced' means the reply WAS delivered but
/// the local copy could not be stored, so a retry would double-send.
enum NoteReplyResult { sent, sentUnsynced, failed, blocked, notFriends }

/// Sends a reply that starts from a note into the existing 1:1 chat with
/// [peerUid]. One path for everything in Notes that sends a message: the friend
/// sheet and the per-reactor reply on his own note both come through here.
///
/// It never creates a conversation of its own: [SupabaseChatService.
/// ensureDirectConversation] finds the existing direct conversation or, if there
/// is none yet, opens the one the chat screen would open. It is not called at
/// all for a blocked peer, and if the block lookup itself fails nothing is sent.
Future<NoteReplyResult> sendNoteReply({
  required WidgetRef ref,
  required LocalAccount me,
  required String peerUid,
  required String peerFallbackName,
  required String body,
}) async {
  final db = ref.read(appDatabaseProvider);

  Contact? peer;
  try {
    peer = await db.contactsDao.getContact(me.uid, peerUid);
  } catch (e) {
    debugPrint('notes reply: contact lookup failed, not sending: $e');
    return NoteReplyResult.failed;
  }
  if (peer != null && peer.isBlocked) return NoteReplyResult.blocked;

  // A reply opens a direct conversation, which needs a mutual friendship. Say so
  // instead of letting the insert fail as a generic error. If the check itself
  // fails, let the send try and report its own error.
  try {
    final status = await ref.read(friendServiceProvider).status(me.uid, peerUid);
    if (status != FriendStatus.friends) return NoteReplyResult.notFriends;
  } catch (_) {}

  Map<String, dynamic> sent;
  try {
    final chat = ref.read(supabaseChatServiceProvider);
    final convId = await chat.ensureDirectConversation(myUid: me.uid, peerUid: peerUid);
    sent = await chat.sendMessage(
      conversationId: convId,
      senderId: me.uid,
      type: 'text',
      body: body,
      notifyPeerUid: peerUid,
      senderName: me.displayName,
    );
  } catch (_) {
    return NoteReplyResult.failed;
  }

  try {
    await _mirrorSentReply(db, me, peer, peerUid, peerFallbackName, sent, body);
  } catch (e, st) {
    debugPrint('notes reply: sent to Supabase but local mirror failed: $e\n$st');
    return NoteReplyResult.sentUnsynced;
  }
  return NoteReplyResult.sent;
}

/// Mirrors a just-sent Supabase row into the local thread and chat list, the
/// same way ChatScreen does for its own sends (chat_screen.dart _storeRemoteRow).
Future<void> _mirrorSentReply(
  AppDatabase db,
  LocalAccount me,
  Contact? peer,
  String peerUid,
  String peerFallbackName,
  Map<String, dynamic> row,
  String fallbackBody,
) async {
  final created =
      DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();
  final body = row['body'] as String? ?? fallbackBody;

  await db.messagesDao.insertMessage(
    MessagesCompanion(
      id: Value(row['id'] as String),
      ownerUid: Value(me.uid),
      conversationId: Value(peerUid),
      senderUid: Value(me.uid),
      senderName: Value(me.displayName),
      type: const Value('text'),
      body: Value(body),
      metadataJson: Value(jsonEncode({'mediaUrl': row['media_key']})),
      replyToId: Value(row['reply_to_id'] as String?),
      deliveryStatus: const Value('sent'),
      createdAt: Value(created),
    ),
  );

  final existing = await db.chatsDao.getConversation(me.uid, peerUid);
  await db.chatsDao.upsertConversation(
    ConversationsCompanion(
      id: Value(peerUid),
      ownerUid: Value(me.uid),
      kind: const Value('direct'),
      title: Value(existing?.title ?? peer?.privateNickname ?? peer?.displayName ?? peerFallbackName),
      avatar: Value(existing?.avatar ?? peer?.avatar ?? ''),
      lastMessagePreview: Value(body),
      lastMessageAt: Value(created),
      unreadCount: Value(existing?.unreadCount ?? 0),
      isPinned: Value(existing?.isPinned ?? false),
      isLocked: Value(existing?.isLocked ?? false),
    ),
  );
  await db.contactsDao.recordDailyActivity(me.uid, peerUid, created);
}
