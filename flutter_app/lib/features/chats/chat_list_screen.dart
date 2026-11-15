import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/theme/app_theme.dart';
import '../stickers/sticker_studio_screen.dart';
import 'chat_service.dart';
import 'media_widgets.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.title,
    required this.avatar,
    this.kind = 'direct',
  });

  final String conversationId;
  final String title;
  final String avatar;
  final String kind;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  bool _searchMode = false;
  String _searchQuery = '';
  Message? _replyTo;
  int _ephemeralViews = 0; // 0 = normal, 1 = View Once, 2 = View Twice
  bool _peerConnected = false;
  bool _peerTyping = false;
  bool _isScreenSharing = false;
  double? _uploadProgress;
  RTCVideoRenderer? _remoteScreenRenderer;
  StreamSubscription<P2pEvent>? _p2pSub;

  @override
  void initState() {
    super.initState();
    _initP2p();
  }

  Future<void> _initP2p() async {
    final p2p = ref.read(webRtcP2pServiceProvider);
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    if (me == null) return;

    _peerConnected = p2p.isPeerConnected(widget.conversationId);
    _p2pSub = p2p.events.listen((event) async {
      if (event.peerUid != widget.conversationId || !mounted) return;
      if (event is P2pConnectionEvent) {
        setState(() => _peerConnected = event.connected);
      } else if (event is P2pTypingEvent) {
        setState(() => _peerTyping = event.isTyping);
      } else if (event is P2pScreenStreamEvent) {
        _remoteScreenRenderer ??= RTCVideoRenderer();
        await _remoteScreenRenderer!.initialize();
        _remoteScreenRenderer!.srcObject = event.stream;
        if (mounted) setState(() {});
      }
    });

    if (widget.kind == 'direct') {
      unawaited(p2p.connectToPeer(me.uid, widget.conversationId));
    }
  }

  @override
  void dispose() {
    _p2pSub?.cancel();
    _remoteScreenRenderer?.dispose();
    _msgCtrl.dispose();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendText(LocalAccount me) async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();
    final replyId = _replyTo?.id;
    setState(() => _replyTo = null);

    try {
      await ref.read(chatServiceProvider).sendTextMessage(
            myUid: me.uid,
            myName: me.displayName,
            peerUid: widget.conversationId,
            body: text,
            replyToId: replyId,
          );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _pickAndSendMedia(LocalAccount me, {required bool isVideo}) async {
    final picker = ImagePicker();
    final xfile = isVideo
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (xfile == null) return;

    final maxViews = _ephemeralViews;
    setState(() => _ephemeralViews = 0);

    await ref.read(chatServiceProvider).sendMediaOrFile(
          myUid: me.uid,
          myName: me.displayName,
          peerUid: widget.conversationId,
          sourceFile: File(xfile.path),
          mediaType: isVideo ? 'video' : 'image',
          maxViews: maxViews,
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p >= 1.0 ? null : p);
          },
        );
  }

  Future<void> _pickAndSendAnyFile(LocalAccount me) async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: false);
    if (res == null || res.files.single.path == null) return;

    await ref.read(chatServiceProvider).sendMediaOrFile(
          myUid: me.uid,
          myName: me.displayName,
          peerUid: widget.conversationId,
          sourceFile: File(res.files.single.path!),
          mediaType: 'file',
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p >= 1.0 ? null : p);
          },
        );
  }

  Future<void> _openScheduleSheet(LocalAccount me) async {
    final textCtrl = TextEditingController(text: _msgCtrl.text);
    DateTime pickedDate = DateTime.now().add(const Duration(minutes: 10));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Schedule Message', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(
                controller: textCtrl,
                decoration: const InputDecoration(labelText: 'Message text'),
                maxLines: 3,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule_rounded),
                label: Text('Send at: ${DateFormat.yMMMd().add_jm().format(pickedDate)}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                    initialDate: pickedDate,
                  );
                  if (d == null || !ctx.mounted) return;
                  final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(pickedDate));
                  if (t == null) return;
                  setModalState(() {
                    pickedDate = DateTime(d.year, d.month, d.day, t.hour, t.minute);
                  });
                },
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  if (textCtrl.text.trim().isEmpty) return;
                  await ref.read(chatServiceProvider).scheduleMessage(
                        myUid: me.uid,
                        peerUid: widget.conversationId,
                        body: textCtrl.text.trim(),
                        scheduledFor: pickedDate,
                      );
                  _msgCtrl.clear();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Scheduled for ${DateFormat.jm().format(pickedDate)}')),
                    );
                  }
                },
                child: const Text('Confirm Schedule'),
              ),
            ],
          ),
        ),
      ),
    );
    textCtrl.dispose();
  }

  Future<void> _toggleScreenShare(LocalAccount me) async {
    final p2p = ref.read(webRtcP2pServiceProvider);
    if (_isScreenSharing) {
      await p2p.stopScreenShare(me.uid, widget.conversationId);
      setState(() => _isScreenSharing = false);
    } else {
      await p2p.startScreenShare(me.uid, widget.conversationId);
      setState(() => _isScreenSharing = true);
    }
  }

  Future<void> _openEphemeralMedia(LocalAccount me, Message msg) async {
    if (msg.maxViews > 0 && msg.viewCount >= msg.maxViews) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This ephemeral media has expired.')),
      );
      return;
    }

    await ref.read(appDatabaseProvider).messagesDao.incrementEphemeralView(me.uid, msg.id);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.local_fire_department_rounded, color: Colors.red),
                  const SizedBox(width: 6),
                  Text('View ${msg.viewCount + 1} of ${msg.maxViews}'),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.of(ctx).pop()),
                ],
              ),
              const SizedBox(height: 8),
              if (msg.localFilePath != null && File(msg.localFilePath!).existsSync())
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(msg.localFilePath!), height: 320, fit: BoxFit.contain),
                )
              else
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Media file not yet transferred over P2P.'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMessageActions(LocalAccount me, Message msg) {
    final db = ref.read(appDatabaseProvider);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Reply'),
              onTap: () {
                Navigator.of(ctx).pop();
                setState(() => _replyTo = msg);
              },
            ),
            ListTile(
              leading: Icon(msg.isStarred ? Icons.star_rounded : Icons.star_outline_rounded),
              title: Text(msg.isStarred ? 'Unstar Message' : 'Star Message'),
              onTap: () async {
                await db.messagesDao.toggleStar(me.uid, msg.id, !msg.isStarred);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            ListTile(
              leading: Icon(msg.isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded),
              title: Text(msg.isPinned ? 'Unpin Message' : 'Pin in Chat'),
              onTap: () async {
                final nextPin = !msg.isPinned;
                await db.messagesDao.togglePinMessage(me.uid, msg.id, nextPin);
                await db.chatsDao.setPinnedMessage(me.uid, widget.conversationId, nextPin ? msg.id : null);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy Text'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: msg.body));
                Navigator.of(ctx).pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.red),
              title: const Text('Delete Locally', style: TextStyle(color: Colors.red)),
              onTap: () async {
                await db.messagesDao.deleteMessage(me.uid, msg.id);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);
    final bubbleColors = theme.extension<ChatBubbleColors>()!;

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: _searchMode
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search in conversation...',
                      border: InputBorder.none,
                      filled: false,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                  )
                : Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Text(widget.avatar, style: const TextStyle(fontSize: 18)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              _peerTyping
                                  ? 'typing...'
                                  : (_peerConnected ? 'P2P Direct Connected · E2EE' : 'E2EE Relay Ready'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: _peerConnected
                                    ? AppTheme.secondaryAccent
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
            actions: [
              IconButton(
                tooltip: _searchMode ? 'Close Search' : 'Search Messages',
                icon: Icon(_searchMode ? Icons.close_rounded : Icons.search_rounded),
                onPressed: () => setState(() {
                  _searchMode = !_searchMode;
                  _searchQuery = '';
                  _searchCtrl.clear();
                }),
              ),
              if (widget.kind == 'direct')
                IconButton(
                  tooltip: _isScreenSharing ? 'Stop Screen Share' : 'Share Screen P2P',
                  icon: Icon(
                    _isScreenSharing ? Icons.stop_screen_share_rounded : Icons.screen_share_outlined,
                    color: _isScreenSharing ? Colors.red : null,
                  ),
                  onPressed: () => _toggleScreenShare(me),
                ),
              PopupMenuButton<String>(
                onSelected: (val) async {
                  if (val == 'pin_chat') {
                    final c = await db.chatsDao.getConversation(me.uid, widget.conversationId);
                    await db.chatsDao.togglePinChat(me.uid, widget.conversationId, !(c?.isPinned ?? false));
                  } else if (val == 'lock_chat') {
                    final c = await db.chatsDao.getConversation(me.uid, widget.conversationId);
                    await db.chatsDao.toggleLockChat(me.uid, widget.conversationId, !(c?.isLocked ?? false));
                    if (mounted) Navigator.of(context).pop();
                  } else if (val == 'nickname') {
                    final ctrl = TextEditingController();
                    if (!mounted) return;
                    await showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Private Custom Nickname'),
                        content: TextField(
                          controller: ctrl,
                          decoration: const InputDecoration(hintText: 'Only visible to you'),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                          FilledButton(
                            onPressed: () async {
                              await db.contactsDao.setNickname(me.uid, widget.conversationId, ctrl.text);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    ctrl.dispose();
                  } else if (val == 'block') {
                    await ref.read(relayRepositoryProvider).setBlockUser(me.uid, widget.conversationId, true);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User blocked.')));
                    }
                  } else if (val == 'report') {
                    await ref.read(relayRepositoryProvider).submitReport(
                          reporterUid: me.uid,
                          targetType: 'user',
                          targetId: widget.conversationId,
                          reason: 'User reported from chat menu',
                        );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report submitted.')));
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pin_chat', child: Text('Pin / Unpin Chat')),
                  PopupMenuItem(value: 'lock_chat', child: Text('Lock / Unlock Chat')),
                  PopupMenuItem(value: 'nickname', child: Text('Set Private Nickname')),
                  PopupMenuItem(value: 'block', child: Text('Block User')),
                  PopupMenuItem(value: 'report', child: Text('Report User')),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              // Remote live screen share viewport if active
              if (_remoteScreenRenderer != null && _remoteScreenRenderer!.srcObject != null)
                Container(
                  height: 200,
                  color: Colors.black,
                  child: Stack(
                    children: [
                      RTCVideoView(_remoteScreenRenderer!, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: IconButton.filled(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _remoteScreenRenderer?.dispose();
                            setState(() => _remoteScreenRenderer = null);
                          },
                        ),
                      ),
                    ],
                  ),
                ),

              if (_uploadProgress != null)
                LinearProgressIndicator(value: _uploadProgress),

              // Message list
              Expanded(
                child: StreamBuilder<List<Message>>(
                  stream: db.messagesDao.watchMessages(me.uid, widget.conversationId),
                  builder: (context, snap) {
                    var msgs = snap.data ?? [];
                    final pinnedMsg = msgs.where((m) => m.isPinned).lastOrNull;

                    if (_searchQuery.isNotEmpty) {
                      msgs = msgs.where((m) => m.body.toLowerCase().contains(_searchQuery)).toList();
                    }

                    return Column(
                      children: [
                        if (pinnedMsg != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            color: theme.colorScheme.surfaceContainerLow,
                            child: Row(
                              children: [
                                Icon(Icons.push_pin_rounded, size: 16, color: theme.colorScheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    pinnedMsg.body,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            itemCount: msgs.length,
                            itemBuilder: (context, index) {
                              final m = msgs[index];
                              final isMe = m.senderUid == me.uid;
                              return _buildMessageBubble(context, me, m, isMe, bubbleColors);
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // Reply preview bar
              if (_replyTo != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  color: theme.colorScheme.surfaceContainerLow,
                  child: Row(
                    children: [
                      Container(width: 3, height: 28, color: bubbleColors.replyBarColor),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _replyTo!.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setState(() => _replyTo = null),
                      ),
                    ],
                  ),
                ),

              // Bottom Composer Bar
              _buildComposer(context, me),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessageBubble(
    BuildContext context,
    LocalAccount me,
    Message m,
    bool isMe,
    ChatBubbleColors bubbleColors,
  ) {
    final theme = Theme.of(context);
    final bg = isMe ? bubbleColors.outgoingBg : bubbleColors.incomingBg;
    final fg = isMe ? bubbleColors.outgoingFg : bubbleColors.incomingFg;

    Widget content;
    if (m.maxViews > 0) {
      final expired = m.viewCount >= m.maxViews;
      content = InkWell(
        onTap: expired ? null : () => _openEphemeralMedia(me, m),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              expired ? Icons.visibility_off_rounded : Icons.local_fire_department_rounded,
              color: expired ? fg.withValues(alpha: 0.6) : Colors.amberAccent,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              expired
                  ? 'Media expired'
                  : 'View ${m.maxViews == 1 ? 'Once' : 'Twice'} (${m.viewCount}/${m.maxViews})',
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    } else if (m.type == 'voice' && m.localFilePath != null) {
      content = VoiceNotePlayerBubble(filePath: m.localFilePath!, foregroundColor: fg);
    } else if (m.type == 'video_note' && m.localFilePath != null) {
      content = CircularVideoNotePlayer(filePath: m.localFilePath!);
    } else if (m.type == 'location') {
      final meta = jsonDecode(m.metadataJson) as Map<String, dynamic>;
      content = LiveLocationBubble(
        lat: (meta['lat'] as num?)?.toDouble() ?? 0.0,
        lng: (meta['lng'] as num?)?.toDouble() ?? 0.0,
        label: m.body,
        foregroundColor: fg,
      );
    } else if (m.type == 'sticker' && m.localFilePath != null && File(m.localFilePath!).existsSync()) {
      content = Image.file(File(m.localFilePath!), width: 130, height: 130);
    } else if (m.type == 'image' && m.localFilePath != null && File(m.localFilePath!).existsSync()) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(File(m.localFilePath!), width: 220, fit: BoxFit.cover),
      );
    } else {
      content = Text(m.body, style: TextStyle(color: fg, fontSize: 15));
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showMessageActions(me, m),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: m.type == 'sticker' || m.type == 'video_note'
              ? const EdgeInsets.all(6)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
          decoration: BoxDecoration(
            color: m.type == 'sticker' || m.type == 'video_note' ? Colors.transparent : bg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMe ? 16 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 16),
            ),
            border: isMe || m.type == 'sticker'
                ? null
                : Border.all(color: theme.dividerColor, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              content,
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.isStarred)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(Icons.star_rounded, size: 12, color: fg.withValues(alpha: 0.85)),
                    ),
                  Text(
                    DateFormat.Hm().format(m.createdAt),
                    style: TextStyle(
                      fontSize: 10,
                      color: (m.type == 'sticker' || m.type == 'video_note')
                          ? theme.colorScheme.onSurfaceVariant
                          : fg.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(BuildContext context, LocalAccount me) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLowest,
          border: Border(top: BorderSide(color: theme.dividerColor)),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Attachments, Location & Ephemeral',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: () => _showAttachmentSheet(me),
            ),
            IconButton(
              tooltip: 'Stickers & GIFs',
              icon: const Icon(Icons.emoji_emotions_outlined),
              onPressed: () async {
                final pickedStickerPath = await Navigator.of(context).push<String>(
                  MaterialPageRoute<String>(builder: (_) => const StickerStudioScreen(pickerMode: true)),
                );
                if (pickedStickerPath != null) {
                  await ref.read(chatServiceProvider).sendMediaOrFile(
                        myUid: me.uid,
                        myName: me.displayName,
                        peerUid: widget.conversationId,
                        sourceFile: File(pickedStickerPath),
                        mediaType: 'sticker',
                      );
                }
              },
            ),
            Expanded(
              child: TextField(
                controller: _msgCtrl,
                minLines: 1,
                maxLines: 4,
                onChanged: (val) {
                  setState(() {});
                  if (_peerConnected) {
                    ref.read(webRtcP2pServiceProvider).sendControlPacket(
                      widget.conversationId,
                      {'kind': 'typing', 'isTyping': val.isNotEmpty},
                    );
                  }
                },
                decoration: InputDecoration(
                  hintText: _ephemeralViews > 0
                      ? 'View ${_ephemeralViews == 1 ? 'Once' : 'Twice'} active...'
                      : 'Encrypted message...',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (_msgCtrl.text.trim().isNotEmpty)
              GestureDetector(
                onLongPress: () => _openScheduleSheet(me),
                child: IconButton.filled(
                  tooltip: 'Send (Long-press to Schedule)',
                  icon: const Icon(Icons.send_rounded),
                  onPressed: () => _sendText(me),
                ),
              )
            else ...[
              VoiceRecordButton(
                onRecorded: (file, durationMs) => ref.read(chatServiceProvider).sendMediaOrFile(
                      myUid: me.uid,
                      myName: me.displayName,
                      peerUid: widget.conversationId,
                      sourceFile: file,
                      mediaType: 'voice',
                      durationMs: durationMs,
                    ),
              ),
              IconButton(
                tooltip: 'Circular Video Note',
                icon: const Icon(Icons.videocam_outlined),
                onPressed: () async {
                  final videoFile = await CircularVideoNoteRecorderDialog.show(context);
                  if (videoFile != null) {
                    await ref.read(chatServiceProvider).sendMediaOrFile(
                          myUid: me.uid,
                          myName: me.displayName,
                          peerUid: widget.conversationId,
                          sourceFile: videoFile,
                          mediaType: 'video_note',
                        );
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showAttachmentSheet(LocalAccount me) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _AttachmentTile(
                icon: Icons.photo_library_rounded,
                label: 'Photo',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndSendMedia(me, isVideo: false);
                },
              ),
              _AttachmentTile(
                icon: Icons.video_library_rounded,
                label: 'Long Video (P2P)',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndSendMedia(me, isVideo: true);
                },
              ),
              _AttachmentTile(
                icon: Icons.folder_zip_rounded,
                label: 'APK / ZIP / PDF',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndSendAnyFile(me);
                },
              ),
              _AttachmentTile(
                icon: Icons.location_on_rounded,
                label: 'Live Location',
                onTap: () async {
                  Navigator.of(ctx).pop();
                  try {
                    await ref.read(chatServiceProvider).sendCurrentLocation(
                          myUid: me.uid,
                          myName: me.displayName,
                          peerUid: widget.conversationId,
                        );
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
              ),
              _AttachmentTile(
                icon: Icons.looks_one_rounded,
                label: 'View Once',
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _ephemeralViews = 1);
                  _pickAndSendMedia(me, isVideo: false);
                },
              ),
              _AttachmentTile(
                icon: Icons.looks_two_rounded,
                label: 'View Twice',
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _ephemeralViews = 2);
                  _pickAndSendMedia(me, isVideo: false);
                },
              ),
              _AttachmentTile(
                icon: Icons.schedule_send_rounded,
                label: 'Schedule Msg',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openScheduleSheet(me);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: SizedBox(
        width: 92,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(icon, color: theme.colorScheme.primary),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
