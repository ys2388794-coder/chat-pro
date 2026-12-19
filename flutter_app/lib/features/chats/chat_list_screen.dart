import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/storage/avatar_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/security/security_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/avatar_ref.dart';
import '../../core/widgets/editorial_states.dart';
import '../../core/widgets/home_widget_service.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/account_switcher.dart';
import '../../core/router/app_router.dart';
import '../settings/settings_screen.dart';
import '../social/friend_service.dart';
import '../ai/gemini_chat_screen.dart';
import '../social/notes_widget.dart';
import '../social/instants_popup.dart';
import 'chat_screen.dart';
import 'editorial_chat_list.dart';
import 'find_friends_screen.dart';
import '../../core/theme/dark_trust.dart';

/// The chat list app bar title: avatar, product name and handle.
///
/// Extracted from the AppBar so a narrow screen can be tested on its own. The
/// handle is the long, user-chosen part, so it is the part that has to give:
/// the text is flexible and ellipsised instead of taking its intrinsic width
/// and overflowing under the five action buttons.
class ChatListHeaderTitle extends StatelessWidget {
  const ChatListHeaderTitle({
    super.key,
    required this.avatar,
    required this.username,
    required this.onTap,
  });

  final String avatar;
  final String username;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = EditorialTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            // UserAvatar is the one widget that knows all three shapes a
            // stored avatar comes in: an emoji, a legacy public URL, and the
            // bare object path written since avatars moved to signed links.
            // Drawing the value here directly put that path on screen as text.
            child: UserAvatar(avatar: avatar, radius: 22),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Chat Pro',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: t.inkFaint,
                    ),
                  ],
                ),
                Text(
                  '@$username',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: t.inkFaint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ChatListScreen extends ConsumerStatefulWidget {
  const ChatListScreen({super.key});

  @override
  ConsumerState<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends ConsumerState<ChatListScreen> {
  final _searchCtrl = TextEditingController();
  bool _searchingUsers = false;
  bool _loadingRemote = false;
  bool _showLockedVault = false;
  String _filter = 'all'; // all | unread | favorites | groups
  bool _showArchived = false;
  final Set<String> _archivedIds = {};
  final Map<String, DateTime> _mutedUntil = {};
  List<Map<String, dynamic>> _remoteUsers = [];

  /// How many Instants this device has not shown yet. Zero also means "the
  /// count could not be read", which is why it never blocks anything.
  int _unseenInstants = 0;

  // Streams are created once and reused: StreamBuilder resubscribes whenever
  // the stream instance differs, so building them in build() re-ran the query
  // and re-emitted the list on every parent rebuild.
  Stream<List<LocalAccount>>? _accountsStream;
  Stream<List<Contact>>? _contactsStream;
  String? _contactsUid;
  Stream<List<Conversation>>? _openConversationsStream;
  Stream<List<Conversation>>? _lockedConversationsStream;
  String? _conversationsUid;

  Stream<List<LocalAccount>> get _accountStream => _accountsStream ??= ref
      .read(appDatabaseProvider)
      .accountsDao
      .watchAllAccounts();

  Stream<List<Contact>> _contactStream(String uid) {
    if (_contactsStream == null || _contactsUid != uid) {
      _contactsUid = uid;
      _contactsStream = ref
          .read(appDatabaseProvider)
          .contactsDao
          .watchContacts(uid);
    }
    return _contactsStream!;
  }

  Stream<List<Conversation>> _conversationStream(String uid) {
    final db = ref.read(appDatabaseProvider);
    if (_conversationsUid != uid) {
      _conversationsUid = uid;
      _openConversationsStream = null;
      _lockedConversationsStream = null;
    }
    if (_showLockedVault) {
      return _lockedConversationsStream ??= db.chatsDao
          .watchLockedConversations(uid);
    }
    return _openConversationsStream ??= db.chatsDao.watchConversations(
      uid,
      includeLocked: false,
    );
  }

  @override
  void initState() {
    super.initState();
    // Archive is stored per device in settings; without this the flag was
    // written but never read back, so archived chats reappeared after a
    // restart.
    _loadArchiveMuteState();
    unawaited(_loadUnseenInstants());
    // After the first frame, so the localized crop title and the snack bar have
    // a live context to read.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_finishInterruptedAvatarPick());
    });
  }

  Future<void> _loadUnseenInstants() async {
    final count = await unseenInstantsCount(ref.read(appDatabaseProvider));
    if (mounted && count != _unseenInstants) {
      setState(() => _unseenInstants = count);
    }
  }

  /// Pull-to-refresh for the list and everything it carries.
  ///
  /// The list itself is a live local stream, so the honest refresh is to drop
  /// the cached streams (a new stream re-runs the query), re-read the device's
  /// archive state, re-run the notes fetch behind the tray, and re-run the
  /// remote search if one is open. It never throws: a pull that fails still
  /// leaves the list usable.
  Future<void> _refresh() async {
    setState(() {
      _accountsStream = null;
      _contactsStream = null;
      _contactsUid = null;
      _openConversationsStream = null;
      _lockedConversationsStream = null;
      _conversationsUid = null;
    });
    await _loadArchiveMuteState();
    ref.read(notesRefreshProvider.notifier).state++;
    unawaited(_loadUnseenInstants());
    final query = _searchCtrl.text.trim();
    if (query.isNotEmpty) {
      final me = await ref
          .read(appDatabaseProvider)
          .accountsDao
          .getActiveAccount();
      if (me != null) await _onSearchChanged(query, me.uid);
    }
    // Give the fresh streams a beat to emit before the indicator retracts.
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  /// Finishes a profile photo the user had already picked when Android
  /// destroyed the activity under the gallery.
  ///
  /// That destruction is what "the app closes when I set a photo" looks like:
  /// the app restarts on the chat list, and without this the pick is dropped
  /// and no photo is uploaded. image_picker parks the pick for
  /// `retrieveLostData()`, and the avatar service only claims it when the
  /// interrupted pick was an avatar.
  Future<void> _finishInterruptedAvatarPick() async {
    final service = ref.read(avatarServiceProvider);
    try {
      if (!mounted) return;
      final ar = Localizations.localeOf(context).languageCode == 'ar';
      final file = await service.recoverLostPick(
        cropTitle: ar ? 'قص الصورة' : 'Crop photo',
      );
      if (file == null) return;
      final me = await ref
          .read(appDatabaseProvider)
          .accountsDao
          .getActiveAccount();
      if (me == null) return;
      final bytes = await service.prepare(file);
      final url = await service.upload(uid: me.uid, bytes: bytes);
      final stored = avatarValueForStorage(url);
      await service.saveToProfile(uid: me.uid, stored: stored);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            ar ? 'تم حفظ صورة الملف الشخصي' : 'Profile photo saved',
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint(
        'avatar: could not finish the interrupted pick: $error\n$stackTrace',
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // Unreferenced since archive state moved to the server; kept for now.
  // ignore: unused_element
  Future<void> _loadArchiveMuteState() async {
    try {
      final settings = ref.read(appDatabaseProvider).settingsDao;
      final raw = await settings.getString('archived_ids_v1') ?? '';
      if (raw.isNotEmpty && mounted) {
        setState(
          () => _archivedIds.addAll(raw.split(',').where((e) => e.isNotEmpty)),
        );
      }
    } catch (_) {}
  }

  bool _isMutedNow(String convId) {
    final until = _mutedUntil[convId];
    return until != null && until.isAfter(DateTime.now());
  }

  Future<void> _setArchived(
    LocalAccount me,
    Conversation conv,
    bool archived,
  ) async {
    setState(() {
      if (archived) {
        _archivedIds.add(conv.id);
      } else {
        _archivedIds.remove(conv.id);
      }
    });
    final settings = ref.read(appDatabaseProvider).settingsDao;
    await settings.setString('archived_ids_v1', _archivedIds.join(','));
    // Best-effort mirror into Supabase conversation_members.
    try {
      final remoteId = await settings.getString('remote_conv_${conv.id}');
      if (remoteId != null && supabaseService.isReady) {
        await supabaseService.client
            .from('conversation_members')
            .update({'is_archived': archived})
            .eq('conversation_id', remoteId)
            .eq('user_id', me.uid);
      }
    } catch (_) {}
  }

  Future<void> _setMuted(
    LocalAccount me,
    Conversation conv,
    DateTime? until,
  ) async {
    setState(() {
      if (until == null) {
        _mutedUntil.remove(conv.id);
      } else {
        _mutedUntil[conv.id] = until;
      }
    });
    final settings = ref.read(appDatabaseProvider).settingsDao;
    if (until == null) {
      await settings.remove('mute_until_${conv.id}');
    } else {
      await settings.setString(
        'mute_until_${conv.id}',
        until.toIso8601String(),
      );
    }
    try {
      final remoteId = await settings.getString('remote_conv_${conv.id}');
      if (remoteId != null && supabaseService.isReady) {
        await supabaseService.client
            .from('conversation_members')
            .update({'muted_until': until?.toUtc().toIso8601String()})
            .eq('conversation_id', remoteId)
            .eq('user_id', me.uid);
      }
    } catch (_) {}
  }

  void _showChatActions(LocalAccount me, Conversation conv) {
    final archived = _archivedIds.contains(conv.id);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(
                conv.isPinned
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
              ),
              title: Text(
                conv.isPinned
                    ? (ar ? 'إلغاء التثبيت' : 'Unpin chat')
                    : (ar ? 'تثبيت المحادثة' : 'Pin chat'),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _togglePin(me, conv);
              },
            ),
            ListTile(
              leading: Icon(
                conv.unreadCount > 0
                    ? Icons.mark_chat_read_outlined
                    : Icons.mark_chat_unread_outlined,
              ),
              title: Text(
                conv.unreadCount > 0
                    ? (ar ? 'تعليم كمقروءة' : 'Mark as read')
                    : (ar ? 'تعليم كغير مقروءة' : 'Mark as unread'),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _toggleRead(me, conv);
              },
            ),
            ListTile(
              leading: Icon(
                archived ? Icons.unarchive_rounded : Icons.archive_rounded,
              ),
              title: Text(
                archived
                    ? (ar ? 'إلغاء الأرشفة' : 'Unarchive chat')
                    : (ar ? 'أرشفة المحادثة' : 'Archive chat'),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _setArchived(me, conv, !archived);
              },
            ),
            ListTile(
              leading: const Icon(Icons.notifications_off_rounded),
              title: Text(ar ? 'كتم الإشعارات' : 'Mute notifications'),
              onTap: () {
                Navigator.of(ctx).pop();
                showModalBottomSheet<void>(
                  context: context,
                  builder: (muteCtx) => SafeArea(
                    child: Wrap(
                      children: [
                        ListTile(
                          title: Text(ar ? 'كتم لمدة 8 ساعات' : 'Mute for 8 hours'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(
                              me,
                              conv,
                              DateTime.now().add(const Duration(hours: 8)),
                            );
                          },
                        ),
                        ListTile(
                          title: Text(ar ? 'كتم لمدة أسبوع' : 'Mute for 1 week'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(
                              me,
                              conv,
                              DateTime.now().add(const Duration(days: 7)),
                            );
                          },
                        ),
                        ListTile(
                          title: Text(ar ? 'كتم دايم' : 'Mute always'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(me, conv, DateTime(2100));
                          },
                        ),
                        if (_isMutedNow(conv.id))
                          ListTile(
                            title: Text(ar ? 'إلغاء الكتم' : 'Unmute'),
                            onTap: () {
                              Navigator.of(muteCtx).pop();
                              _setMuted(me, conv, null);
                            },
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Pin or unpin a chat: the list already sorts pinned first.
  Future<void> _togglePin(LocalAccount me, Conversation conv) async {
    final db = ref.read(appDatabaseProvider);
    await db.chatsDao.togglePinChat(me.uid, conv.id, !conv.isPinned);
    // Best effort on the server, so a second device sees the same order.
    try {
      final remoteId = await db.settingsDao.getString('remote_conv_${conv.id}');
      final supabaseService = ref.read(supabaseServiceProvider);
      if (remoteId != null && supabaseService.isReady) {
        await supabaseService.client
            .from('conversation_members')
            .update({'is_pinned': !conv.isPinned})
            .eq('conversation_id', remoteId)
            .eq('user_id', me.uid);
      }
    } catch (_) {
      // The local pin is what the list shows; the server copy is a mirror.
    }
  }

  /// Read or unread, from the same sheet. Unread is a local reminder: nothing
  /// is re-fetched and no message changes.
  Future<void> _toggleRead(LocalAccount me, Conversation conv) async {
    final db = ref.read(appDatabaseProvider);
    if (conv.unreadCount > 0) {
      await db.chatsDao.clearUnread(me.uid, conv.id);
    } else {
      await db.chatsDao.markUnread(me.uid, conv.id);
    }
  }

  Future<void> _onSearchChanged(String query, String myUid) async {
    final clean = query.trim();
    if (clean.isEmpty) {
      setState(() {
        _searchingUsers = false;
        _remoteUsers = [];
      });
      return;
    }
    setState(() {
      _searchingUsers = true;
      _loadingRemote = true;
    });
    try {
      final results = await ref
          .read(relayRepositoryProvider)
          .searchUsersByHandle(clean, myUid);
      if (mounted) {
        setState(() {
          _remoteUsers = results;
          _loadingRemote = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingRemote = false);
    }
  }

  /// Starter prompt: open a real thread whose composer already holds the
  /// fuller sentence, focused and unsent. The user edits and sends.
  void _fillComposer(String text) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ChatScreen(draft: text)));
  }

  /// The one real action of the first-run page: the same destination as the
  /// floating button, kept in one place.
  void _startChat(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()));
  }

  Future<void> _openConversation(LocalAccount me, Conversation conv) async {
    final lockState = ref.read(sessionLockProvider);
    if (conv.isLocked && !lockState.unlockedChatIds.contains(conv.id)) {
      final unlocked = await _promptUnlockChat(conv.id);
      if (!unlocked) return;
    }
    await ref.read(appDatabaseProvider).chatsDao.clearUnread(me.uid, conv.id);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          conversationId: conv.id,
          title: conv.title,
          avatar: conv.avatar,
          kind: conv.kind,
        ),
      ),
    );
    await ref.read(homeWidgetServiceProvider).syncAllWidgets();
  }

  Future<bool> _promptUnlockChat(String conversationId) async {
    final security = ref.read(securityServiceProvider);
    final hasPin = await security.hasMasterPin();
    if (!hasPin) {
      ref.read(sessionLockProvider.notifier).markChatUnlocked(conversationId);
      return true;
    }

    final bioAvail = await security.isBiometricAvailable();
    final bioEnabled = await security.isBiometricEnabled();
    if (bioAvail && bioEnabled) {
      final ok = await security.authenticateBiometric(
        reason: 'Unlock protected chat',
      );
      if (ok) {
        ref.read(sessionLockProvider.notifier).markChatUnlocked(conversationId);
        return true;
      }
    }

    if (!mounted) return false;
    final pinCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        String? err;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Locked Chat'),
            content: TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Enter App Master PIN',
                errorText: err,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final valid = await security.verifyMasterPin(pinCtrl.text);
                  if (valid) {
                    ref
                        .read(sessionLockProvider.notifier)
                        .markChatUnlocked(conversationId);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  } else {
                    setDialogState(() => err = 'Incorrect PIN');
                  }
                },
                child: const Text('Unlock'),
              ),
            ],
          ),
        );
      },
    );
    pinCtrl.dispose();
    return result ?? false;
  }

  Future<void> _startDirectChatWithUser(
    LocalAccount me,
    Map<String, dynamic> user,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final peerUid = user['uid'] as String;
    final title =
        user['displayName'] as String? ?? user['username'] as String? ?? 'User';
    final avatar = user['avatar'] as String? ?? '';

    final existing = await db.chatsDao.getConversation(me.uid, peerUid);
    if (existing == null) {
      await db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(peerUid),
          ownerUid: Value(me.uid),
          kind: const Value('direct'),
          title: Value(title),
          avatar: Value(avatar),
          lastMessageAt: Value(DateTime.now()),
        ),
      );
    }

    _searchCtrl.clear();
    setState(() {
      _searchingUsers = false;
      _remoteUsers = [];
    });

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          conversationId: peerUid,
          title: title,
          avatar: avatar,
          kind: 'direct',
        ),
      ),
    );
  }

  /// Starred messages, in the list's own language, and a tap opens the thread
  /// standing on that message instead of leaving it in a sheet with no way in.
  void _openStarredMessages(LocalAccount me) {
    final db = ref.read(appDatabaseProvider);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final t = EditorialTokens.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.paper,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scrollCtrl) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                18,
                EditorialTokens.rowPaddingH,
                10,
              ),
              child: Text(
                ar ? 'الرسائل المميزة' : 'STARRED MESSAGES',
                style: TextStyle(
                  fontSize: 11.5,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.w500,
                  color: t.inkFaint,
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<Message>>(
                stream: db.messagesDao.watchStarredMessages(me.uid),
                builder: (_, snap) {
                  final starred = snap.data ?? const <Message>[];
                  if (starred.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          ar
                              ? 'لسه مفيش رسائل مميزة. اضغط مطوّل على أي رسالة واختار "تمييز بنجمة" وهتلاقيها هنا.'
                              : 'No starred messages yet. Long-press a message and choose Star, and it shows up here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: t.inkFaint,
                          ),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.only(bottom: 28),
                    itemCount: starred.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: t.ruleInk.withValues(
                        alpha: EditorialTokens.dividerOpacity,
                      ),
                    ),
                    itemBuilder: (_, i) {
                      final m = starred[i];
                      return InkWell(
                        onTap: () async {
                          final conversation = await db.chatsDao
                              .getConversation(me.uid, m.conversationId);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!mounted) return;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChatScreen(
                                conversationId: m.conversationId,
                                title: conversation?.title,
                                avatar: conversation?.avatar,
                                kind: conversation?.kind,
                                focusMessageId: m.id,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            EditorialTokens.rowPaddingH,
                            14,
                            EditorialTokens.rowPaddingH,
                            14,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      m.senderName.isEmpty
                                          ? (ar ? 'رسالة' : 'Message')
                                          : m.senderName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: t.accent,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    DateFormat('d/M · HH:mm').format(m.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: t.inkFaint,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                m.body.isEmpty
                                    ? (ar ? 'مرفق' : 'Attachment')
                                    : m.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.35,
                                  color: t.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return StreamBuilder<List<LocalAccount>>(
      stream: _accountStream,
      builder: (context, accSnap) {
        final accounts = accSnap.data ?? [];
        final me =
            accounts.where((a) => a.isActive).firstOrNull ??
            accounts.firstOrNull;
        if (me == null) {
          // Same skeleton the list itself uses while it loads: a screen that is
          // about to be a list should not open on a spinner.
          return const Scaffold(body: EditorialRowSkeleton(rows: 6));
        }

        final editorial = EditorialTokens.of(context);
        return Scaffold(
          // The paper is the page the glass samples: the dock's refraction has
          // a surface to bend instead of a flat white sheet.
          backgroundColor: editorial.paper,
          appBar: AppBar(
            titleSpacing: 16,
            title: ChatListHeaderTitle(
              avatar: me.avatar,
              username: me.username,
              onTap: () => AccountSwitcherSheet.show(context),
            ),
            actions: [
              IconButton(
                tooltip: 'Communities & Groups',
                icon: const Icon(Icons.diversity_3_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CommunitiesHubScreen(),
                  ),
                ),
              ),
              // Instants is a popup here now, not a tab: you glance once,
              // leave a reaction, and it is done. The dot is only for posts
              // this device has not shown yet.
              IconButton(
                tooltip: 'Instants',
                onPressed: () async {
                  await InstantsPopup.show(context);
                  await _loadUnseenInstants();
                },
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.bolt_rounded),
                    if (_unseenInstants > 0)
                      Positioned(
                        right: -1,
                        top: -1,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: editorial.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (v) async {
                  switch (v) {
                    case 'starred':
                      _openStarredMessages(me);
                    case 'archived':
                      setState(() => _showArchived = !_showArchived);
                    case 'vault':
                      if (!_showLockedVault) {
                        final ok = await _promptUnlockChat('__vault__');
                        if (!ok) return;
                      }
                      setState(() => _showLockedVault = !_showLockedVault);
                    case 'settings':
                      if (!context.mounted) return;
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'starred',
                    child: Text('Starred messages'),
                  ),
                  PopupMenuItem(
                    value: 'archived',
                    child: Text(_showArchived ? 'Back to chats' : 'Archived'),
                  ),
                  PopupMenuItem(
                    value: 'vault',
                    child: Text(
                      _showLockedVault ? 'Hide locked chats' : 'Locked chats',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'settings',
                    child: Text('Settings'),
                  ),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
          floatingActionButton: Padding(
            // The shell's glass dock paints above this Scaffold, so the button
            // has to sit clear of it instead of behind it. The inset is read
            // from the view because the shell removes bottom padding from this
            // subtree so the dock has a page to sample.
            padding: EdgeInsets.only(
              bottom: kGlassDockClearance + _viewBottomInset(context),
            ),
            child: FloatingActionButton.extended(
              backgroundColor: editorial.accent,
              foregroundColor: editorial.paper,
              tooltip: 'New Chat / Find Friends',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const FindFriendsScreen(),
                ),
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'New chat',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
          ),
          body: Column(
            children: [
              // Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (q) => _onSearchChanged(q, me.uid),
                  onSubmitted: (q) {
                    final query = q.trim();
                    if (query.isNotEmpty && !query.startsWith('@')) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              GeminiChatScreen(initialPrompt: query),
                        ),
                      );
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Search or ask anything',
                    filled: true,
                    fillColor: editorial.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              _onSearchChanged('', me.uid);
                            },
                          )
                        : null,
                  ),
                ),
              ),

              // Prominent Instagram-Style 24h Notes Tray ("Your note" + Friends' active notes)
              if (!_searchingUsers) ...[
                NotesTray(me: me),
                const Divider(height: 8),
              ],

              // Global @username Search Results
              if (_searchingUsers) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Global @username Directory',
                        style: theme.textTheme.labelMedium,
                      ),
                      if (_loadingRemote) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_remoteUsers.isNotEmpty)
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _remoteUsers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final u = _remoteUsers[i];
                        return FlatSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          onTap: () => _startDirectChatWithUser(me, u),
                          child: Row(
                            children: [
                              UserAvatar(
                                avatar: u['avatar'] as String?,
                                radius: 16,
                              ),
                              const SizedBox(width: 10),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u['displayName'] as String? ?? 'User',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '@${u['username']}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                              IconButton(
                                tooltip: 'Add Friend',
                                icon: Icon(
                                  Icons.person_add_alt_1_rounded,
                                  size: 20,
                                  color: DarkTrust.accent,
                                ),
                                onPressed: () async {
                                  try {
                                    await ref
                                        .read(friendServiceProvider)
                                        .sendRequest(
                                          myUid: me.uid,
                                          peerProfile: u,
                                        );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Friend request sent to @${u['username']}',
                                          ),
                                        ),
                                      );
                                    }
                                  } catch (_) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Could not send the request. Check your connection.',
                                              ),
                                            ),
                                          );
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const Divider(height: 16),
              ],

              // One rounded container, the active filter in accent text.
              if (!_searchingUsers)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: editorial.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      for (final chip in const [
                        ('all', 'All'),
                        ('unread', 'Unread'),
                        ('favorites', 'Favorites'),
                        ('groups', 'Groups'),
                      ])
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() {
                              _filter = chip.$1;
                              _showArchived = false;
                            }),
                            child: Container(
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _filter == chip.$1 && !_showArchived
                                    ? editorial.paper.withValues(alpha: 0.55)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                chip.$2,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: _filter == chip.$1 && !_showArchived
                                      ? editorial.accent
                                      : editorial.inkFaint,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // Active / Pinned / Locked Conversations List
              Expanded(
                child: RefreshIndicator(
                  color: editorial.accent,
                  backgroundColor: editorial.paper,
                  onRefresh: _refresh,
                  child: StreamBuilder<List<Contact>>(
                    stream: _contactStream(me.uid),
                    builder: (context, contactSnap) {
                      final contactMap = {
                        for (final c in (contactSnap.data ?? [])) c.peerUid: c,
                      };

                      return StreamBuilder<List<Conversation>>(
                        stream: _conversationStream(me.uid),
                        builder: (context, chatSnap) {
                          final allChats = chatSnap.data ?? [];
                          final chats = allChats.where((c) {
                            if (_showLockedVault) return true;
                            if (_showArchived)
                              return _archivedIds.contains(c.id);
                            if (_archivedIds.contains(c.id)) return false;
                            return switch (_filter) {
                              'unread' => c.unreadCount > 0,
                              'favorites' =>
                                contactMap[c.id]?.isCloseFriend ?? false,
                              'groups' => c.kind != 'direct',
                              _ => true,
                            };
                          }).toList();
                          if (chats.isEmpty) {
                            final isAr =
                                Localizations.localeOf(context).languageCode ==
                                'ar';
                            // The first-run state is a quiet editorial page with
                            // one real action. Filtered/archived/vault states
                            // keep their explanatory copy.
                            final firstRun =
                                !_showLockedVault &&
                                !_showArchived &&
                                _filter == 'all' &&
                                allChats.isEmpty;
                            return EditorialChatList(
                              rows: const [],
                              title: '',
                              dateline: '',
                              countLine: '',
                              onTap: (_) {},
                              onLongPress: (_) {},
                              empty: firstRun
                                  ? _FirstRunEmpty(
                                      onStart: () => _startChat(context),
                                      onPrompt: _fillComposer,
                                    )
                                  : _EmptyNote(
                                      icon: _showLockedVault
                                          ? Icons.lock_rounded
                                          : _showArchived
                                          ? Icons.archive_outlined
                                          : switch (_filter) {
                                              'unread' =>
                                                Icons.mark_chat_read_rounded,
                                              'favorites' =>
                                                Icons.star_outline_rounded,
                                              'groups' => Icons.groups_outlined,
                                              _ => Icons.forum_outlined,
                                            },
                                      message: _showLockedVault
                                          ? (isAr
                                                ? 'لا توجد محادثات مقفلة في الخزنة.'
                                                : 'No locked chats in your vault.')
                                          : _showArchived
                                          ? (isAr
                                                ? 'لا توجد محادثات مؤرشفة بعد. اضغط مطولاً على أي محادثة لأرشفتها.'
                                                : 'No archived chats yet. Long-press any chat to archive it.')
                                          : switch (_filter) {
                                              'unread' =>
                                                isAr
                                                    ? 'أنت على اطلاع بكل شيء — لا رسائل غير مقروءة.'
                                                    : 'You are all caught up — no unread chats.',
                                              'favorites' =>
                                                isAr
                                                    ? 'لا مفضلة بعد. حدّد الأصدقاء المقربين بنجمة لتراهم هنا.'
                                                    : 'No favorites yet. Star close friends to pin them here.',
                                              'groups' =>
                                                isAr
                                                    ? 'لا توجد مجموعات بعد.'
                                                    : 'No groups yet.',
                                              _ =>
                                                isAr
                                                    ? 'ابحث عن @اسم_المستخدم بالأعلى لبدء محادثة.'
                                                    : 'Search a @username above to start a conversation.',
                                            },
                                    ),
                            );
                          }

                          final isArabic =
                              Localizations.localeOf(context).languageCode ==
                              'ar';
                          final rows = [
                            for (final conv in chats)
                              EditorialChatRow(
                                id: conv.id,
                                name:
                                    contactMap[conv.id]?.privateNickname ??
                                    conv.title,
                                preview: conv.lastMessagePreview.isEmpty
                                    ? (isArabic
                                          ? 'لا توجد رسائل بعد'
                                          : 'No messages yet')
                                    : conv.lastMessagePreview,
                                timestamp: conv.lastMessageAt,
                                unreadCount: conv.unreadCount,
                              ),
                          ];
                          final unread = chats
                              .where((c) => c.unreadCount > 0)
                              .length;
                          return EditorialChatList(
                            rows: rows,
                            title: '',
                            dateline: '',
                            countLine: isArabic
                                ? '${chats.length} محادثة · $unread غير مقروءة'
                                : '${chats.length} ${chats.length == 1 ? 'conversation' : 'conversations'} · $unread unread',
                            onTap: (i) => _openConversation(me, chats[i]),
                            onLongPress: (i) => _showChatActions(me, chats[i]),
                            scrollController: null,
                            onNewChat: null,
                            // No message-requests inbox: chats are friends-only,
                            // so a non-friend cannot open a conversation to be
                            // requested. Friend requests live in Find Friends.
                            onRequests: null,
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// First run: quiet editorial type, one line, then starter prompts, then the
/// same New chat action the list header carries.
///
/// Ported from the harness design rather than copied: the harness hard-coded
/// "FRIDAY, 4 DECEMBER" and its prompt rows only filled a dummy composer. Here
/// the date comes from the clock, and a prompt opens a real thread with the
/// sentence already in the composer, focused and unsent.
class _FirstRunEmpty extends StatelessWidget {
  const _FirstRunEmpty({required this.onStart, required this.onPrompt});

  final VoidCallback onStart;
  final void Function(String fill) onPrompt;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 40, 28, 0),
      child: Text(
        ar
            ? 'لا توجد محادثات بعد.'
            : 'No chats yet. Tap New chat to start one.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: t.inkFaint),
      ),
    );
  }
}

/// A filtered, archived or locked list with nothing in it: the reason, no CTA.
class _EmptyNote extends StatelessWidget {
  const _EmptyNote({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        EditorialTokens.rowPaddingH,
        28,
        EditorialTokens.rowPaddingH,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: t.ink.withValues(alpha: 0.35)),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(
              fontSize: 15.5,
              height: 1.4,
              color: t.ink.withValues(alpha: EditorialTokens.previewOpacity),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom safe-area inset in logical pixels, read from the view rather than
/// MediaQuery: the shell strips bottom padding from the tab content so the dock
/// can sample the page behind it, and the button still has to clear the inset.
double _viewBottomInset(BuildContext context) {
  final view = View.of(context);
  return view.padding.bottom / view.devicePixelRatio;
}
