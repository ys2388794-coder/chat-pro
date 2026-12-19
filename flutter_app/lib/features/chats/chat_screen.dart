import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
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
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import '../../core/glass/glass_widgets.dart';
import 'editorial_thread.dart';
import '../../core/crypto/message_envelope.dart';
import '../../core/network/relay_repository.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/widgets/editorial_states.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/one_time_tip.dart';
import '../calls/call_screen.dart';
import '../social/contact_actions.dart';
import '../social/friend_service.dart';
import '../stickers/sticker_studio_screen.dart';
import 'attachment_queue.dart';
import 'attachment_upload.dart';
import 'attachment_rows.dart';
import 'pre_send_editor_screen.dart';
import 'contact_info_screen.dart';
import '../../core/widgets/user_avatar.dart';
import '../appearance/appearance_screen.dart';
import '../appearance/appearance_settings.dart';
import '../appearance/chat_wallpaper.dart';
import '../media/conversation_media_screen.dart';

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
    this.draft,
    this.focusMessageId,
  });

  final String conversationId;
  final String? peerUid;
  final String? title;
  final String? avatar;
  final String? kind;

  /// Text the composer starts with (a starter prompt). Never sent on open.
  final String? draft;

  /// Open the thread standing on this message: a starred message opened from
  /// the starred list.
  final String? focusMessageId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _textController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchOpen = false;
  String _searchQuery = '';
  final _uuid = const Uuid();

  // Streams are created once and reused. StreamBuilder resubscribes whenever
  // the stream instance differs, so building them in build() tore down both
  // subscriptions and re-ran both queries on every setState, then re-emitted
  // the whole thread.
  Stream<LocalAccount?>? _accountsStream;
  Stream<List<Message>>? _messagesStream;
  String? _messagesUid;

  Stream<LocalAccount?> get _accountStream =>
      _accountsStream ??= ref
          .read(appDatabaseProvider)
          .accountsDao
          .watchAllAccounts()
          .map((list) {
            final active = list.where((a) => a.isActive).firstOrNull;
            if (_owner != active?.uid) {
              _owner = active?.uid;
              _resetThread();
              if (mounted) setState(() {});
            }
            return active ?? list.firstOrNull;
          });

  Stream<List<Message>> _messageStream(String uid) {
    if (_messagesStream == null || _messagesUid != uid) {
      _messagesUid = uid;
      _messagesStream =
          ref.read(appDatabaseProvider).messagesDao.watchMessages(uid, _targetUid);
    }
    return _messagesStream!;
  }

  bool _sending = false;
  bool _hasText = false;

  /// Bumped by the failure state's retry so the message stream re-subscribes.
  int _threadReload = 0;

  /// One inline notice slot on the thread, in place of a SnackBar.
  String? _notice;
  // Direct chats need a mutual friendship under RLS. When the peer is not a
  // friend the thread stops trying to open a conversation and offers the
  // friendship step instead.
  bool _needsFriend = false;
  String _friendState = 'none'; // none | requested_out | requested_in
  Timer? _noticeTimer;

  void _showNotice(String message) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _notice = null);
    });
  }
  String? _remoteConvId;

  /// The Supabase conversation id behind a group thread. Groups are created in
  /// `conversations` and listed as `grp_<uuid>` locally. Communities use
  /// `com_...` ids that are not conversations rows, so they have none.
  String? get _groupRemoteId {
    if (widget.kind != 'group') return null;
    final id = widget.conversationId;
    return id.startsWith('grp_') && id.length > 4 ? id.substring(4) : null;
  }

  /// A group or community thread with no server conversation cannot deliver to
  /// anyone. Say so, instead of storing the message as sent.
  bool _blockedByNoServerPath() {
    if (!_isGroup || _remoteConvId != null) return false;
    _showNotice(_isArabic
        ? 'رسائل هذه المحادثة غير متاحة بعد'
        : 'Messages in this chat are not available yet');
    return true;
  }
  RealtimeChannel? _remoteChannel;
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;
  bool _recordLocked = false;
  bool _videoNoteMode = false;
  DateTime? _recordStartedAt;
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingMessageId;
  Message? _replyTo;

  /// Stable keys for every row in the thread, so a search hit or a quoted
  /// message can be scrolled to.
  final Map<String, GlobalKey> _messageKeys = {};

  /// The messages the thread is showing right now (after a search filter), and
  /// the full list it was filtered from.
  List<Message> _shownMessages = const [];
  List<Message> _allMessages = const [];

  /// Which hit the reader is standing on, for the accent edge and the counter.
  String? _activeHitId;
  int _hitIndex = 0;

  /// The opening jump to [ChatScreen.focusMessageId] runs once.
  bool _focusDone = false;

  /// Message ids this thread already sent a read receipt for.
  final Set<String> _receiptsSent = {};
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
    // A starter prompt opens the thread with the sentence already in the
    // composer, cursor at the end, field focused. Nothing is sent.
    final draft = widget.draft;
    if (draft != null && draft.isNotEmpty) {
      _textController.text = draft;
      _textController.selection =
          TextSelection.collapsed(offset: draft.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _composerFocus.requestFocus();
      });
    }
    _textController.addListener(() {
      final has = _textController.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
      _sendTypingPulse();
    });
    unawaited(_loadPresence());
    unawaited(_flushDueScheduled());
    _remoteConvId = _groupRemoteId;
  }

  String? _owner;
  bool _picking = false;
  late AttachmentQueue _attachments = AttachmentQueue(conversation: _attachmentConversation);
  Completer<String?>? _lookup;

  Future<String?> _attachmentConversation() {
    final id = _remoteConvId;
    if (id != null) return Future.value(id);
    return _initRemoteSync();
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.peerUid != widget.peerUid || oldWidget.kind != widget.kind) {
      _resetThread();
    }
  }

  void _endLookup() {
    final pending = _lookup;
    _lookup = null;
    if (pending != null && !pending.isCompleted) pending.complete(null);
  }

  void _resetThread() {
    _attachments.dispose();
    _endLookup();
    _attachments = AttachmentQueue(conversation: _attachmentConversation);
    _messagesStream = null;
    _needsFriend = false;
    final channel = _remoteChannel;
    if (channel != null) {
      unawaited(ref.read(supabaseChatServiceProvider).unsubscribe(channel));
      _remoteChannel = null;
    }
    _remoteConvId = _groupRemoteId;
    if (_owner != null) unawaited(_initRemoteSync());
  }

  @override
  void dispose() {
    _attachments.dispose();
    _endLookup();
    final channel = _remoteChannel;
    if (channel != null) {
      unawaited(ref.read(supabaseChatServiceProvider).unsubscribe(channel));
    }
    unawaited(_recorder.dispose());
    unawaited(_audioPlayer.dispose());
    _noticeTimer?.cancel();
    _composerFocus.dispose();
    _textController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<LocalAccount?> _me() =>
      ref.read(appDatabaseProvider).accountsDao.getActiveAccount();

  /// Direct chats are backed by Supabase `conversations`/`messages`:
  /// ensures the conversation + memberships, loads history into the local
  /// Drift cache (single render source), and subscribes to Realtime so
  /// incoming messages appear instantly.
  Future<String?> _initRemoteSync() {
    if (_targetUid.isEmpty || (_isGroup && _groupRemoteId == null)) {
      return Future.value(null);
    }
    // Share the initial lookup with all waiting files. Release them as soon
    // as the ID is known, independently of history import and Realtime.
    final pending = _lookup;
    if (pending != null) return pending.future;
    final ready = _lookup = Completer<String?>();
    final deadline = Timer(const Duration(seconds: 30), () {
      if (_lookup == ready && !ready.isCompleted) _endLookup();
    });
    unawaited(_syncThread(ready));
    return ready.future.whenComplete(deadline.cancel);
  }

  Future<void> _syncThread(Completer<String?> ready) async {
    final scope = _attachments;
    bool currentThread() => mounted && scope == _attachments && _lookup == ready;
    try {
      final me = await _me();
      if (!currentThread() || me == null || me.uid != _owner) return;
      // Friends-only: a direct conversation needs a mutual friendship, so ask
      // the database first instead of letting the insert fail.
      if (!_isGroup) {
        final status = await ref.read(friendServiceProvider).status(me.uid, _targetUid);
        if (!currentThread()) return;
        if (status != FriendStatus.friends) {
          if (mounted) {
            setState(() {
              _needsFriend = true;
              _friendState = switch (status) {
                FriendStatus.requestedOut => 'requested_out',
                FriendStatus.requestedIn => 'requested_in',
                _ => 'none',
              };
            });
          }
          return;
        }
        if (mounted && _needsFriend) setState(() => _needsFriend = false);
      }
      final chat = ref.read(supabaseChatServiceProvider);
      final convId = _groupRemoteId ??
          await chat.ensureDirectConversation(myUid: me.uid, peerUid: _targetUid);
      if (!currentThread() || convId.isEmpty) return;
      _remoteConvId = convId;
      ready.complete(convId);
      // Remember the local↔remote mapping so chat-list archive/mute
      // actions can mirror into Supabase conversation_members.
      if (!_isGroup) {
        await ref
            .read(appDatabaseProvider)
            .settingsDao
            .setString('remote_conv_$_targetUid', convId);
      }

      final history = await chat.fetchMessages(convId);
      if (!currentThread()) return;
      if (history.isNotEmpty) {
        // One transaction for the whole history, and one conversation update
        // at the end: a write per row made the message watch stream re-emit
        // once per message, so the thread rebuilt N times while opening.
        final db = ref.read(appDatabaseProvider);
        await db.transaction(() async {
          for (final row in history) {
            if (!currentThread()) return;
            await _storeRemoteRow(me, row, countUnread: false, updateConversation: false);
          }
        });
        if (!currentThread()) return;
        await _updateConversationFrom(me, _newestRow(history), countUnread: false);
      }
      if (!currentThread()) return;
      _scrollToBottom(force: true);

      _remoteChannel = chat.subscribeToMessages(convId, (row) {
        unawaited(() async {
          if (!currentThread()) return;
          await _storeRemoteRow(me, row, countUnread: true);
          if (currentThread()) _scrollToBottom();
        }());
      });
    } catch (_) {
      // Supabase unavailable: the encrypted relay fallback keeps working for
      // direct chats. A group has no fallback; its sends fail visibly.
      if (currentThread() && !_isGroup) {
        _remoteConvId = null;
        _endLookup();
      }
    } finally {
      if (currentThread() && !ready.isCompleted) _endLookup();
    }
  }

  Future<void> _storeRemoteRow(
    LocalAccount me,
    Map<String, dynamic> row, {
    required bool countUnread,
    bool updateConversation = true,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final scope = _attachments;
    final senderUid = row['sender_id'] as String? ?? '';
    final isMe = senderUid == me.uid;

    // A row the sender deleted for everyone wins over anything this device
    // still holds: the content goes, the bubble becomes "deleted". This is the
    // rule that makes an offline receiver end up with the tombstone, never the
    // old content, the next time it syncs.
    if (row['deleted_at'] != null) {
      await db.messagesDao.markDeleted(me.uid, row['id'] as String);
      return;
    }
    // A blocked contact's messages are dropped, not stored.
    if (!isMe && await _peerBlocked(me)) return;
    final created = DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();

    // What this device already holds for the row. A sealed body can only be
    // opened with the key it was sealed to, so a peer who later changes phones
    // must not overwrite a copy that is already readable here.
    Message? prior;
    try {
      prior = await db.messagesDao.getMessage(me.uid, row['id'] as String);
    } catch (_) {}

    // Open the sealed body first: the text, the file name, the reply target
    // and the attachment key all come out of the envelope, never the row.
    final stored = row['body'] as String? ?? '';
    var type = row['type'] as String? ?? 'text';
    var body = stored;
    var fileName = row['file_name'] as String?;
    var replyToId = row['reply_to_id'] as String?;
    String? fileKey;
    var unreadable = false;
    if (isSealedBody(stored)) {
      EnvelopePayload? opened;
      try {
        final key = await _identityKeyOf(isMe ? _targetUid : senderUid);
        opened = key == null
            ? null
            : await ref.read(e2eeServiceProvider).openBody(key, stored);
      } catch (_) {
        // A directory or network failure must not drop the message: it lands
        // as unreadable and a later refresh can still open it.
        opened = null;
      }
      if (opened == null) {
        final keepLocal = prior != null &&
            prior.body.isNotEmpty &&
            !attachmentSealedUnreadable(prior.metadataJson);
        if (keepLocal) return;
        // Sealed to a key this device does not hold. Say so on the bubble
        // instead of showing base64 or an empty message.
        unreadable = true;
        body = _sealedUnreadableLabel;
        fileName = null;
        replyToId = null;
      } else {
        type = opened.type.isEmpty ? type : opened.type;
        body = opened.body;
        fileName = opened.fileName ?? fileName;
        replyToId = opened.replyToId ?? replyToId;
        fileKey = opened.fileKey;
      }
    }

    final media = <String, dynamic>{
      if (type == 'image' || type == 'file')
        'media_path': chatObjectPath(row['media_path'])
      else
        'mediaUrl': row['media_key'],
      if (fileKey != null) 'fileKey': fileKey,
      if (unreadable) 'sealed': true,
    };
    final rowMeta = row['metadata'];
    final maxViews = rowMeta is Map && rowMeta['max_views'] is int
        ? (rowMeta['max_views'] as int).clamp(0, 2).toInt()
        : 0;
    final display = <String, dynamic>{
      ...row,
      'type': type,
      'body': body,
      'file_name': fileName,
    };
    try {
      // Realtime can hand the same row back after it was opened. Re-inserting
      // would restore the media URL, so an opened view-limited row stays put.
      if (!mounted || scope != _attachments) return;
      if (prior != null && prior.maxViews > 0 && prior.viewCount >= prior.maxViews) {
        return;
      }
      await db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(row['id'] as String),
          ownerUid: Value(me.uid),
          conversationId: Value(_targetUid),
          senderUid: Value(senderUid),
          senderName: Value(isMe
              ? me.displayName
              : _isGroup
                  ? ((await db.contactsDao.getContact(me.uid, senderUid))
                          ?.displayName ??
                      'Member')
                  : (widget.title ?? '')),
          type: Value(type),
          body: Value(body),
          fileName: Value(fileName),
          fileSizeBytes: Value(row['file_size_bytes'] as int?),
          durationMs: Value(row['duration_ms'] as int?),
          metadataJson: Value(jsonEncode(media)),
          replyToId: Value(replyToId),
          maxViews: Value(maxViews),
          deliveryStatus: Value(isMe ? 'sent' : 'delivered'),
          createdAt: Value(created),
        ),
      );
      if (mounted && scope == _attachments && updateConversation) {
        await _updateConversationFrom(me, display, countUnread: countUnread);
      }
    } catch (_) {}
  }

  /// Upserts the conversation row from one message. Split out of
  /// [_storeRemoteRow] so the history import can pay for it once instead of
  /// once per message.
  Future<void> _updateConversationFrom(
    LocalAccount me,
    Map<String, dynamic> row, {
    required bool countUnread,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final scope = _attachments;
    final senderUid = row['sender_id'] as String? ?? '';
    final isMe = senderUid == me.uid;

    // A row the sender deleted for everyone wins over anything this device
    // still holds: the content goes, the bubble becomes "deleted". This is the
    // rule that makes an offline receiver end up with the tombstone, never the
    // old content, the next time it syncs.
    if (row['deleted_at'] != null) {
      await db.messagesDao.markDeleted(me.uid, row['id'] as String);
      return;
    }
    if (!isMe && await _peerBlocked(me)) return;
    final created = DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();
    final existing = await db.chatsDao.getConversation(me.uid, _targetUid);
    if (!mounted || scope != _attachments) return;
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(_targetUid),
        ownerUid: Value(me.uid),
        kind: Value(_isGroup ? 'group' : 'direct'),
        title: Value(widget.title ?? _targetUid),
        avatar: Value(widget.avatar ?? ''),
        lastMessagePreview: Value(_previewFor(row)),
        lastMessageAt: Value(created),
        unreadCount: Value(countUnread && !isMe
            ? (existing?.unreadCount ?? 0) + 1
            : (existing?.unreadCount ?? 0)),
        isPinned: Value(existing?.isPinned ?? false),
        isLocked: Value(existing?.isLocked ?? false),
      ),
    );
  }

  /// The row with the latest `created_at`, so the conversation preview matches
  /// the newest message regardless of the order history came back in.
  static Map<String, dynamic> _newestRow(List<Map<String, dynamic>> rows) {
    var newest = rows.first;
    var newestAt = DateTime.tryParse(newest['created_at'] as String? ?? '');
    for (final row in rows.skip(1)) {
      final at = DateTime.tryParse(row['created_at'] as String? ?? '');
      if (at != null && (newestAt == null || at.isAfter(newestAt))) {
        newest = row;
        newestAt = at;
      }
    }
    return newest;
  }

  /// What the editorial bubble says for each message kind. Voice and media
  /// used to be reduced to their raw body when the thread was rewritten; the
  /// tap handlers below are the same ones the old bubbles used.
  String _editorialBody(Message msg, String myUid) {
    final mine = msg.senderUid == myUid;
    final opened = !mine && msg.maxViews > 0 && msg.viewCount >= msg.maxViews;
    if (!opened && (msg.type == 'image' || msg.type == 'file') &&
        cachedAttachmentPath(msg.metadataJson) == null) {
      return attachmentUnavailable(_isArabic);
    }
    if (msg.maxViews > 0) return _viewLimitedLabel(msg, mine);
    final name = msg.fileName;
    return switch (msg.type) {
      'image' => '📷 ${name ?? (_isArabic ? 'صورة' : 'Photo')}',
      'video' => '🎬 ${name ?? (_isArabic ? 'فيديو' : 'Video')}',
      'file' => '📎 ${name ?? (_isArabic ? 'ملف' : 'File')}',
      'voice' => _playingMessageId == msg.id
          ? '⏸ ${_isArabic ? 'رسالة صوتية' : 'Voice message'}'
          : '▶ ${_isArabic ? 'رسالة صوتية' : 'Voice message'}',
      'location' => '📍 ${_isArabic ? 'الموقع' : 'Location'}',
      'deleted' => _isArabic ? 'اتحذفت' : 'This message was deleted',
      _ => msg.body,
    };
  }

  /// The quoted message a reply carries, ready for the bubble.
  EditorialQuote? _quoteFor(
    Message msg,
    Map<String, Message> byId,
    String myUid,
  ) {
    final id = msg.replyToId;
    if (id == null || id.isEmpty) return null;
    final original = byId[id];
    if (original == null) {
      return EditorialQuote(
        messageId: id,
        sender: _isArabic ? 'الرسالة الأصلية' : 'Original message',
        text: _isArabic ? 'مش موجودة في التحميل الحالي' : 'Not loaded here',
      );
    }
    final sender = original.senderUid == myUid
        ? (_isArabic ? 'أنت' : 'You')
        : (original.senderName.isEmpty
            ? (_isArabic ? 'رسالة' : 'Message')
            : original.senderName);
    return EditorialQuote(
      messageId: id,
      sender: sender,
      text: _editorialBody(original, myUid),
    );
  }

  /// Scrolls the thread to one message and marks it, whether it is already
  /// built or still far up the list.
  Future<void> _jumpToMessage(String id) async {
    if (!_shownMessages.any((m) => m.id == id) && _searchQuery.isNotEmpty) {
      // The original is filtered out by the open search: drop the filter first.
      setState(() {
        _searchQuery = '';
        _searchController.clear();
      });
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!mounted) return;
    }
    setState(() => _activeHitId = id);
    final built = _messageKeys[id]?.currentContext;
    if (built != null) {
      await Scrollable.ensureVisible(
        built,
        duration: const Duration(milliseconds: 260),
        alignment: 0.35,
      );
      return;
    }
    final index = _shownMessages.indexWhere((m) => m.id == id);
    if (index < 0 || !_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(
      (_shownMessages.isEmpty ? 0.0 : max * index / _shownMessages.length)
          .clamp(0.0, max),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    final now = _messageKeys[id]?.currentContext;
    if (now != null) {
      await Scrollable.ensureVisible(
        now,
        duration: const Duration(milliseconds: 220),
        alignment: 0.35,
      );
    }
  }

  /// Tells the other side that their messages in this thread were read, once
  /// per message, and only while the switch in Privacy is on.
  ///
  /// The receipt is an encrypted control packet on the same relay the messages
  /// use: it carries ids, never content.
  Future<void> _sendReadReceipts(LocalAccount me, List<Message> messages) async {
    if (_isGroup || messages.isEmpty) return;
    final db = ref.read(appDatabaseProvider);
    final enabled = readReceiptsEnabled(
      await db.settingsDao.getString(readReceiptsKey),
    );
    if (!enabled || !mounted) return;
    final fresh = <String>[];
    for (final m in messages) {
      if (m.senderUid == me.uid) continue;
      if (m.deliveryStatus == 'read') continue;
      if (_receiptsSent.contains(m.id)) continue;
      fresh.add(m.id);
    }
    if (fresh.isEmpty) return;
    _receiptsSent.addAll(fresh);
    // This device has read them either way; the receipt is what tells them.
    for (final id in fresh) {
      await db.messagesDao.setDeliveryStatus(me.uid, id, 'read');
    }
    try {
      final relay = ref.read(relayRepositoryProvider);
      final profile = await relay.fetchAndCachePeerProfile(me.uid, _targetUid);
      final peerKey = profile?['identityKey'] as String?;
      if (peerKey == null || peerKey.isEmpty) return;
      await relay.sendEncryptedRelayMessage(
        myUid: me.uid,
        peerUid: _targetUid,
        peerPublicKey: peerKey,
        relayType: 'read_receipt',
        payload: {'msgType': 'read_receipt', 'ids': fresh},
      );
    } catch (_) {
      // A missing receipt is not worth an error on the thread.
    }
  }

  /// WhatsApp's window: a message can be taken back for everyone for two hours.
  bool _withinDeleteWindow(Message msg) =>
      DateTime.now().difference(msg.createdAt) < const Duration(hours: 2);

  /// Deletes a message for both sides: the server empties the row, and this
  /// device drops its own copy of the content and the sealed attachment.
  Future<void> _deleteForEveryone(Message msg) async {
    final me = await _me();
    if (me == null) return;
    final db = ref.read(appDatabaseProvider);
    final localPath = msg.localFilePath;
    try {
      final remoteId = _remoteConvId;
      if (remoteId == null) {
        _showNotice(_isArabic
            ? 'الحذف للجميع محتاج المحادثة تكون متزامنة'
            : 'Delete for everyone needs a synced conversation');
        return;
      }
      await ref.read(supabaseServiceProvider).client.rpc(
        'delete_message_for_everyone',
        params: {'p_message_id': msg.id},
      );
      await db.messagesDao.markDeleted(me.uid, msg.id);
      // The encrypted copy on this device goes with the content.
      if (localPath != null && localPath.isNotEmpty) {
        try {
          final file = File(localPath);
          if (file.existsSync()) file.deleteSync();
        } catch (_) {
          // A leftover cache file is not worth an error.
        }
      }
      _showNotice(_isArabic ? 'اتحذفت للجميع' : 'Deleted for everyone');
    } catch (error) {
      if (!mounted) return;
      _showNotice(_isArabic
          ? 'مقدرناش نحذفها للجميع. عدّت ساعتين أو مفيش اتصال.'
          : 'Could not delete it for everyone. The two hours may have passed, or there is no connection.');
      debugPrint('delete for everyone failed: $error');
    }
  }

  /// Forwards a text or a link to another direct chat.
  ///
  /// The text goes out through the same sealed send the composer uses: nothing
  /// is copied between conversations, a fresh row is sealed to the other side's
  /// key.
  Future<void> _forwardMessage(Message msg) async {
    final me = await _me();
    if (me == null) return;
    final db = ref.read(appDatabaseProvider);
    final conversations = await db.chatsDao.watchConversations(me.uid).first;
    final targets = conversations
        .where((c) => c.kind == 'direct' && c.id != _targetUid)
        .toList();
    if (!mounted) return;
    if (targets.isEmpty) {
      _showNotice(_isArabic
          ? 'مفيش محادثة تانية تحوّل لها الرسالة'
          : 'No other chat to forward to');
      return;
    }
    final tokens = EditorialTokens.of(context);
    final picked = await showModalBottomSheet<Conversation>(
      context: context,
      backgroundColor: tokens.paper,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 18, 24, 10),
              child: Text(
                _isArabic ? 'تحويل إلى' : 'FORWARD TO',
                style: TextStyle(
                  fontSize: 11.5,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkFaint,
                ),
              ),
            ),
            for (final c in targets)
              ListTile(
                leading: UserAvatar(avatar: c.avatar, radius: 18),
                title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.of(ctx).pop(c),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    try {
      await _forwardTextTo(me, picked, msg.body);
      if (!mounted) return;
      _showNotice(_isArabic
          ? 'اتحوّلت إلى ${picked.title}'
          : 'Forwarded to ${picked.title}');
    } catch (error) {
      if (mounted) {
        _showNotice(friendlyErrorMessage(error, isArabic: _isArabic));
      }
    }
  }

  Future<void> _forwardTextTo(
    LocalAccount me,
    Conversation target,
    String text,
  ) async {
    final relay = ref.read(relayRepositoryProvider);
    final profile = await relay.fetchAndCachePeerProfile(me.uid, target.id);
    final peerKey = profile?['identityKey'] as String?;
    if (peerKey == null || peerKey.isEmpty) throw _noEncryptionKey();
    final service = ref.read(supabaseChatServiceProvider);
    final convId = await service.ensureDirectConversation(
      myUid: me.uid,
      peerUid: target.id,
    );
    final row = await service.sendMessage(
      conversationId: convId,
      senderId: me.uid,
      type: 'text',
      body: text,
      notifyPeerUid: target.id,
      senderName: me.displayName,
      toUid: target.id,
      peerPublicKey: peerKey,
    );
    // Show it in the target thread right away, exactly like a send from there.
    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now();
    await db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(row['id'] as String),
        ownerUid: Value(me.uid),
        conversationId: Value(target.id),
        senderUid: Value(me.uid),
        senderName: Value(me.displayName),
        type: const Value('text'),
        body: Value(text),
        deliveryStatus: const Value('sent'),
        createdAt: Value(now),
      ),
    );
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(target.id),
        ownerUid: Value(me.uid),
        kind: const Value('direct'),
        title: Value(target.title),
        avatar: Value(target.avatar),
        lastMessagePreview: Value(text),
        lastMessageAt: Value(now),
      ),
    );
  }

  /// Moves to the next or previous search hit.
  Future<void> _stepHit(int delta) async {
    final hits = _filterBySearch(_allMessages);
    if (hits.isEmpty) return;
    final next = (_hitIndex + delta) % hits.length;
    final index = next < 0 ? hits.length - 1 : next;
    setState(() => _hitIndex = index);
    await _jumpToMessage(hits[index].id);
  }

  /// Tap on a bubble. View-limited photos stay on their long-press flow so a
  /// stray tap cannot burn one of the opens.
  VoidCallback? _messageTap(Message msg) {
    if (msg.maxViews > 0) return null;
    return switch (msg.type) {
      'voice' => () => _toggleVoicePlayback(msg),
      'location' => () => _openMessageMedia(msg),
      'image' || 'file' when cachedAttachmentPath(msg.metadataJson) != null =>
        () => _openAttachment(msg),
      'video'
          when _openableMediaUri(msg) != null ||
              attachmentFileKey(msg.metadataJson) != null =>
        () => _openMessageMedia(msg),
      _ => null,
    };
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
    if (convId != null) {
      // A direct row is sealed to the other side's key before it leaves the
      // device; a group row is not, and nothing in the UI claims it is.
      final peerKey = _isGroup ? null : await _identityKeyOf(_targetUid);
      if (!_isGroup && peerKey == null) throw _noEncryptionKey();
      final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
            conversationId: convId,
            senderId: me.uid,
            type: 'text',
            body: text,
            replyToId: replyTo?.id,
            notifyPeerUid: _isGroup ? null : _targetUid,
            senderName: me.displayName,
            toUid: _isGroup ? null : _targetUid,
            peerPublicKey: peerKey,
          );
      await _storeRemoteRow(me, sent, countUnread: false);
      _scrollToBottom();
      return;
    }
    // No server path for a group: fail loudly so the thread shows NOT SENT.
    if (_isGroup) throw StateError('Group messages need a server conversation.');
    final db = ref.read(appDatabaseProvider);
    final relay = ref.read(relayRepositoryProvider);
    final now = DateTime.now();

    // Insert first as `pending`: the row has to exist while the network call is
    // in flight, so a failure leaves a visible NOT SENT that can be retried
    // instead of losing the message.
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
        deliveryStatus: const Value('pending'),
        createdAt: Value(now),
      ),
    );
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(_targetUid),
        ownerUid: Value(me.uid),
        kind: Value(_isGroup ? 'group' : 'direct'),
        title: Value(widget.title ?? _targetUid),
        avatar: Value(widget.avatar ?? ''),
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
    // Only a send that reached the network earns `sent`; anything that threw
    // stays `pending` and the caller marks it `failed`.
    await db.messagesDao.setDeliveryStatus(me.uid, msgId, 'sent');
  }

  /// Retry a failed send through the real pipeline, in place.
  ///
  /// The row is flipped back to `pending` (SENDING) while the same
  /// [MessagesCompanion] is re-inserted and re-delivered; on failure it
  /// returns to `failed` and the inline NOT SENT + RETRY stays where it was.
  /// No SnackBar: a failed send is shown on the message itself.
  Future<void> _retryMessage(EditorialMessage m) async {
    final me = await _me();
    if (me == null || me.uid.isEmpty) return;
    final db = ref.read(appDatabaseProvider);
    await db.messagesDao.setDeliveryStatus(me.uid, m.id, 'pending');
    try {
      await _deliverText(me, m.body, m.id);
      await db.messagesDao.setDeliveryStatus(me.uid, m.id, 'sent');
    } catch (_) {
      await db.messagesDao.setDeliveryStatus(me.uid, m.id, 'failed');
    }
  }

  /// True when this is a direct chat with a contact the user has blocked.
  /// The Supabase transport has no server-side block, so the app enforces it
  /// on both sides of the thread: nothing is sent to them and nothing from
  /// them is stored.
  Future<bool> _peerBlocked(LocalAccount me) async {
    if (_isGroup || _targetUid.isEmpty) return false;
    final contact = await ref
        .read(appDatabaseProvider)
        .contactsDao
        .getContact(me.uid, _targetUid);
    return contact?.isBlocked ?? false;
  }

  void _showBlockedNotice() => _showNotice(_isArabic
      ? 'ألغِ الحظر لإرسال الرسائل'
      : 'Unblock this contact to send messages');

  /// The published X25519 key of [uid], from the local contact cache or the
  /// directory. Null when that person has never signed in with this build, so
  /// there is nothing to seal to yet.
  Future<String?> _identityKeyOf(String uid) async {
    if (uid.isEmpty) return null;
    final db = ref.read(appDatabaseProvider);
    final me = await _me();
    if (me == null) return null;
    final cached = await db.contactsDao.getContact(me.uid, uid);
    if (cached != null && cached.identityKey.isNotEmpty) return cached.identityKey;
    final profile = await ref
        .read(relayRepositoryProvider)
        .fetchAndCachePeerProfile(me.uid, uid, forceRefresh: true);
    final key = profile?['identityKey'] as String? ?? '';
    return key.isEmpty ? null : key;
  }

  /// A direct chat cannot be sent without the other side's key, and it must
  /// never quietly fall back to readable text: that is the whole promise.
  UserFacingException _noEncryptionKey() => const UserFacingException(
        english:
            'This person has not opened this version of Chat Pro yet, so there is no key to encrypt to. Try again after they sign in.',
        arabic:
            'الطرف التاني لسه مفتحش النسخة دي من شات برو، فمفيش مفتاح نشفّر بيه. جرب تاني بعد ما يدخل.',
      );

  /// What an unopenable message says. Old rows sealed to a key this device no
  /// longer holds look like this, and so does a message from a device that
  /// restored a backup after this one.
  String get _sealedUnreadableLabel => _isArabic
      ? '🔒 رسالة مشفرة، مفتاحها مش مع الجهاز ده'
      : '🔒 Encrypted message, its key is not on this device';

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _sending) return;
    final me = await _me();
    if (me == null || _targetUid.isEmpty) return;
    if (await _peerBlocked(me)) {
      _showBlockedNotice();
      return;
    }
    if (_blockedByNoServerPath()) return;
    setState(() => _sending = true);
    final reply = _replyTo;
    final msgId = _uuid.v4();
    _textController.clear();
    setState(() => _replyTo = null);
    try {
      await _deliverText(me, text, msgId, replyTo: reply);
      _scrollToBottom();
    } catch (_) {
      // A failed send is shown on the message itself (NOT SENT + RETRY), never
      // as a SnackBar. The local row exists from the start of the send (the
      // pipeline inserts it as `pending`), so flip it and keep the text.
      await ref.read(appDatabaseProvider).messagesDao.setDeliveryStatus(me.uid, msgId, 'failed');
      _textController.text = text;
      if (mounted) setState(() => _hasText = true);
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
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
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
      _showNotice(
        _isArabic
            ? 'تمت الجدولة لـ ${DateFormat('MMM d, HH:mm').format(picked)}'
            : 'Scheduled for ${DateFormat('MMM d, HH:mm').format(picked)}',
      );
  }

  Future<void> _startCall(String kind) async {
    final me = await _me();
    if (me == null || _isGroup) return;
    // A blocked person is blocked for calls too, not only for messages.
    if (await _peerBlocked(me)) {
      if (mounted) _showBlockedNotice();
      return;
    }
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

  /// Seals [source] on this device and uploads only the ciphertext. Returns
  /// the object path plus the base64 key that travels inside the message.
  Future<({String path, String key})> _uploadSealed(File source, String uid) async {
    final e2ee = ref.read(e2eeServiceProvider);
    final key = e2ee.newFileKey();
    final dir = await getTemporaryDirectory();
    final target = File('${dir.path}${Platform.pathSeparator}sealed_${_uuid.v4()}.bin');
    await e2ee.sealFile(source, key, target);
    final path = await ref
        .read(supabaseStorageServiceProvider)
        .uploadSealedFile(file: target, folder: 'chats/$uid');
    return (path: path, key: base64Encode(key));
  }

  /// Immediate studio images and video notes retain the local-only fallback.
  Future<void> _sendMediaResult(PreSendResult result,
      {required String messageType}) async {
    final scope = _attachments;
    final me = await _me();
    if (me == null) return;
    if (await _peerBlocked(me)) {
      _showBlockedNotice();
      return;
    }
    if (_blockedByNoServerPath()) return;
    final file = File(result.path);
    var size = 0;
    try {
      size = await file.length();
    } catch (_) {}

    final convId = _remoteConvId;
    if (convId != null) {
      try {
        if (messageType == 'image') {
          void checkThread() {
            if (!mounted || scope != _attachments || _remoteConvId != convId) {
              throw StateError('Thread changed');
            }
          }
          checkThread();
          final peerKey = _isGroup ? null : await _identityKeyOf(_targetUid);
          if (!_isGroup && peerKey == null) throw _noEncryptionKey();
          final sent = await sendPrivateSticker(
            service: ref.read(supabaseServiceProvider),
            chat: ref.read(supabaseChatServiceProvider),
            e2ee: ref.read(e2eeServiceProvider),
            sticker: Attachment.photo(result, size, 0),
            senderId: me.uid,
            senderName: me.displayName,
            conversationId: convId,
            notifyPeerUid: _isGroup ? null : _targetUid,
            toUid: _isGroup ? null : _targetUid,
            peerPublicKey: peerKey,
            checkThread: checkThread,
          );
          checkThread();
          await _storeRemoteRow(me, sent, countUnread: false);
          if (mounted && scope == _attachments) _scrollToBottom();
          return;
        }
        final peerKey = _isGroup ? null : await _identityKeyOf(_targetUid);
        if (!_isGroup && peerKey == null) throw _noEncryptionKey();
        final sealed = await _uploadSealed(file, me.uid);
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              notifyPeerUid: _isGroup ? null : _targetUid,
              senderName: me.displayName,
              toUid: _isGroup ? null : _targetUid,
              peerPublicKey: peerKey,
              type: messageType,
              body: result.caption.isNotEmpty
                  ? result.caption
                  : (result.path.split(Platform.pathSeparator).last),
              mediaPath: sealed.path,
              fileKey: sealed.key,
              fileName: result.path.split(Platform.pathSeparator).last,
              fileSizeBytes: size,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
        _scrollToBottom();
        return;
      } catch (e) {
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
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

  Future<void> _pickPhoto(ImageSource source, {int viewLimit = 0}) =>
      _pickAttachments(() async {
        final scope = _attachments;
        final picked = await ImagePicker().pickImage(source: source);
        if (picked == null || !mounted || scope != _attachments) return [];
        final result = await PreSendEditorScreen.show(
          context, filePath: picked.path, type: 'image', fileName: picked.name,
        );
        if (result == null) return [];
        return [Attachment.photo(result, await File(result.path).length(), viewLimit)];
      });

  Future<void> _pickDocument() => _pickAttachments(() async {
    // file_picker 12 defaults to multi-select and no eager bytes on Android.
    final files = await FilePicker.pickFiles();
    return [
      for (final file in files)
        Attachment.document(file.path ?? '', file.name, file.lengthSync() ?? -1),
    ];
  });

  Future<void> _pickAttachments(Future<List<Attachment>> Function() pick) async {
    if (!mounted || _picking || _owner == null) return;
    _picking = true;
    final scope = _attachments;
    bool current() => mounted && scope == _attachments;
    try {
      final me = await _me();
      if (!current() || me == null || me.uid != _owner) return;
      final files = await pick();
      if (!current() || files.isEmpty) return;
      final blocked = await _peerBlocked(me);
      if (!current()) return;
      if (blocked) {
        _showBlockedNotice();
        return;
      }
      if (_blockedByNoServerPath()) return;
      final target = _targetUid;
      final group = _isGroup;
      if (group && files.any((f) => f.viewLimit > 0)) {
        _showNotice(_isArabic ? 'العرض المحدود يحتاج محادثة فردية متصلة'
            : 'Limited views need a connected direct chat');
        return;
      }

      Future<void> guard(Attachment file, AttachmentAttempt attempt) async {
        attempt.check();
        final account = await _me();
        attempt.check();
        if (account?.uid != me.uid || !current()) throw StateError('Account changed');
        final blocked = await _peerBlocked(me);
        attempt.check();
        if (blocked) {
          _showBlockedNotice();
          throw StateError('Blocked');
        }
        if (file.conversationId != _remoteConvId) throw StateError('Thread changed');
      }

      scope.add(files, upload: (file, attempt, retry) async {
        await guard(file, attempt);
        attempt.check();
        return uploadSealedAttachment(
          ref.read(supabaseServiceProvider),
          ref.read(e2eeServiceProvider),
          me.uid,
          file,
          attempt,
          retry,
        );
      }, send: (file, attempt, path) async {
        await guard(file, attempt);
        attempt.check();
        if (ref.read(supabaseServiceProvider).client.auth.currentUser?.id != me.uid) {
          throw StateError('Session changed');
        }
        final peerKey = group ? null : await _identityKeyOf(target);
        if (!group && peerKey == null) throw _noEncryptionKey();
        final row = await ref.read(supabaseChatServiceProvider).sendMessage(
          attachmentId: file.id, checkAttachment: attempt.check,
          conversationId: file.conversationId, senderId: me.uid,
          notifyPeerUid: group ? null : target, senderName: me.displayName,
          toUid: group ? null : target, peerPublicKey: peerKey,
          fileKey: file.sealedKey,
          type: file.type, body: file.body, attachmentPath: path, fileName: file.name,
          fileSizeBytes: file.size, metadata: file.metadata,
        );
        attempt.check();
        await _storeRemoteRow(me, row, countUnread: false);
        if (current()) _scrollToBottom();
      });
    } catch (e) {
      if (current()) _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
    } finally {
      _picking = false;
    }
  }

  /// Opens the sticker and GIF studio in picker mode and sends the chosen file
  /// as an image. Until now the studio had no way in from the app.
  Future<void> _pickSticker() async {
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const StickerStudioScreen(pickerMode: true),
      ),
    );
    if (path == null || !mounted) return;
    await _sendMediaResult(
      PreSendResult(path: path, caption: '', type: 'image'),
      messageType: 'image',
    );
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
      if (convId != null) {
        final peerKey = _isGroup ? null : await _identityKeyOf(_targetUid);
        if (!_isGroup && peerKey == null) throw _noEncryptionKey();
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              type: 'location',
              body: body,
              notifyPeerUid: _isGroup ? null : _targetUid,
              senderName: me.displayName,
              toUid: _isGroup ? null : _targetUid,
              peerPublicKey: peerKey,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
      } else {
        if (_isGroup) {
          _blockedByNoServerPath();
          return;
        }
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
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  void _showAttachSheet() {
    final et = EditorialTokens.of(context);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_rounded, color: et.ink),
              title: Text(_isArabic ? 'صورة من المعرض' : 'Gallery photo'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: Icon(Icons.camera_alt_rounded, color: et.ink),
              title: Text(_isArabic ? 'التقاط صورة' : 'Take a photo'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: Icon(Icons.filter_1_rounded, color: et.ink),
              title: Text(_isArabic ? 'صورة تُعرض مرة واحدة' : 'Photo, view once'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.gallery, viewLimit: 1);
              },
            ),
            ListTile(
              leading: Icon(Icons.filter_2_rounded, color: et.ink),
              title: Text(_isArabic ? 'صورة تُعرض مرتين' : 'Photo, view twice'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickPhoto(ImageSource.gallery, viewLimit: 2);
              },
            ),
            ListTile(
              leading: Icon(Icons.emoji_emotions_outlined, color: et.ink),
              title: Text(_isArabic ? 'ملصق أو GIF' : 'Sticker or GIF'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickSticker();
              },
            ),
            ListTile(
              leading: Icon(Icons.description_rounded, color: et.ink),
              title: Text(_isArabic ? 'مستند / ملف' : 'Document / file'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickDocument();
              },
            ),
            ListTile(
              leading: Icon(Icons.place_rounded, color: et.ink),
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
          _showNotice(
            _isArabic
                ? 'اسمح بالوصول إلى الميكروفون لتسجيل مقطع صوتي'
                : 'Allow microphone access to record a voice note',
          );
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
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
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
    if (convId != null) {
      try {
        final peerKey = _isGroup ? null : await _identityKeyOf(_targetUid);
        if (!_isGroup && peerKey == null) throw _noEncryptionKey();
        final sealed = await _uploadSealed(File(path), me.uid);
        final sent = await ref.read(supabaseChatServiceProvider).sendMessage(
              conversationId: convId,
              senderId: me.uid,
              notifyPeerUid: _isGroup ? null : _targetUid,
              senderName: me.displayName,
              toUid: _isGroup ? null : _targetUid,
              peerPublicKey: peerKey,
              type: 'voice',
              body: 'Voice message',
              mediaPath: sealed.path,
              fileKey: sealed.key,
              fileName: 'voice.m4a',
              durationMs: duration.inMilliseconds,
            );
        await _storeRemoteRow(me, sent, countUnread: false);
        _scrollToBottom();
      } catch (e) {
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
      }
    } else if (mounted) {
      _showNotice(
        _isArabic
            ? 'المقاطع الصوتية تحتاج اتصالاً بالخدمة'
            : 'Voice notes need the cloud service connection',
      );
    }
  }

  /// Follows new messages only when the reader is already at the bottom, so
  /// an incoming message never yanks the view away from history they are
  /// reading. [force] is for opening a thread and for a send.
  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (!force && position.pixels < position.maxScrollExtent - 120) return;
      _scrollController.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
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

  /// Sealed media has no URL an external player could open. Download the
  /// ciphertext, open it here, and hand the player a temporary plaintext file.
  Future<File?> _sealedMediaFile(Message msg) async {
    final path = cachedAttachmentPath(msg.metadataJson);
    final key = attachmentFileKey(msg.metadataJson);
    if (path == null || key == null) return null;
    final reader = ChatAttachmentReader(
      ref.read(supabaseServiceProvider),
      msg.ownerUid,
      ref.read(e2eeServiceProvider),
    );
    final bytes = await reader.photo(path, key: key);
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}media_${msg.id}');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  // Unreferenced: voice playback / media open / location preview are not
  // wired into the thread UI right now. Kept pending a decision.
  // ignore: unused_element
  Future<void> _toggleVoicePlayback(Message msg) async {
    try {
      if (_playingMessageId == msg.id) {
        await _audioPlayer.pause();
        setState(() => _playingMessageId = null);
        return;
      }
      final sealed = await _sealedMediaFile(msg);
      final url = _mediaUrlSync(msg);
      if (sealed != null) {
        await _audioPlayer.play(DeviceFileSource(sealed.path));
      } else if (url != null) {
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
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  // A local cache path alone is not a URL the external launcher can open.
  // Sealed media has no URL at all: it is decrypted first, then opened.
  Uri? _openableMediaUri(Message msg) {
    if (attachmentFileKey(msg.metadataJson) != null) return null;
    final uri = Uri.tryParse(_mediaUrlSync(msg) ?? '');
    if (uri == null || uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) return null;
    return uri;
  }

  Future<void> _openMessageMedia(Message msg) async {
    if (msg.type == 'location') {
      final parts = msg.body.split(',');
      if (parts.length == 2) {
        await launchUrl(
          Uri.parse(
              'https://www.openstreetmap.org/?mlat=${parts[0]}&mlon=${parts[1]}#map=15/${parts[0]}/${parts[1]}'),
          mode: LaunchMode.externalApplication,
        );
      }
      return;
    }
    final sealed = await _sealedMediaFile(msg);
    if (sealed != null) {
      await Share.shareXFiles([XFile(sealed.path)]);
      return;
    }
    final uri = _openableMediaUri(msg);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  // Unreferenced: voice playback / media open / location preview are not
  // wired into the thread UI right now. Kept pending a decision.
  // ignore: unused_element
  Widget _locationPreview(Message msg) {
    final et = EditorialTokens.of(context);
    final parts = msg.body.split(',');
    if (parts.length != 2) {
      return Container(
        height: 110,
        color: et.ink.withValues(alpha: 0.06),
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
            color: et.ink.withValues(alpha: 0.06),
            child: const Center(child: Icon(Icons.place_rounded, size: 34)),
          ),
        ),
        Container(
          width: 240,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          color: Colors.black.withValues(alpha: 0.15),
          child: Text(
            _isArabic ? 'الموقع الحالي · اضغط للفتح' : 'Current location · tap to open',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  /// Thread text for a view-limited photo. The sender sees what they set; the
  /// receiver sees how many opens are left, then OPENED.
  String _viewLimitedLabel(Message msg, bool mine) {
    final once = msg.maxViews == 1;
    if (!mine && msg.viewCount >= msg.maxViews) {
      return _isArabic ? 'تم الفتح' : 'OPENED';
    }
    if (mine) {
      return _isArabic
          ? (once ? 'صورة · مرة واحدة' : 'صورة · مرتان')
          : (once ? 'PHOTO · VIEW ONCE' : 'PHOTO · VIEW TWICE');
    }
    final left = msg.maxViews - msg.viewCount;
    return _isArabic
        ? 'صورة · $left متبقية · اضغط مطولاً للعرض'
        : 'PHOTO · $left LEFT · HOLD TO VIEW';
  }

  final _openingAttachments = <String>{};

  Future<void> _openAttachment(Message msg, {bool limited = false}) async {
    if (limited != (msg.maxViews > 0) || !_openingAttachments.add(msg.id)) return;
    final scope = _attachments;
    bool current() => mounted && scope == _attachments &&
        msg.ownerUid == _owner && msg.conversationId == _targetUid;
    void unavailable() {
      if (current()) _showNotice(attachmentUnavailable(_isArabic));
    }
    try {
      if (!current()) return;
      final path = cachedAttachmentPath(msg.metadataJson);
      final key = attachmentFileKey(msg.metadataJson);
      final reader = ChatAttachmentReader(
        ref.read(supabaseServiceProvider),
        msg.ownerUid,
        ref.read(e2eeServiceProvider),
      );
      if (msg.type == 'file' && !limited) {
        final opened = await reader.openDocument(path,
          maxViews: msg.maxViews,
          key: key,
          open: (uri) async => current() &&
              (uri.isScheme('file')
                  ? await Share.shareXFiles([XFile(uri.toFilePath())]).then((_) => true)
                  : await launchUrl(uri, mode: LaunchMode.externalApplication)));
        if (!opened) unavailable();
        return;
      }
      if (msg.type != 'image' || (limited &&
          (msg.senderUid == _owner || msg.viewCount >= msg.maxViews))) return;
      final bytes = await reader.photo(path, key: key);
      if (!current()) return;
      if (bytes == null) {
        unavailable();
        return;
      }
      // Never launch a limited photo. Recheck and count before showing it,
      // but don't spend a view on an authorization or download failure.
      if (limited) {
        final db = ref.read(appDatabaseProvider);
        final allowed = await db.transaction(() async {
          final fresh = await db.messagesDao.getMessage(msg.ownerUid, msg.id);
          if (!current() || fresh == null || fresh.viewCount >= fresh.maxViews ||
              fresh.maxViews != msg.maxViews || cachedAttachmentPath(fresh.metadataJson) != path) {
            return false;
          }
          await db.messagesDao.incrementEphemeralView(msg.ownerUid, msg.id);
          return true;
        });
        if (!allowed || !current()) return;
      }
      await _showPhoto(bytes);
    } catch (_) {
      unavailable();
    } finally {
      _openingAttachments.remove(msg.id);
    }
  }

  Future<void> _showPhoto(Uint8List bytes) async {
    final editorial = EditorialTokens.of(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: editorial.paper,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  child: Center(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Text(
                        attachmentUnavailable(_isArabic),
                        style: TextStyle(
                          fontSize: 10.5,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w700,
                          color: editorial.inkFaint,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              InkWell(
                onTap: () => Navigator.of(ctx).pop(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 28),
                  child: Text(
                    _isArabic ? 'إغلاق' : 'CLOSE',
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w700,
                      color: editorial.accent,
                    ),
                  ),
                ),
              ),
            ],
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
            if (msg.type == 'text' || msg.type == 'gif')
              ListTile(
                leading: const Icon(Icons.forward_rounded),
                title: Text(_isArabic ? 'إعادة توجيه' : 'Forward'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _forwardMessage(msg);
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
            ListTile(
              leading: Icon(msg.isPinned ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(msg.isPinned
                  ? (_isArabic ? 'إلغاء التثبيت' : 'Unpin')
                  : (_isArabic ? 'تثبيت' : 'Pin')),
              onTap: () async {
                final me = await _me();
                if (me != null) {
                  await ref
                      .read(appDatabaseProvider)
                      .messagesDao
                      .togglePinMessage(me.uid, msg.id, !msg.isPinned);
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            if (!isMe && msg.type == 'image' && msg.maxViews > 0 &&
                msg.viewCount < msg.maxViews && cachedAttachmentPath(msg.metadataJson) != null)
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: Text(_isArabic
                    ? 'عرض الصورة (${msg.maxViews - msg.viewCount} متبقية)'
                    : 'View photo (${msg.maxViews - msg.viewCount} left)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openAttachment(msg, limited: true);
                },
              ),
            if (isMe)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(_isArabic ? 'حذف من عندي' : 'Delete for me'),
                onTap: () async {
                  final me = await _me();
                  if (me != null) {
                    await ref.read(appDatabaseProvider).messagesDao.deleteMessage(me.uid, msg.id);
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            if (isMe && _withinDeleteWindow(msg))
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: Text(
                  _isArabic ? 'حذف للجميع' : 'Delete for everyone',
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _deleteForEveryone(msg);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final et = EditorialTokens.of(context);
    final title = (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;

    // Liquid glass host for the composer: the scaffold is captured as the
    // composite backdrop and only the input/send bar is drawn above it, so the
    // bar lenses the wallpaper and the bubbles scrolling underneath. Bubbles
    // stay flat.
    return GlassScaffoldHost(
      controller: ref.watch(glassSettingsProvider),
      // The wallpaper this conversation was given, painted behind the thread
      // and lensed by the glass composer. It is presentation only: nothing
      // about the message path changes with it.
      wallpaper: ChatWallpaperView(
        spec: ref.watch(appearanceProvider).value.wallpaperFor(_targetUid),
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
                  avatar: widget.avatar ?? '',
                  kind: widget.kind,
                  onSearchRequested: _toggleSearch,
                ),
              ),
            ),
            child: Row(
              children: [
                UserAvatar(avatar: widget.avatar, radius: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500)),
                      if (_presenceLabel != null)
                        Text(_presenceLabel!,
                            maxLines: 1,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _presenceLabel == 'online' || _presenceLabel == 'متصل الآن'
                                  ? et.accent
                                  : et.inkFaint,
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
              onPressed: _toggleSearch,
            ),
            _overflowMenuButton(),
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
            if (_searchOpen) _searchLine(),
            Expanded(
              child: RefreshIndicator(
                // Pull-to-refresh on every page: a thread that has stopped
                // updating recovers by pulling instead of force-quitting.
                color: et.accent,
                backgroundColor: et.paper,
                onRefresh: _pullToRefresh,
                child: ColoredBox(
                color: et.paper,
                child: StreamBuilder<LocalAccount?>(
                    stream: _accountStream,
                    builder: (context, accSnap) {
                      final me = accSnap.data;
                      if (me == null) return const SizedBox.shrink();
                      return StreamBuilder<List<Message>>(
                        key: ValueKey('thread-$_threadReload'),
                        stream: _messageStream(me.uid),
                        builder: (context, snap) {
                          final allMessages = snap.data ?? [];
                          final messages = _filterBySearch(allMessages);
                          if (snap.hasError) {
                            return EditorialStateView(
                              phase: EditorialPhase.failure,
                              headline: _isArabic
                                  ? 'تعذّر تحميل المحادثة'
                                  : "Couldn't load this conversation",
                              body: _isArabic
                                  ? 'تحقّق من الاتصال وحاول مرة أخرى.'
                                  : 'Check your connection and try again.',
                              actionLabel: _isArabic ? 'إعادة المحاولة' : 'Retry',
                              // The perf change caches the message stream in a field, so a retry
                              // must drop it as well as bump the key, or it would re-listen to
                              // the same failed stream.
                              onAction: () => setState(() {
                                _messagesStream = null;
                                _threadReload++;
                              }),
                              populated: const SizedBox.shrink(),
                            );
                          }
                          if (snap.connectionState == ConnectionState.waiting &&
                              allMessages.isEmpty) {
                            return const EditorialStateView(
                              phase: EditorialPhase.loading,
                              loadingIsThread: true,
                              populated: SizedBox.shrink(),
                            );
                          }
                          if (allMessages.isNotEmpty && messages.isEmpty) {
                            return _noMatches();
                          }
                          if (messages.isEmpty) {
                            return _EmptyThread(
                              title: widget.title,
                              dateline: DateFormat('EEEE · d MMMM')
                                  .format(DateTime.now())
                                  .toUpperCase(),
                              onStart: _composerFocus.requestFocus,
                            );
                          }
                          _sendReadReceipts(me, allMessages);
                          if (!_focusDone &&
                              widget.focusMessageId != null &&
                              allMessages.isNotEmpty) {
                            _focusDone = true;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _jumpToMessage(widget.focusMessageId!);
                            });
                          }
                          final byId = {for (final m in allMessages) m.id: m};
                          _shownMessages = messages;
                          _allMessages = allMessages;
                          final thread = EditorialThread(
                            controller: _scrollController,
                            isGroup: _isGroup,
                            highlightQuery: _searchQuery.trim().isEmpty
                                ? null
                                : _searchQuery.trim(),
                            activeId: _activeHitId,
                            keyFor: (m) =>
                                _messageKeys.putIfAbsent(m.id, () => GlobalKey()),
                            onQuoteTap: (m) {
                              final id = m.replyTo?.messageId;
                              if (id != null) _jumpToMessage(id);
                            },
                            messages: [
                              for (final msg in messages)
                                EditorialMessage(
                                  id: msg.id,
                                  body: _editorialBody(msg, me.uid),
                                  mine: msg.senderUid == me.uid,
                                  state: EditorialDelivery.parse(msg.deliveryStatus),
                                  createdAt: msg.createdAt,
                                  senderName: _isGroup ? msg.senderName : null,
                                  type: msg.type,
                                  durationMs: msg.durationMs,
                                  playing: _playingMessageId == msg.id,
                                  replyTo: _quoteFor(msg, byId, me.uid),
                                  // A location keeps its map preview; tapping
                                  // it opens the map app.
                                  preview: msg.type == 'location' && msg.maxViews == 0
                                      ? _locationPreview(msg)
                                      : null,
                                  onTap: _messageTap(msg),
                                ),
                            ],
                            onRetry: _retryMessage,
                            onLongPress: (m) => _messageActions(
                              messages.firstWhere((e) => e.id == m.id, orElse: () => messages.first),
                              m.mine,
                            ),
                            onSwipeReply: (m) => setState(() => _replyTo =
                                messages.firstWhere((e) => e.id == m.id)),
                          );
                          final pinned =
                              messages.where((m) => m.isPinned).lastOrNull;
                          if (pinned == null) return thread;
                          return Column(
                            children: [
                              _pinnedLine(pinned, me.uid),
                              Expanded(child: thread),
                            ],
                          );
                        },
                      );
                    },
                ),
              ),
              ),
            ),
            if (_notice != null) _noticeLine(),
            if (_needsFriend) _friendGate(),
            ListenableBuilder(
              listenable: _attachments,
              builder: (_, _) => AttachmentRows(queue: _attachments, arabic: _isArabic),
            ),
            _composer(theme),
          ],
        ),
      ),
    );
  }

  /// Pull-to-refresh on the thread: drop the cached stream and listen again.
  Future<void> _pullToRefresh() async {
    setState(() {
      _messagesStream = null;
      _threadReload++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
    if (_searchOpen) _searchFocus.requestFocus();
  }

  /// The thread's overflow menu. It lists only the entries whose behaviour
  /// exists in this tree: View contact, Search, Report, Block, Mute
  /// notifications, then Media links and docs, Clear chat and Export chat.
  Widget _overflowMenuButton() {
    return PopupMenuButton<_ChatMenuAction>(
      tooltip: _isArabic ? 'خيارات' : 'More options',
      icon: const Icon(Icons.more_vert_rounded),
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: _onMenuAction,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _ChatMenuAction.viewContact,
          child: Text(_isArabic ? 'عرض جهة الاتصال' : 'View contact'),
        ),
        PopupMenuItem(
          value: _ChatMenuAction.search,
          child: Text(_isArabic ? 'بحث' : 'Search'),
        ),
        PopupMenuItem(
          value: _ChatMenuAction.customise,
          child: Text(_isArabic ? 'تخصيص المحادثة' : 'Customise chat'),
        ),
        if (!_isGroup) ...[
          PopupMenuItem(
            value: _ChatMenuAction.report,
            child: Text(_isArabic ? 'إبلاغ' : 'Report'),
          ),
          PopupMenuItem(
            value: _ChatMenuAction.block,
            child: Text(_isArabic ? 'حظر' : 'Block'),
          ),
        ],
        PopupMenuItem(
          value: _ChatMenuAction.mute,
          child: Text(_isArabic ? 'كتم الإشعارات' : 'Mute notifications'),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _ChatMenuAction.media,
          child: Text(_isArabic
              ? 'الوسائط والروابط والمستندات'
              : 'Media, links and docs'),
        ),
        PopupMenuItem(
          value: _ChatMenuAction.clearChat,
          child: Text(_isArabic ? 'مسح المحادثة' : 'Clear chat'),
        ),
        PopupMenuItem(
          value: _ChatMenuAction.exportChat,
          child: Text(_isArabic ? 'تصدير المحادثة' : 'Export chat'),
        ),
      ],
    );
  }

  Future<void> _onMenuAction(_ChatMenuAction action) async {
    switch (action) {
      case _ChatMenuAction.viewContact:
        _openContactInfo();
      case _ChatMenuAction.search:
        _toggleSearch();
      case _ChatMenuAction.customise:
        _openAppearance();
      case _ChatMenuAction.report:
        await _reportPeer();
      case _ChatMenuAction.block:
        await _toggleBlockPeer();
      case _ChatMenuAction.mute:
        await _showMuteSheet();
      case _ChatMenuAction.media:
        _openMediaGallery();
      case _ChatMenuAction.clearChat:
        await _clearChat();
      case _ChatMenuAction.exportChat:
        await _exportChat();
    }
  }

  void _openContactInfo() {
    final title =
        (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContactInfoScreen(
          conversationId: _targetUid,
          peerUid: _isGroup ? null : _targetUid,
          title: title,
          avatar: widget.avatar ?? '',
          kind: widget.kind,
          onSearchRequested: _toggleSearch,
        ),
      ),
    );
  }

  void _openAppearance() {
    final title =
        (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppearanceScreen(
          conversationId: _targetUid,
          conversationTitle: title,
        ),
      ),
    );
  }

  void _openMediaGallery() {
    final title =
        (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationMediaScreen(
          conversationId: _targetUid,
          title: title,
        ),
      ),
    );
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _showMuteSheet() async {
    final settings = ref.read(appDatabaseProvider).settingsDao;
    final raw = await settings.getString('mute_until_$_targetUid');
    final until = DateTime.tryParse(raw ?? '');
    final muted = until != null && until.isAfter(DateTime.now());
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              title: Text(_isArabic ? 'كتم لمدة 8 ساعات' : 'Mute for 8 hours'),
              onTap: () {
                Navigator.of(ctx).pop();
                _setChatMuted(DateTime.now().add(const Duration(hours: 8)));
              },
            ),
            ListTile(
              title: Text(_isArabic ? 'كتم لمدة أسبوع' : 'Mute for 1 week'),
              onTap: () {
                Navigator.of(ctx).pop();
                _setChatMuted(DateTime.now().add(const Duration(days: 7)));
              },
            ),
            ListTile(
              title: Text(_isArabic ? 'كتم دائم' : 'Mute always'),
              onTap: () {
                Navigator.of(ctx).pop();
                _setChatMuted(DateTime(2100));
              },
            ),
            if (muted)
              ListTile(
                title: Text(_isArabic ? 'إلغاء الكتم' : 'Unmute'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _setChatMuted(null);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Same setting the chat list reads, so the muted state shows up there.
  Future<void> _setChatMuted(DateTime? until) async {
    final settings = ref.read(appDatabaseProvider).settingsDao;
    if (until == null) {
      await settings.remove('mute_until_$_targetUid');
    } else {
      await settings.setString(
        'mute_until_$_targetUid',
        until.toIso8601String(),
      );
    }
    _showNotice(until == null
        ? (_isArabic ? 'تم إلغاء كتم الإشعارات' : 'Notifications unmuted')
        : (_isArabic
            ? 'تم كتم إشعارات هذه المحادثة'
            : 'Notifications muted for this chat'));
  }

  Future<void> _clearChat() async {
    final me = await _me();
    if (me == null) return;
    final confirmed = await _confirmAction(
      title: _isArabic ? 'مسح المحادثة؟' : 'Clear chat?',
      message: _isArabic
          ? 'سيتم حذف كل رسائل هذه المحادثة من هذا الجهاز.'
          : 'All messages in this chat will be deleted from this device.',
      confirmLabel: _isArabic ? 'مسح' : 'Clear',
    );
    if (!confirmed) return;
    await ref
        .read(appDatabaseProvider)
        .messagesDao
        .clearChatHistory(me.uid, _targetUid);
    _showNotice(_isArabic ? 'تم مسح المحادثة' : 'Chat cleared');
  }

  Future<void> _exportChat() async {
    final me = await _me();
    if (me == null) return;
    final title =
        (widget.title != null && widget.title!.isNotEmpty) ? widget.title! : _targetUid;
    try {
      await exportChatTranscript(
        db: ref.read(appDatabaseProvider),
        myUid: me.uid,
        conversationId: _targetUid,
        title: title,
        isArabic: _isArabic,
      );
    } catch (error) {
      _showNotice(friendlyErrorMessage(error, isArabic: _isArabic));
    }
  }

  Future<void> _toggleBlockPeer() async {
    final me = await _me();
    if (me == null || _isGroup) return;
    final db = ref.read(appDatabaseProvider);
    final contact = await db.contactsDao.getContact(me.uid, _targetUid);
    final blocked = contact?.isBlocked ?? false;
    final name = (widget.title != null && widget.title!.isNotEmpty)
        ? widget.title!
        : _targetUid;
    final confirmed = await _confirmAction(
      title: blocked
          ? (_isArabic ? 'إلغاء حظر $name؟' : 'Unblock $name?')
          : (_isArabic ? 'حظر $name؟' : 'Block $name?'),
      message: blocked
          ? (_isArabic
              ? 'سيتمكن من مراسلتك والاتصال بك مرة أخرى.'
              : 'They will be able to message and call you again.')
          : (_isArabic
              ? 'جهات الاتصال المحظورة لا تستطيع مراسلتك أو الاتصال بك.'
              : 'Blocked contacts cannot message or call you.'),
      confirmLabel: blocked
          ? (_isArabic ? 'إلغاء الحظر' : 'Unblock')
          : (_isArabic ? 'حظر' : 'Block'),
    );
    if (!confirmed) return;
    // The local row is what the senders check; the server row keeps the block
    // in place across devices when the backend is reachable.
    await db.contactsDao.setBlocked(me.uid, _targetUid, !blocked);
    try {
      await ContactActions.setBlocked(me.uid, _targetUid, !blocked);
    } catch (_) {
      // Offline: the local block above still holds on this device.
    }
    _showNotice(blocked
        ? (_isArabic ? 'تم إلغاء حظر $name' : '$name unblocked')
        : (_isArabic ? 'تم حظر $name' : '$name blocked'));
  }

  Future<void> _reportPeer() async {
    final me = await _me();
    if (me == null || _isGroup) return;
    if (!supabaseService.isReady) {
      _showNotice(_isArabic
          ? 'الإبلاغ يحتاج إلى اتصال.'
          : 'Reporting needs a connection.');
      return;
    }
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                _isArabic ? 'سبب الإبلاغ' : 'Report reason',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final option in ContactActions.reportReasons)
              ListTile(
                title: Text(option),
                onTap: () => Navigator.of(ctx).pop(option),
              ),
          ],
        ),
      ),
    );
    if (reason == null) return;
    try {
      await ContactActions.reportUser(
        myUid: me.uid,
        peerUid: _targetUid,
        reason: reason,
      );
      _showNotice(_isArabic
          ? 'تم إرسال البلاغ. شكراً لمساعدتنا في الحفاظ على أمان Chat Pro.'
          : 'Report submitted. Thanks for keeping Chat Pro safe.');
    } catch (error) {
      _showNotice(friendlyErrorMessage(error, isArabic: _isArabic));
    }
  }

  /// Keeps the messages whose text or file name contains the query. An empty
  /// query keeps everything, so closing search restores the full thread.
  List<Message> _filterBySearch(List<Message> messages) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return messages;
    return [
      for (final m in messages)
        if (m.body.toLowerCase().contains(q) ||
            (m.fileName ?? '').toLowerCase().contains(q))
          m,
    ];
  }

  /// One hairline-ruled line under the app bar. Same small print as the
  /// thread's delivery labels: no field box, no fill, no new colour.
  Widget _searchLine() {
    final editorial = EditorialTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(28, 10, 20, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: editorial.ruleInk.withValues(
                alpha: EditorialTokens.dividerOpacity),
            width: EditorialTokens.dividerThickness,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              onChanged: (v) {
                setState(() {
                  _searchQuery = v;
                  _hitIndex = 0;
                  _activeHitId = null;
                });
              },
              textInputAction: TextInputAction.search,
              cursorColor: editorial.accent,
              style: TextStyle(fontSize: 17, color: editorial.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                hintText: _isArabic ? 'ابحث في هذه المحادثة' : 'SEARCH THIS CHAT',
                hintStyle: TextStyle(
                  fontSize: 10.5,
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.w600,
                  color: editorial.inkFaint,
                ),
              ),
            ),
          ),
          if (_searchQuery.trim().isNotEmpty) ...[
            Text(
              '${(_filterBySearch(_allMessages).isEmpty ? 0 : _hitIndex + 1)}'
              '/${_filterBySearch(_allMessages).length}',
              style: TextStyle(
                fontSize: 11.5,
                color: editorial.inkFaint,
                fontWeight: FontWeight.w600,
              ),
            ),
            IconButton(
              tooltip: _isArabic ? 'النتيجة السابقة' : 'Previous match',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
              onPressed: _filterBySearch(_allMessages).isEmpty
                  ? null
                  : () => _stepHit(-1),
            ),
            IconButton(
              tooltip: _isArabic ? 'النتيجة التالية' : 'Next match',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
              onPressed: _filterBySearch(_allMessages).isEmpty
                  ? null
                  : () => _stepHit(1),
            ),
          ],
          InkWell(
            onTap: _toggleSearch,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.close_rounded, size: 16, color: editorial.inkFaint),
            ),
          ),
        ],
      ),
    );
  }

  /// Shown instead of the thread when the query matches nothing.
  Widget _noMatches() {
    final editorial = EditorialTokens.of(context);
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
        child: Text(
          _isArabic ? 'لا نتائج' : 'NO MATCHES',
          style: TextStyle(
            fontSize: 10.5,
            letterSpacing: 1.3,
            fontWeight: FontWeight.w600,
            color: editorial.inkFaint,
          ),
        ),
      ),
    );
  }

  /// The newest pinned message, as one hairline-ruled line above the thread.
  /// Small-caps label, one line of ink, no card and no fill.
  Widget _pinnedLine(Message pinned, String myUid) {
    final editorial = EditorialTokens.of(context);
    final text = pinned.type == 'image'
        ? (pinned.fileName ?? (_isArabic ? 'صورة' : 'Photo'))
        : pinned.body;
    return Container(
      padding: const EdgeInsets.fromLTRB(28, 10, 20, 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: editorial.ruleInk.withValues(
                alpha: EditorialTokens.dividerOpacity),
            width: EditorialTokens.dividerThickness,
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            _isArabic ? 'مثبّت' : 'PINNED',
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w700,
              color: editorial.accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: editorial.ink),
            ),
          ),
          InkWell(
            onTap: () => ref
                .read(appDatabaseProvider)
                .messagesDao
                .togglePinMessage(myUid, pinned.id, false),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(
                _isArabic ? 'إلغاء' : 'UNPIN',
                style: TextStyle(
                  fontSize: 10.5,
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.w600,
                  color: editorial.inkFaint,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The step that is missing before this thread can exist: a friend request,
  /// or accepting the one the peer already sent.
  Widget _friendGate() {
    final et = EditorialTokens.of(context);
    final label = switch (_friendState) {
      'requested_out' => _isArabic ? 'تم إرسال طلب الصداقة. المحادثة تفتح بعد القبول.' : 'Friend request sent. This chat opens when they accept.',
      'requested_in' => _isArabic ? 'أرسل لك طلب صداقة. اقبله لبدء المحادثة.' : 'They sent you a friend request. Accept it to chat.',
      _ => _isArabic ? 'المحادثات للأصدقاء فقط.' : 'Chats are for friends.',
    };
    final action = switch (_friendState) {
      'none' => (_isArabic ? 'إضافة صديق' : 'Add friend', _sendFriendRequest),
      'requested_in' => (_isArabic ? 'قبول' : 'Accept', _acceptFriendRequest),
      _ => (null, null),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 12, color: et.inkFaint)),
          ),
          if (action.$1 != null)
            TextButton(
              onPressed: action.$2,
              child: Text(action.$1!),
            ),
        ],
      ),
    );
  }

  Future<void> _sendFriendRequest() async {
    final me = await _me();
    if (me == null) return;
    try {
      Map<String, dynamic>? profile;
      try {
        profile = await ref
            .read(relayRepositoryProvider)
            .fetchAndCachePeerProfile(me.uid, _targetUid, forceRefresh: true);
      } catch (_) {}
      // The header title is the only name this screen is guaranteed to have
      // when the profile lookup fails, and it can be null.
      final peerTitle = widget.title ?? '';
      await ref.read(friendServiceProvider).sendRequest(
        myUid: me.uid,
        peerProfile: {
          'uid': _targetUid,
          'username': profile?['username'] ?? peerTitle.replaceAll('@', ''),
          'displayName': profile?['displayName'] ??
              (peerTitle.isEmpty ? _targetUid : peerTitle),
          'avatar': profile?['avatar'] ?? widget.avatar,
          'identityKey': profile?['identityKey'] ?? '',
        },
      );
      if (mounted) setState(() => _friendState = 'requested_out');
    } catch (e) {
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  Future<void> _acceptFriendRequest() async {
    final me = await _me();
    if (me == null) return;
    try {
      await ref.read(friendServiceProvider).acceptRequest(me.uid, _targetUid);
      if (!mounted) return;
      setState(() {
        _needsFriend = false;
        _friendState = 'none';
      });
      await _initRemoteSync();
    } catch (e) {
      _showNotice(friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  /// Inline notice above the composer. Replaces the SnackBar this screen used
  /// to raise: it sits in the layout, so it never covers a message.
  Widget _noticeLine() {
    final editorial = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _notice!,
              style: TextStyle(fontSize: 12, color: editorial.inkFaint),
            ),
          ),
          InkWell(
            onTap: () => setState(() => _notice = null),
            child: Icon(Icons.close_rounded, size: 16, color: editorial.inkFaint),
          ),
        ],
      ),
    );
  }

  Widget _composer(ThemeData theme) {
    final et = EditorialTokens.of(context);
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
                  color: et.ink.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border(left: BorderSide(color: et.accent, width: 3)),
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
                  color: et.ink.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.fiber_manual_record_rounded, color: et.accent, size: 14),
                    const SizedBox(width: 8),
                    _WaveformBars(color: et.accent),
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
                    textController: _textController,
                    hint: _isArabic ? 'رسالة…' : 'Message…',
                    // Enter inserts a newline in the chat composer; sending is
                    // the dedicated button beside the bar.
                    focusNode: _composerFocus,
                    onSend: _hasText
                        ? _sendMessage
                        : () => setState(() => _videoNoteMode = !_videoNoteMode),
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    leading: IconButton(
                      icon: const Icon(Icons.emoji_emotions_outlined),
                      onPressed: _showEmojiPicker,
                    ),
                    trailing: [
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
                            color: et.accent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _hasText
                                ? Icons.send_rounded
                                : _videoNoteMode
                                    ? Icons.videocam_rounded
                                    : Icons.mic_rounded,
                            color: et.paper,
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

/// First-run thread: one line of type, nothing else.
///
/// Ported from the harness empty state, not copied: the harness shipped a
/// fixed "FRIDAY, 4 DECEMBER" and a dead NEW CHAT tap, so the dateline is the
/// real date and the dead tap is gone.
class _EmptyThread extends StatelessWidget {
  const _EmptyThread({required this.title, this.dateline = '', this.onStart});

  final String? title;
  final String dateline;

  /// Puts the cursor in the composer: the one action an empty thread has.
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      // Scrollable even with one line, so the pull-to-refresh above still
      // works on a conversation that has nothing in it yet.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: EditorialTokens.listBottomPadding),
      children: [
        // No dateline and no oversized title: the app bar already says which
        // conversation this is. One quiet line, and the composer's own action.
        EditorialStateMessage(
          body: ar
              ? 'لا توجد رسائل بعد. اكتب أول رسالة أدناه.'
              : 'No messages yet. Write the first one below.',
          actionLabel: ar ? 'اكتب رسالة' : 'Write a message',
          onAction: onStart,
        ),
      ],
    );
  }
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
                  color: EditorialTokens.of(context).ink.withValues(alpha: 0.06),
                  child: Icon(Icons.videocam_rounded, color: EditorialTokens.of(context).inkFaint, size: 40),
                ),
        ),
      ),
    );
  }
}

enum _ChatMenuAction {
  viewContact,
  search,
  customise,
  report,
  block,
  mute,
  media,
  clearChat,
  exportChat,
}
