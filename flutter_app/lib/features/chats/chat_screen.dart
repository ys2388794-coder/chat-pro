import 'package:drift/drift.dart' show Value;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    this.conversationId = '',
    this.peerUid,
    this.title,
    this.avatar,
    this.kind,
  });

  final String conversationId;
  final String? peerUid;
  final String? title;
  final String? avatar;
  final String? kind;
  final String conversationId;
  final String? peerUid;
  final String? title;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _uuid = const Uuid();
  final List<Map<String, dynamic>> _sessionMessages = [];
  bool _sending = false;

  String get _targetUid =>
      (widget.peerUid != null && widget.peerUid!.isNotEmpty)
          ? widget.peerUid!
          : widget.conversationId;

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _sending) return;

    final myUser = FirebaseAuth.instance.currentUser;
    if (myUser == null || _targetUid.isEmpty) return;

    setState(() => _sending = true);
    _textController.clear();

    final msgId = _uuid.v4();
    final now = DateTime.now();

    try {
      final db = ref.read(appDatabaseProvider);
      final relay = ref.read(relayRepositoryProvider);

      await db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(msgId),
          ownerUid: Value(myUser.uid),
          conversationId: Value(_targetUid),
          senderUid: Value(myUser.uid),
          senderName: Value(myUser.displayName ?? 'Me'),
          type: const Value('text'),
          body: Value(text),
          deliveryStatus: const Value('sent'),
          createdAt: Value(now),
        ),
      );

      if (mounted) {
        setState(() {
          _sessionMessages.add({
            'id': msgId,
            'senderUid': myUser.uid,
            'body': text,
            'createdAt': now,
          });
        });
      }

      final peer = await relay.fetchAndCachePeerProfile(myUser.uid, _targetUid);
      final peerKey = peer?['identityKey'] as String? ?? '';
      if (peerKey.isNotEmpty) {
        await relay.sendEncryptedRelayMessage(
          myUid: myUser.uid,
          peerUid: _targetUid,
          peerPublicKey: peerKey,
          relayType: 'text',
          payload: {'msgType': 'text', 'body': text},
          customMessageId: msgId,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          (widget.title != null && widget.title!.isNotEmpty)
              ? widget.title!
              : (_targetUid.isNotEmpty ? _targetUid : 'Chat'),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _sessionMessages.isEmpty
                ? Center(
                    child: Text(
                      'End-to-end encrypted chat',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(12),
                    itemCount: _sessionMessages.length,
                    itemBuilder: (context, index) {
                      final msg = _sessionMessages[index];
                      final isMe = msg['senderUid'] == myUid;
                      return Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isMe
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(msg['body'] as String? ?? ''),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Message...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _sendMessage,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
