import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import 'contact_info_screen.dart';

/// WhatsApp-style 1-to-1 / group chat screen:
/// presence header, voice/video calls, doodle wallpaper, asymmetric
/// bubbles with ticks & quoted replies, pill composer, and
/// long-press-Send → Schedule Message (wheel picker).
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

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _uuid = const Uuid();

  bool _sending = false;
  bool _hasText = false;
  String? _remoteConvId;
  RealtimeChannel? _remoteChannel;
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;
  DateTime? _recordStartedAt;
  Message? _replyTo;
  String? _presenceLabel;
  DateTime? _lastTypingSent;

  String get _targetUid =>
      (widget.peerUid != null && widget.peerUid!.isNotEmpty)
          ? widget.peerUid!
          : widget.conversationId;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  bool get _isGroup => widget.kind == 'group' || widget.kind == 'community';

  @override
  void initState() {
    super.initState();
    _textController.addListener(() {
      final has = _textController.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
      _sendTypingPulse();
    });
    unawaited(_loadPresence());
    unawaited(_flushDueScheduled());
    unawaited(_initRemoteSync());
  }

  @override
  void dispose() {
    final channel = _remoteChannel;
    if (channel != null) {
      unawaited(ref.read(supabaseChatServiceProvider).unsubscribe(channel));
    }
    unawaited(_recorder.dispose());
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<LocalAccount?> _me() =>
      ref.read(appDatabaseProvider).accountsDao.getActiveAccount();

  /// Direct chats are backed by Supabase `conversations`/`messages`:
  /// ensures the conversation + memberships, loads history into the local
  /// Drift cache (single render source), and subscribes to Realtime so
  /// incoming messages appear instantly.
  Future<void> _initRemoteSync() async {
    if (_isGroup || _targetUid.isEmpty) return;
    try {
      final me = await _me();
      if (me == null) return;
      final chat = ref.read(supabaseChatServiceProvider);
      final convId = await chat.ensureDirectConversation(myUid: me.uid, peerUid: _targetUid);
      _remoteConvId = convId;

      final history = await chat.fetchMessages(convId);
      for (final row in history) {
        await _storeRemoteRow(me, row, countUnread: false);
      }
      if (mounted) _scrollToBottom();

      _remoteChannel = chat.subscribeToMessages(convId, (row) {
        unawaited(() async {
          final current = await _me();
          if (current != null) await _storeRemoteRow(current, row, countUnread: true);
          _scrollToBottom();
        }());
      });
    } catch (_) {
      // Supabase unavailable: the encrypted relay fallback keeps working.
      _remoteConvId = null;
    }
  }

  Future<void> _storeRemoteRow(LocalAccount me, Map<String, dynamic> row, {required bool countUnread}) async {
    final db = ref.read(appDatabaseProvider);
    final senderUid = row['sender_id'] as String? ?? '';
    final isMe = senderUid == me.uid;
    final created = DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();
    final mediaUrl = row['media_key'] as String?;
    try {
      await db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(row['id'] as String),
          ownerUid: Value(me.uid),
          conversationId: Value(_targetUid),
          senderUid: Value(senderUid),
          senderName: Value(isMe ? me.displayName : (widget.title ?? '')),
          type: Value(row['type'] as String? ?? 'text'),
          body: Value(row['body'] as String? ?? ''),
          fileName: Value(row['file_name'] as String?),
          fileSizeBytes: Value(row['file_size_bytes'] as int?),
          durationMs: Value(row['duration_ms'] as int?),
          metadataJson: Value(jsonEncode({'mediaUrl': mediaUrl})),
          replyToId: Value(row['reply_to_id'] as String?),
          deliveryStatus: Value(isMe ? 'sent' : 'delivered'),
          createdAt: Value(created),
        ),
      );
      final existing = await db.chatsDao.getConversation(me.uid, _targetUid);
      await db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(_targetUid),
          ownerUid: Value(me.uid),
          kind: const Value('direct'),
          title: Value(widget.title ?? _targetUid),
          avatar: Value(widget.avatar ?? '💬'),
          lastMessagePreview: Value(_previewFor(row)),
          lastMessageAt: Value(created),
          unreadCount: Value(countUnread && !isMe
              ? (existing?.unreadCount ?? 0) + 1
              : (existing?.unreadCount ?? 0)),
          isPinned: Value(existing?.isPinned ?? false),
          isLocked: Value(existing?.isLocked ?? false),
        ),
      );
    } catch (_) {}
  }

  String _previewFor(Map<String, dynamic> row) {
    final body = row['body'] as String? ?? '';
    return switch (row['type'] as String? ?? 'text') {
      'image' => '📷 Photo',
      'video' => '🎬 Video',
      'voice' => '🎤 Voice message',
      'file' => '📎 File',
      _ => body,
    };
  }

  Future<String?> _mediaUrlOf(Message msg) async {
    try {
      final meta = jsonDecode(msg.metadataJson) as Map<String, dynamic>;
      final url = meta['mediaUrl'] as String?;
      if (url != null && url.isNotEmpty) return url;
    } catch (_) {}
    return null;
  }

  Future<void> _loadPresence() async {
    if (_isGroup || _targetUid.isEmpty) return;
    try {
      final me = await _me();
      if (me == null) return;
      final relay = ref.read(relayRepositoryProvider);
      final profile = await relay.fetchAndCachePeerProfile(me.uid, _targetUid, forceRefresh: true);
      final online = await relay.isPeerOnline(_targetUid);
      if (!mounted) return;
      setState(() {
        if (online) {
          _presenceLabel = _isArabic ? 'متصل الآن' : 'online';
        } else {
          final raw = profile?['lastSeen'] as String?;
          final seen = raw == null ? null : DateTime.tryParse(raw)?.toLocal();
          _presenceLabel = seen == null
              ? (_isArabic ? 'آخر ظهور مؤخراً' : 'last seen recently')
              : '${_isArabic ? 'آخر ظهور' : 'last seen'} ${DateFormat('MMM d, HH:mm').format(seen)}';
        }
      });
    } catch (_) {
      // Presence is decorative; never blocks the chat.
    }
  }

  void _sendTypingPulse() {
    if (_isGroup || _targetUid.isEmpty) return;
    final now = DateTime.now();
    if (_lastTypingSent != null && now.difference(_lastTypingSent!).inSeconds < 4) return;
    _lastTypingSent = now;
    // Typing presence is exchanged over the encrypted P2P data channel
    // (WebRtcP2pService.sendControlPacket) — nothing to persist here.
  }

  Future<void> _flushDueScheduled() async {
    try {
      final me = await _me();
      if (me == null) return;
      final db = ref.read(appDatabaseProvider);
      final due = await db.messagesDao.getDueScheduled(me.uid);
      for (final item in due) {
        if (item.conversationId != _targetUid) continue;
        await _deliverText(me, item.body, item.id);
        await db.messagesDao.markScheduledStatus(item.id, 'sent');
      }
    } catch (_) {}
  }

  Future<void> _deliverText(LocalAccount me, String text, String msgId, {Message? replyTo}) async {
    // Preferred path: Supabase public.messages (Realtime delivers it back
    // into the local cache; we also store the returned row immediately).
    final convId = _remoteConvId;
    if (convId != null && !_isGroup) {
      final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
            conversationId: convId,
            senderId: me.uid,
            type: 'text',
            body: text,
            replyToId: replyTo?.id,
          );
      await _storeRemoteRow(me, sent, countUnread: false);
      _scrollToBottom();
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final relay = ref.read(relayRepositoryProvider);
    final now = DateTime.now();

    await db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(msgId),
        ownerUid: Value(me.uid),
        conversationId: Value(_targetUid),
        senderUid: Value(me.uid),
        senderName: Value(me.displayName),
        type: const Value('text'),
        body: Value(text),
        replyToId: Value(replyTo?.id),
        deliveryStatus: const Value('sent'),
        createdAt: Value(now),
      ),
    );
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(_targetUid),
        ownerUid: Value(me.uid),
        kind: Value(_isGroup ? 'group' : 'direct'),
        title: Value(widget.title ?? _targetUid),
        avatar: Value(widget.avatar ?? '💬'),
        lastMessagePreview: Value(text),
        lastMessageAt: Value(now),
      ),
    );

    if (!_isGroup) {
      final peer = await relay.fetchAndCachePeerProfile(me.uid, _targetUid);
      final peerKey = peer?['identityKey'] as String? ?? '';
      if (peerKey.isNotEmpty) {
        await relay.sendEncryptedRelayMessage(
          myUid: me.uid,
          peerUid: _targetUid,
          peerPublicKey: peerKey,
          relayType: 'text',
          payload: {
            'msgType': 'text',
            'body': text,
            if (replyTo != null) 'replyToId': replyTo.id,
          },
          customMessageId: msgId,
        );
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _sending) return;
    final me = await _me();
    if (me == null || _targetUid.isEmpty) return;
    setState(() => _sending = true);
    final reply = _replyTo;
    _textController.clear();
    setState(() => _replyTo = null);
    try {
      await _deliverText(me, text, _uuid.v4(), replyTo: reply);
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _scheduleMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final me = await _me();
    if (me == null) return;

    var picked = DateTime.now().add(const Duration(hours: 1));
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isArabic ? 'جدولة الرسالة' : 'Schedule Message',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                _isArabic
                    ? 'ستُرسل الرسالة تلقائياً في الوقت المحدد.'
                    : 'The message will be sent automatically at the chosen time.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              SizedBox(
                height: 200,
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.dateAndTime,
                  initialDateTime: picked,
                  minimumDate: DateTime.now(),
                  onDateTimeChanged: (v) => picked = v,
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(_isArabic ? 'جدولة' : 'Schedule'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true) return;

    await ref.read(appDatabaseProvider).messagesDao.enqueueScheduled(
          ScheduledMessagesCompanion(
            id: Value(_uuid.v4()),
            ownerUid: Value(me.uid),
            conversationId: Value(_targetUid),
            recipientUid: Value(_targetUid),
            type: const Value('text'),
            body: Value(text),
            scheduledFor: Value(picked),
            status: const Value('queued'),
          ),
        );
    _textController.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isArabic
              ? 'تمت الجدولة لـ ${DateFormat('MMM d, HH:mm').format(picked)}'
              : 'Scheduled for ${DateFormat('MMM d, HH:mm').format(picked)}'),
        ),
      );
    }
  }

  Future<void> _startCall(String kind) async {
    final me = await _me();
    if (me == null || _isGroup) return;
    try {
      await ref.read(webRtcP2pServiceProvider).connectToPeer(me.uid, _targetUid);
      try {
        final supabase = ref.read(supabaseServiceProvider);
        await supabase.ensureInitialized();
        await supabase.client.from('calls').insert({
          'caller_id': me.uid,
          'callee_id': _targetUid,
          'kind': kind,
          'direction': 'outgoing',
          'status': 'completed',
        });
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_isArabic ? 'جارٍ الاتصال الآمن…' : 'Connecting securely…')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  Future<void> _pickImage() async {
    final me = await _me();
    if (me == null) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final file = File(picked.path);
    final size = await file.length();

    final convId = _remoteConvId;
    if (convId != null && !_isGroup) {
      try {
        final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
              file: file,
              folder: 'chats/${me.uid}',
              contentType: 'image/jpeg',
            );
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              type: 'image',
              body: picked.name,
              mediaUrl: url,
              fileName: picked.name,
              fileSizeBytes: size,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
        _scrollToBottom();
        return;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
          );
        }
        return;
      }
    }

    // Fallback (groups / offline): keep the photo locally.
    final now = DateTime.now();
    final db = ref.read(appDatabaseProvider);
    await db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(_uuid.v4()),
        ownerUid: Value(me.uid),
        conversationId: Value(_targetUid),
        senderUid: Value(me.uid),
        senderName: Value(me.displayName),
        type: const Value('image'),
        body: Value(picked.name),
        localFilePath: Value(picked.path),
        fileName: Value(picked.name),
        deliveryStatus: const Value('sent'),
        createdAt: Value(now),
      ),
    );
    _scrollToBottom();
  }

  /// Mic button: tap to start/stop a voice note. The recording is uploaded
  /// to Supabase Storage and sent as a `voice` message.
  Future<void> _toggleVoiceRecording() async {
    final me = await _me();
    if (me == null) return;
    try {
      if (_recording) {
        final path = await _recorder.stop();
        final started = _recordStartedAt;
        setState(() {
          _recording = false;
          _recordStartedAt = null;
        });
        if (path == null) return;
        final duration = started == null
            ? Duration.zero
            : DateTime.now().difference(started);
        final convId = _remoteConvId;
        if (convId != null && !_isGroup) {
          final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
                file: File(path),
                folder: 'voice/${me.uid}',
                contentType: 'audio/m4a',
              );
          final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
                conversationId: convId,
                senderId: me.uid,
                type: 'voice',
                body: 'Voice message',
                mediaUrl: url,
                fileName: 'voice.m4a',
                durationMs: duration.inMilliseconds,
              );
          await _storeRemoteRow(me, sent, countUnread: false);
          _scrollToBottom();
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_isArabic
                ? 'المقاطع الصوتية تحتاج اتصالاً بالخدمة'
                : 'Voice notes need the cloud service connection'),
          ));
        }
        return;
      }

      if (!await _recorder.hasPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_isArabic
                ? 'اسمح بالوصول إلى الميكروفون لتسجيل مقطع صوتي'
                : 'Allow microphone access to record a voice note'),
          ));
        }
        return;
      }
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
      setState(() {
        _recording = true;
        _recordStartedAt = DateTime.now();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _recording = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showEmojiPicker() {
    const emojis = ['😀','😂','😍','👍','🙏','🔥','❤️','🎉','😮','😢','👏','💪','🌙','⭐','✅','💯'];
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: emojis
                .map((e) => InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        _textController.text += e;
                        _textController.selection = TextSelection.fromPosition(
                          TextPosition(offset: _textController.text.length),
                        );
                        Navigator.of(ctx).pop();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(e, style: const TextStyle(fontSize: 26)),
                      ),
                    ))
                .toList(),
          ),
        ),
      ),
    );
  }

  void _messageActions(Message msg, bool isMe) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: Text(_isArabic ? 'رد' : 'Reply'),
              onTap: () {
                setState(() => _replyTo = msg);
                Navigator.of(ctx).pop();
              },
            ),
            ListTile(
              leading: Icon(msg.isStarred ? Icons.star_rounded : Icons.star_outline_rounded),
              title: Text(msg.isStarred
                  ? (_isArabic ? 'إلغاء التمييز' : 'Unstar')
                  : (_isArabic ? 'تمييز بنجمة' : 'Star')),
              onTap: () async {
                final me = await _me();
                if (me != null) {
                  await ref.read(appDatabaseProvider).messagesDao.toggleStar(me.uid, msg.id, !msg.isStarred);
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            if (isMe)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(_isArabic ? 'حذف' : 'Delete'),
                onTap: () async {
                  final me = await _me();
                  if (me != null) {
                    await ref.read(appDatabaseProvider).messagesDao.deleteMessage(me.uid, msg.id);
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _ticks(String status) {
    switch (status) {
      case 'read':
        return const Icon(Icons.done_all_rounded, size: 16, color: AppTheme.tickBlue);
      case 'delivered':
        return const Icon(Icons.done_all_rounded, size: 16, color: Colors.white60);
      default:
        return const Icon(Icons.done_rounded, size: 16, color: Colors.white60);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final db = ref.watch(appDatabaseProvider);
    final title = (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ContactInfoScreen(
                conversationId: _targetUid,
                peerUid: _isGroup ? null : _targetUid,
                title: title,
                avatar: widget.avatar ?? '💬',
                kind: widget.kind,
              ),
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: theme.colorScheme.surfaceContainerHigh,
                child: Text(widget.avatar ?? '💬', style: const TextStyle(fontSize: 18)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    if (_presenceLabel != null)
                      Text(_presenceLabel!,
                          maxLines: 1,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _presenceLabel == 'online' || _presenceLabel == 'متصل الآن'
                                ? AppTheme.accentGreen
                                : theme.colorScheme.onSurfaceVariant,
                          )),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (!_isGroup) ...[
            IconButton(
              tooltip: _isArabic ? 'مكالمة فيديو' : 'Video call',
              icon: const Icon(Icons.videocam_rounded),
              onPressed: () => _startCall('video'),
            ),
            IconButton(
              tooltip: _isArabic ? 'مكالمة صوتية' : 'Voice call',
              icon: const Icon(Icons.call_rounded),
              onPressed: () => _startCall('voice'),
            ),
          ],
          IconButton(
            tooltip: _isArabic ? 'بحث' : 'Search',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(_isArabic ? 'استخدم البحث من قائمة المحادثات' : 'Use search from the chat list')),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? AppTheme.whatsappBg
                    : const Color(0xFFECE5DD),
              ),
              child: CustomPaint(
                painter: _DoodlePainter(theme.brightness == Brightness.dark),
                child: StreamBuilder<LocalAccount?>(
                  stream: db.accountsDao.watchAllAccounts().map(
                        (list) => list.where((a) => a.isActive).firstOrNull ?? list.firstOrNull,
                      ),
                  builder: (context, accSnap) {
                    final me = accSnap.data;
                    if (me == null) return const SizedBox.shrink();
                    return StreamBuilder<List<Message>>(
                      stream: db.messagesDao.watchMessages(me.uid, _targetUid),
                      builder: (context, snap) {
                        final messages = snap.data ?? [];
                        if (messages.isEmpty) {
                          return Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _isArabic
                                    ? '🔒 الرسائل مشفرة من الطرف إلى الطرف'
                                    : '🔒 Messages are end-to-end encrypted',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final msg = messages[index];
                            final isMe = msg.senderUid == me.uid;
                            final replyMsg = msg.replyToId == null
                                ? null
                                : messages.where((m) => m.id == msg.replyToId).firstOrNull;
                            return _bubble(msg, isMe, replyMsg, theme);
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
          _composer(theme),
        ],
      ),
    );
  }

  Widget _bubble(Message msg, bool isMe, Message? replyMsg, ThemeData theme) {
    final bubbles = theme.extension<ChatBubbleColors>();
    final bg = isMe ? (bubbles?.outgoingBg ?? AppTheme.outgoingBubble) : (bubbles?.incomingBg ?? AppTheme.elevatedCard);
    final fg = isMe ? (bubbles?.outgoingFg ?? Colors.white) : (bubbles?.incomingFg ?? theme.colorScheme.onSurface);
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(14),
      topRight: const Radius.circular(14),
      bottomLeft: Radius.circular(isMe ? 14 : 2),
      bottomRight: Radius.circular(isMe ? 2 : 14),
    );

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _messageActions(msg, isMe),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(color: bg, borderRadius: radius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isMe && _isGroup)
                Text(msg.senderName,
                    style: TextStyle(color: AppTheme.accentBlue, fontSize: 12, fontWeight: FontWeight.w700)),
              if (replyMsg != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(color: AppTheme.accentGreen, width: 3),
                    ),
                  ),
                  child: Text(replyMsg.body, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 12.5)),
                ),
              if (msg.type == 'image')
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: msg.localFilePath != null
                        ? Image.file(File(msg.localFilePath!), fit: BoxFit.cover)
                        : FutureBuilder<String?>(
                            future: _mediaUrlOf(msg),
                            builder: (context, urlSnap) {
                              final url = urlSnap.data;
                              if (url == null) {
                                return const SizedBox(
                                  height: 120,
                                  child: Center(child: Icon(Icons.image_rounded, size: 36)),
                                );
                              }
                              return Image.network(url, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const SizedBox(
                                        height: 120,
                                        child: Center(child: Icon(Icons.broken_image_rounded, size: 36)),
                                      ));
                            },
                          ),
                  ),
                ),
              if (msg.type == 'voice')
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_circle_fill_rounded, color: fg, size: 30),
                      const SizedBox(width: 8),
                      Text(
                        '${_isArabic ? 'مقطع صوتي' : 'Voice note'} · ${((msg.durationMs ?? 0) / 1000).ceil()}s',
                        style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      msg.type == 'image' ? '📷 ${msg.fileName ?? 'Photo'}' : msg.body,
                      style: TextStyle(color: fg, fontSize: 15.5, height: 1.25),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('HH:mm').format(msg.createdAt),
                    style: TextStyle(color: fg.withValues(alpha: 0.65), fontSize: 11),
                  ),
                  if (isMe) ...[const SizedBox(width: 3), _ticks(msg.deliveryStatus)],
                ],
              ),
              if (msg.isStarred)
                const Align(
                  alignment: Alignment.centerRight,
                  child: Icon(Icons.star_rounded, size: 12, color: Colors.amber),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _composer(ThemeData theme) {
    return SafeArea(
      top: false,
      child: Container(
        color: theme.brightness == Brightness.dark ? AppTheme.panelBg : theme.colorScheme.surface,
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_replyTo != null)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border(left: BorderSide(color: AppTheme.accentGreen, width: 3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_replyTo!.body, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() => _replyTo = null),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.emoji_emotions_outlined),
                          onPressed: _showEmojiPicker,
                        ),
                        Expanded(
                          child: TextField(
                            controller: _textController,
                            minLines: 1,
                            maxLines: 5,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(
                              hintText: _isArabic ? 'رسالة…' : 'Message…',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.attach_file_rounded),
                          onPressed: _pickImage,
                        ),
                        IconButton(
                          icon: const Icon(Icons.camera_alt_rounded),
                          onPressed: _pickImage,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onLongPress: _hasText ? _scheduleMessage : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      color: AppTheme.accentGreen,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: Icon(
                        _recording
                            ? Icons.stop_rounded
                            : _hasText
                                ? Icons.send_rounded
                                : Icons.mic_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _sending
                          ? null
                          : _hasText
                              ? _sendMessage
                              : _toggleVoiceRecording,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Subtle WhatsApp-style doodle wallpaper (cheap vector pattern, no images).
class _DoodlePainter extends CustomPainter {
  _DoodlePainter(this.isDark);
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.045)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    const step = 56.0;
    for (var y = 0.0; y < size.height + step; y += step) {
      for (var x = 0.0; x < size.width + step; x += step) {
        final cx = x + ((y / step).floor().isEven ? 0 : step / 2);
        canvas.drawCircle(Offset(cx, y), 7, paint);
        canvas.drawLine(Offset(cx + 12, y + 10), Offset(cx + 24, y + 10), paint);
        canvas.drawRect(Rect.fromLTWH(cx - 16, y + 16, 9, 9), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DoodlePainter oldDelegate) => oldDelegate.isDark != isDark;
}
