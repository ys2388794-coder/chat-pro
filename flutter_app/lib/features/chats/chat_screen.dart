import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/glass/glass_backdrop.dart';
import '../../core/glass/glass_settings.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/glass/glass_widgets.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/one_time_tip.dart';
import '../calls/call_screen.dart';
import '../social/contact_actions.dart';
import 'pre_send_editor_screen.dart';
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
  bool _recordLocked = false;
  bool _videoNoteMode = false;
  DateTime? _recordStartedAt;
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingMessageId;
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
    unawaited(_audioPlayer.dispose());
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
      // Remember the local↔remote mapping so chat-list archive/mute
      // actions can mirror into Supabase conversation_members.
      await ref
          .read(appDatabaseProvider)
          .settingsDao
          .setString('remote_conv_$_targetUid', convId);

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
            notifyPeerUid: _targetUid,
            senderName: me.displayName,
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
    // Mute-calls per contact: don't even start outgoing UI sound state;
    // (incoming ringing is gated in the router). Just open the call.
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CallScreen(
          peerUid: _targetUid,
          title: widget.title,
          avatar: widget.avatar,
          video: kind == 'video',
        ),
      ),
    );
  }

  /// Sends an edited media/file result: uploads to Supabase Storage and
  /// inserts into public.messages (or stores locally as a fallback).
  Future<void> _sendMediaResult(PreSendResult result, {required String messageType}) async {
    final me = await _me();
    if (me == null) return;
    final file = File(result.path);
    var size = 0;
    try {
      size = await file.length();
    } catch (_) {}

    final convId = _remoteConvId;
    if (convId != null && !_isGroup) {
      try {
        final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
              file: file,
              folder: 'chats/${me.uid}',
            );
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              notifyPeerUid: _targetUid,
              senderName: me.displayName,
              type: messageType,
              body: result.caption.isNotEmpty
                  ? result.caption
                  : (result.path.split(Platform.pathSeparator).last),
              mediaUrl: url,
              fileName: result.path.split(Platform.pathSeparator).last,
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

    final now = DateTime.now();
    final db = ref.read(appDatabaseProvider);
    await db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(_uuid.v4()),
        ownerUid: Value(me.uid),
        conversationId: Value(_targetUid),
        senderUid: Value(me.uid),
        senderName: Value(me.displayName),
        type: Value(messageType),
        body: Value(result.caption.isNotEmpty
            ? result.caption
            : result.path.split(Platform.pathSeparator).last),
        localFilePath: Value(result.path),
        fileName: Value(result.path.split(Platform.pathSeparator).last),
        fileSizeBytes: Value(size),
        deliveryStatus: const Value('sent'),
        createdAt: Value(now),
      ),
    );
    _scrollToBottom();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (picked == null || !mounted) return;
    final result = await PreSendEditorScreen.show(
      context,
      filePath: picked.path,
      type: 'image',
      fileName: picked.name,
    );
    if (result != null) await _sendMediaResult(result, messageType: 'image');
  }

  Future<void> _pickDocument() async {
    final picked = await FilePicker.pickFiles(withData: false);
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    if (file.path == null) return;
    final result = await PreSendEditorScreen.show(
      context,
      filePath: file.path!,
      type: 'file',
      fileName: file.name,
    );
    if (result != null) await _sendMediaResult(result, messageType: 'file');
  }

  Future<void> _recordVideoNote() async {
    final picked = await ImagePicker().pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(seconds: 60),
    );
    if (picked == null || !mounted) return;
    final result = await PreSendEditorScreen.show(
      context,
      filePath: picked.path,
      type: 'video',
      fileName: picked.name,
    );
    if (result != null) await _sendMediaResult(result, messageType: 'video_note');
  }

  Future<void> _sendLocation() async {
    final me = await _me();
    if (me == null) return;
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const UserFacingException(
          english: 'Location permission is needed to share your location.',
          arabic: 'نحتاج إلى إذن الموقع لمشاركة موقعك.',
        );
      }
      final position = await Geolocator.getCurrentPosition();
      final body = '${position.latitude.toStringAsFixed(6)},${position.longitude.toStringAsFixed(6)}';

      final convId = _remoteConvId;
      if (convId != null && !_isGroup) {
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              type: 'location',
              body: body,
              notifyPeerUid: _targetUid,
              senderName: me.displayName,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
      } else {
        final db = ref.read(appDatabaseProvider);
        await db.messagesDao.insertMessage(
          MessagesCompanion(
            id: Value(_uuid.v4()),
            ownerUid: Value(me.uid),
            conversationId: Value(_targetUid),
            senderUid: Value(me.uid),
            senderName: Value(me.displayName),
            type: const Value('location'),
            body: Value(body),
            deliveryStatus: const Value('sent'),
            createdAt: Value(DateTime.now()),
          ),
        );
      }
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  void _showAttachSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: AppTheme.accentBlue),
              title: Text(_isArabic ? 'صورة من المعرض' : 'Gallery photo'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: AppTheme.accentGreen),
              title: Text(_isArabic ? 'التقاط صورة' : 'Take a photo'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.description_rounded, color: Colors.orange),
              title: Text(_isArabic ? 'مستند / ملف' : 'Document / file'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickDocument();
              },
            ),
            ListTile(
              leading: const Icon(Icons.place_rounded, color: AppTheme.badgeCoral),
              title: Text(_isArabic ? 'مشاركة الموقع' : 'Share location'),
              onTap: () {
                Navigator.of(ctx).pop();
                _sendLocation();
              },
            ),
          ],
        ),
      ),
    );
  }

  // ── Voice recording (hold-to-record, lock, waveform) ───────────────────

  Future<void> _startVoiceRecording() async {
    if (_recording) return;
    try {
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
        _recordLocked = false;
        _recordStartedAt = DateTime.now();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  Future<void> _finishVoiceRecording({required bool send}) async {
    if (!_recording) return;
    final me = await _me();
    final started = _recordStartedAt;
    setState(() {
      _recording = false;
      _recordLocked = false;
      _recordStartedAt = null;
    });
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    if (!send || path == null || me == null) return;

    final duration =
        started == null ? Duration.zero : DateTime.now().difference(started);
    final convId = _remoteConvId;
    if (convId != null && !_isGroup) {
      try {
        final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
              file: File(path),
              folder: 'voice/${me.uid}',
              contentType: 'audio/m4a',
            );
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              notifyPeerUid: _targetUid,
              senderName: me.displayName,
              type: 'voice',
              body: 'Voice message',
              mediaUrl: url,
              fileName: 'voice.m4a',
              durationMs: duration.inMilliseconds,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
        _scrollToBottom();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
          );
        }
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_isArabic
            ? 'المقاطع الصوتية تحتاج اتصالاً بالخدمة'
            : 'Voice notes need the cloud service connection'),
      ));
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

  String? _mediaUrlSync(Message msg) {
    try {
      final meta = jsonDecode(msg.metadataJson) as Map<String, dynamic>;
      final url = meta['mediaUrl'] as String?;
      if (url != null && url.isNotEmpty) return url;
    } catch (_) {}
    return null;
  }

  Future<void> _toggleVoicePlayback(Message msg) async {
    try {
      if (_playingMessageId == msg.id) {
        await _audioPlayer.pause();
        setState(() => _playingMessageId = null);
        return;
      }
      final url = _mediaUrlSync(msg);
      if (url != null) {
        await _audioPlayer.play(UrlSource(url));
      } else if (msg.localFilePath != null) {
        await _audioPlayer.play(DeviceFileSource(msg.localFilePath!));
      } else {
        return;
      }
      setState(() => _playingMessageId = msg.id);
      _audioPlayer.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _playingMessageId = null);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  Future<void> _openMessageMedia(Message msg) async {
    Uri? uri;
    if (msg.type == 'location') {
      final parts = msg.body.split(',');
      if (parts.length == 2) {
        uri = Uri.parse('https://www.openstreetmap.org/?mlat=${parts[0]}&mlon=${parts[1]}#map=15/${parts[0]}/${parts[1]}');
      }
    } else {
      final url = _mediaUrlSync(msg);
      if (url != null) uri = Uri.parse(url);
    }
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _locationPreview(Message msg) {
    final parts = msg.body.split(',');
    if (parts.length != 2) {
      return Container(
        height: 110,
        color: AppTheme.elevatedCard,
        child: const Center(child: Icon(Icons.place_rounded, size: 34)),
      );
    }
    final lat = parts[0];
    final lng = parts[1];
    final url =
        'https://staticmap.openstreetmap.de/staticmap.php?center=$lat,$lng&zoom=15&size=420x220&markers=$lat,$lng,red-pushpin';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Image.network(
          url,
          height: 130,
          width: 240,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            height: 110,
            width: 240,
            color: AppTheme.elevatedCard,
            child: const Center(child: Icon(Icons.place_rounded, size: 34)),
          ),
        ),
        Container(
          width: 240,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          color: Colors.black.withValues(alpha: 0.15),
          child: Text(
            _isArabic ? 'الموقع الحالي · اضغط للفتح' : 'Current location · tap to open',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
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

    // Liquid glass host for the composer: the scaffold is captured as the
    // composite backdrop and only the input/send bar is drawn above it, so the
    // bar lenses the wallpaper and the bubbles scrolling underneath. Bubbles
    // stay flat.
    return GlassScaffoldHost(
      controller: ref.watch(glassSettingsProvider),
      wallpaper: Container(
        color: theme.brightness == Brightness.dark
            ? AppTheme.whatsappBg
            : const Color(0xFFEFEDFA),
        child: CustomPaint(
          painter: _DoodlePainter(theme.brightness == Brightness.dark),
        ),
      ),
      content: Scaffold(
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
            const OneTimeTip(
              tipKey: 'tip_voice_note',
              icon: Icons.mic_rounded,
              message: 'Hold the mic to record a voice note. Tap it to switch to a circular video note.',
            ),
            const OneTimeTip(
              tipKey: 'tip_schedule_msg',
              icon: Icons.schedule_send_rounded,
              message: 'Type a message, then long-press Send to schedule it for the perfect moment.',
            ),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: theme.brightness == Brightness.dark
                      ? AppTheme.whatsappBg
                      : const Color(0xFFEFEDFA),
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
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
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
                                    const SizedBox(height: 16),
                                    Text(
                                      _isArabic
                                          ? 'لا توجد رسائل بعد — قل مرحباً لبدء المحادثة 👋'
                                          : 'No messages yet — say hello to start the conversation 👋',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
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
                              return Dismissible(
                                key: ValueKey('msg-${msg.id}'),
                                direction: DismissDirection.startToEnd,
                                confirmDismiss: (_) async {
                                  setState(() => _replyTo = msg);
                                  return false;
                                },
                                background: Container(
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.only(left: 14),
                                  child: Icon(Icons.reply_rounded, color: AppTheme.accentGreen),
                                ),
                                child: _bubble(msg, isMe, replyMsg, theme),
                              );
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
                  child: InkWell(
                    onTap: () => _toggleVoicePlayback(msg),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _playingMessageId == msg.id
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_fill_rounded,
                          color: fg,
                          size: 30,
                        ),
                        const SizedBox(width: 8),
                        _WaveformBars(color: fg),
                        const SizedBox(width: 8),
                        Text(
                          '${((msg.durationMs ?? 0) / 1000).ceil()}s',
                          style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              if (msg.type == 'video_note')
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _VideoNoteBubble(message: msg),
                ),
              if (msg.type == 'file')
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: () => _openMessageMedia(msg),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.insert_drive_file_rounded, size: 28),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(msg.fileName ?? msg.body,
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                                Text(
                                  '${(((msg.fileSizeBytes ?? 0) / 1024)).toStringAsFixed(1)} KB',
                                  style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.download_rounded, size: 18, color: fg),
                        ],
                      ),
                    ),
                  ),
                ),
              if (msg.type == 'location')
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: () => _openMessageMedia(msg),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _locationPreview(msg),
                    ),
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
    final glassActive = ref.watch(glassSettingsProvider).glassActive;
    return SafeArea(
      top: false,
      // No tinted channel behind the bar: the glass samples the wallpaper and
      // the bubbles that scroll underneath it, which is the whole point.
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: GlassDockLayer(
          brightness: theme.brightness,
          child: LiquidGlassBlendGroup(
            blend: 8,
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
            if (_recording)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.fiber_manual_record_rounded, color: AppTheme.badgeCoral, size: 14),
                    const SizedBox(width: 8),
                    _WaveformBars(color: AppTheme.badgeCoral),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _recordLocked
                            ? (_isArabic ? 'التسجيل مقفل — اضغط إرسال عند الانتهاء' : 'Recording locked — tap Send when done')
                            : (_isArabic ? 'جارٍ التسجيل… حرّر للإرسال' : 'Recording… release to send'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    IconButton(
                      tooltip: _isArabic ? 'حذف' : 'Discard',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      onPressed: () => _finishVoiceRecording(send: false),
                    ),
                    if (!_recordLocked)
                      IconButton(
                        tooltip: _isArabic ? 'قفل التسجيل' : 'Lock recording',
                        icon: const Icon(Icons.lock_open_rounded, size: 20),
                        onPressed: () => setState(() => _recordLocked = true),
                      )
                    else
                      IconButton.filled(
                        tooltip: _isArabic ? 'إرسال' : 'Send',
                        icon: const Icon(Icons.send_rounded, size: 20),
                        onPressed: () => _finishVoiceRecording(send: true),
                      ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: GlassInputBar(
                    grouped: glassActive,
                    borderRadius: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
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
                          onPressed: _showAttachSheet,
                        ),
                        IconButton(
                          icon: const Icon(Icons.camera_alt_rounded),
                          onPressed: () => _pickPhoto(ImageSource.camera),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onLongPress: _hasText ? _scheduleMessage : null,
                  onLongPressStart: _hasText
                      ? null
                      : (_) {
                          if (_videoNoteMode) {
                            _recordVideoNote();
                          } else {
                            _startVoiceRecording();
                          }
                        },
                  onLongPressEnd: _hasText
                      ? null
                      : (_) {
                          if (!_videoNoteMode && !_recordLocked) {
                            _finishVoiceRecording(send: true);
                          }
                        },
                  child: LiquidGlassSurface(
                    borderRadius: 24,
                    grouped: glassActive,
                    width: 48,
                    height: 48,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _sending
                          ? null
                          : _hasText
                              ? _sendMessage
                              : () => setState(() => _videoNoteMode = !_videoNoteMode),
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutBack,
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _recording ? AppTheme.badgeCoral : AppTheme.accentGreen,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _hasText
                                ? Icons.send_rounded
                                : _videoNoteMode
                                    ? Icons.videocam_rounded
                                    : Icons.mic_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
            ),
          ),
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

/// Animated pseudo-waveform bars shown while recording / on voice bubbles.
class _WaveformBars extends StatefulWidget {
  const _WaveformBars({required this.color});
  final Color color;

  @override
  State<_WaveformBars> createState() => _WaveformBarsState();
}

class _WaveformBarsState extends State<_WaveformBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(9, (i) {
            final phase = (_ctrl.value * 6.28) + (i * 0.9);
            final height = 6 + (10 * (0.5 + 0.5 * (phase % 3.14) / 3.14));
            return Container(
              width: 3,
              height: height,
              margin: const EdgeInsets.symmetric(horizontal: 1.2),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}

/// Circular Telegram-style video note bubble.
class _VideoNoteBubble extends StatefulWidget {
  const _VideoNoteBubble({required this.message});
  final Message message;

  @override
  State<_VideoNoteBubble> createState() => _VideoNoteBubbleState();
}

class _VideoNoteBubbleState extends State<_VideoNoteBubble> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final msg = widget.message;
      VideoPlayerController controller;
      if (msg.localFilePath != null) {
        controller = VideoPlayerController.file(File(msg.localFilePath!));
      } else {
        String? url;
        try {
          final meta = jsonDecode(msg.metadataJson) as Map<String, dynamic>;
          url = meta['mediaUrl'] as String?;
        } catch (_) {}
        if (url == null) return;
        controller = VideoPlayerController.networkUrl(Uri.parse(url));
      }
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      if (mounted) setState(() => _ready = true);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return GestureDetector(
      onTap: () {
        if (controller == null) return;
        if (controller.value.isPlaying) {
          controller.pause();
        } else {
          controller.play();
        }
        setState(() {});
      },
      child: ClipOval(
        child: SizedBox(
          width: 168,
          height: 168,
          child: controller != null && _ready
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: controller.value.size.width,
                          height: controller.value.size.height,
                          child: VideoPlayer(controller),
                        ),
                      ),
                    ),
                    if (!controller.value.isPlaying)
                      const Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 44),
                  ],
                )
              : Container(
                  color: AppTheme.elevatedCard,
                  child: const Icon(Icons.videocam_rounded, color: Colors.white54, size: 40),
                ),
        ),
      ),
    );
  }
}
