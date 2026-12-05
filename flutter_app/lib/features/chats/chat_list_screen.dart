import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/security/security_service.dart';
import '../../core/design/dark_trust_components.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/glass/starter_prompts.dart';
import '../../core/widgets/home_widget_service.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import '../../core/router/app_router.dart';
import '../settings/settings_screen.dart';
import '../social/friend_service.dart';
import '../ai/gemini_chat_screen.dart';
import '../social/notes_widget.dart';
import '../social/stories_screen.dart';
import 'chat_screen.dart';
import 'widgets/chat_list/chat_list_empty.dart';
import 'widgets/chat_list/chat_list_filters.dart';
import 'widgets/chat_list/chat_list_new_chat_button.dart';
import 'widgets/chat_list/chat_list_row.dart';
import 'widgets/chat_list/chat_list_search_pill.dart';
import 'widgets/chat_list/chat_list_view.dart';
import 'message_requests_screen.dart';
import 'find_friends_screen.dart';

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
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UserAvatar(
            avatar: avatar,
            radius: 17,
            emojiSize: 18,
          ),
          const SizedBox(width: 10),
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
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                  ],
                ),
                Text(
                  '@$username',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
  final Set<String> _selected = {};
  List<Conversation> _visible = const [];
  final Set<String> _archivedIds = {};
  final Map<String, DateTime> _mutedUntil = {};
  List<Map<String, dynamic>> _remoteUsers = [];

  // Streams are created once and reused: StreamBuilder resubscribes whenever
  // the stream instance differs, so building them in build() re-ran the query
  // and re-emitted the list on every parent rebuild.
  Stream<List<LocalAccount>>? _accountsStream;
  Stream<List<Contact>>? _contactsStream;
  String? _contactsUid;
  Stream<List<Conversation>>? _openConversationsStream;
  Stream<List<Conversation>>? _lockedConversationsStream;
  String? _conversationsUid;

  Stream<List<LocalAccount>> get _accountStream => _accountsStream ??=
      ref.read(appDatabaseProvider).accountsDao.watchAllAccounts();

  Stream<List<Contact>> _contactStream(String uid) {
    if (_contactsStream == null || _contactsUid != uid) {
      _contactsUid = uid;
      _contactsStream = ref.read(appDatabaseProvider).contactsDao.watchContacts(uid);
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
      return _lockedConversationsStream ??= db.chatsDao.watchLockedConversations(uid);
    }
    return _openConversationsStream ??=
        db.chatsDao.watchConversations(uid, includeLocked: false);
  }

  @override
  void initState() {
    super.initState();
    // Archive state lives in settings; without this the swipe-archive would
    // look lost after a restart.
    _loadArchiveMuteState();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadArchiveMuteState() async {
    try {
      final settings = ref.read(appDatabaseProvider).settingsDao;
      final raw = await settings.getString('archived_ids_v1') ?? '';
      if (raw.isNotEmpty && mounted) {
        setState(() => _archivedIds.addAll(raw.split(',').where((e) => e.isNotEmpty)));
      }
    } catch (_) {}
  }

  bool _isMutedNow(String convId) {
    final until = _mutedUntil[convId];
    return until != null && until.isAfter(DateTime.now());
  }

  Future<void> _setArchived(LocalAccount me, Conversation conv, bool archived) async {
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

  Future<void> _setMuted(LocalAccount me, Conversation conv, DateTime? until) async {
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
      await settings.setString('mute_until_${conv.id}', until.toIso8601String());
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
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(archived ? Icons.unarchive_rounded : Icons.archive_rounded),
              title: Text(archived ? 'Unarchive chat' : 'Archive chat'),
              onTap: () {
                Navigator.of(ctx).pop();
                _setArchived(me, conv, !archived);
              },
            ),
            ListTile(
              leading: const Icon(Icons.notifications_off_rounded),
              title: const Text('Mute notifications'),
              onTap: () {
                Navigator.of(ctx).pop();
                showModalBottomSheet<void>(
                  context: context,
                  builder: (muteCtx) => SafeArea(
                    child: Wrap(
                      children: [
                        ListTile(
                          title: const Text('Mute for 8 hours'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(me, conv, DateTime.now().add(const Duration(hours: 8)));
                          },
                        ),
                        ListTile(
                          title: const Text('Mute for 1 week'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(me, conv, DateTime.now().add(const Duration(days: 7)));
                          },
                        ),
                        ListTile(
                          title: const Text('Mute always'),
                          onTap: () {
                            Navigator.of(muteCtx).pop();
                            _setMuted(me, conv, DateTime(2100));
                          },
                        ),
                        if (_isMutedNow(conv.id))
                          ListTile(
                            title: const Text('Unmute'),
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
      final results = await ref.read(relayRepositoryProvider).searchUsersByHandle(clean, myUid);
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ChatScreen(draft: text)),
    );
  }

  /// The one real action of the first-run page: the same destination as the
  /// floating button, kept in one place.
  void _startChat(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()),
    );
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
      final ok = await security.authenticateBiometric(reason: 'Unlock protected chat');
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
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final valid = await security.verifyMasterPin(pinCtrl.text);
                  if (valid) {
                    ref.read(sessionLockProvider.notifier).markChatUnlocked(conversationId);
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

  Future<void> _startDirectChatWithUser(LocalAccount me, Map<String, dynamic> user) async {
    final db = ref.read(appDatabaseProvider);
    final peerUid = user['uid'] as String;
    final title = user['displayName'] as String? ?? user['username'] as String? ?? 'User';
    final avatar = user['avatar'] as String? ?? '🦊';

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

  void _openStarredMessages(LocalAccount me) {
    final db = ref.read(appDatabaseProvider);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Starred Messages', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Expanded(
                child: StreamBuilder<List<Message>>(
                  stream: db.messagesDao.watchStarredMessages(me.uid),
                  builder: (_, snap) {
                    final starred = snap.data ?? [];
                    if (starred.isEmpty) {
                      return const Center(child: Text('No starred messages yet.'));
                    }
                    return ListView.separated(
                      controller: scrollCtrl,
                      itemCount: starred.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final m = starred[i];
                        return FlatSurfaceCard(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    m.senderName.isEmpty ? 'Message' : m.senderName,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                  const Spacer(),
                                  Text(
                                    DateFormat.yMMMd().add_jm().format(m.createdAt),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(m.body),
                            ],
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
      ),
    );
  }

  // ---- Selection mode and row actions --------------------------------------

  bool get _selecting => _selected.isNotEmpty;

  void _exitSelection() => setState(_selected.clear);

  void _toggleSelected(String id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  List<Conversation> _selectedConversations() =>
      _visible.where((c) => _selected.contains(c.id)).toList();

  Future<void> _pinConversations(LocalAccount me, List<Conversation> convs) async {
    if (convs.isEmpty) return;
    // One action for the set: unpin only when every chat is already pinned.
    final pin = !convs.every((c) => c.isPinned);
    final dao = ref.read(appDatabaseProvider).chatsDao;
    for (final c in convs) {
      await dao.togglePinChat(me.uid, c.id, pin);
    }
  }

  Future<void> _archiveConversations(LocalAccount me, List<Conversation> convs) async {
    for (final c in convs) {
      await _setArchived(me, c, !_showArchived);
    }
  }

  Future<void> _deleteConversations(LocalAccount me, List<Conversation> convs) async {
    if (convs.isEmpty) return;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final n = convs.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DarkTrust.surface,
        title: Text(
          ar ? 'حذف المحادثة؟' : (n == 1 ? 'Delete this chat?' : 'Delete $n chats?'),
          style: const TextStyle(color: DarkTrust.text),
        ),
        content: Text(
          ar
              ? 'ستُزال من قائمتك على هذا الجهاز.'
              : 'It is removed from your list on this device.',
          style: const TextStyle(color: DarkTrust.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ar ? 'إلغاء' : 'Cancel',
                style: const TextStyle(color: DarkTrust.textSecondary)),
          ),
          TextButton(
            key: const Key('chat-list-confirm-delete'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ar ? 'حذف' : 'Delete',
                style: const TextStyle(color: DarkTrust.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final dao = ref.read(appDatabaseProvider).chatsDao;
    for (final c in convs) {
      await dao.deleteConversation(me.uid, c.id);
    }
    if (mounted) setState(() => _selected.removeAll(convs.map((c) => c.id)));
  }

  PreferredSizeWidget _selectionBar(LocalAccount me) {
    final convs = _selectedConversations();
    final allPinned = convs.isNotEmpty && convs.every((c) => c.isPinned);
    return AppBar(
      backgroundColor: DarkTrust.canvas,
      foregroundColor: DarkTrust.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close_rounded),
        onPressed: _exitSelection,
      ),
      title: Text('${_selected.length} selected',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      actions: [
        IconButton(
          key: const Key('chat-list-select-pin'),
          tooltip: allPinned ? 'Unpin' : 'Pin',
          icon: Icon(allPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined),
          onPressed: () async {
            await _pinConversations(me, convs);
            _exitSelection();
          },
        ),
        IconButton(
          key: const Key('chat-list-select-archive'),
          tooltip: _showArchived ? 'Unarchive' : 'Archive',
          icon: Icon(_showArchived ? Icons.unarchive_outlined : Icons.archive_outlined),
          onPressed: () async {
            await _archiveConversations(me, convs);
            _exitSelection();
          },
        ),
        IconButton(
          key: const Key('chat-list-select-delete'),
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline_rounded, color: DarkTrust.danger),
          onPressed: () => _deleteConversations(me, convs),
        ),
        if (convs.length == 1)
          IconButton(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => _showChatActions(me, convs.first),
          ),
      ],
    );
  }

  Widget _emptyFor(bool isAr, bool firstRun) {
    if (firstRun) {
      return ChatListEmpty(
        message: isAr ? 'ابدأ بشخص واحد.' : 'Start with one person.',
        actionLabel: isAr ? 'محادثة جديدة' : 'New chat',
        onAction: () => _startChat(context),
        children: [
          for (final prompt in starterPrompts)
            ChatListPromptRow(
              label: prompt.label(isAr),
              onTap: () => _fillComposer(prompt.fill(isAr)),
            ),
        ],
      );
    }
    final icon = _showLockedVault
        ? Icons.lock_outline_rounded
        : _showArchived
            ? Icons.archive_outlined
            : switch (_filter) {
                'unread' => Icons.mark_chat_read_outlined,
                'favorites' => Icons.star_outline_rounded,
                'groups' => Icons.groups_outlined,
                _ => Icons.forum_outlined,
              };
    final message = _showLockedVault
        ? (isAr ? 'لا توجد محادثات مقفلة في الخزنة.' : 'No locked chats in your vault.')
        : _showArchived
            ? (isAr
                ? 'لا توجد محادثات مؤرشفة بعد. مرّر أي محادثة لأرشفتها.'
                : 'No archived chats yet. Swipe any chat to archive it.')
            : switch (_filter) {
                'unread' => isAr
                    ? 'أنت على اطلاع بكل شيء — لا رسائل غير مقروءة.'
                    : 'You are all caught up — no unread chats.',
                'favorites' => isAr
                    ? 'لا مفضلة بعد. حدّد الأصدقاء المقربين بنجمة لتراهم هنا.'
                    : 'No favorites yet. Star close friends to pin them here.',
                'groups' => isAr ? 'لا توجد مجموعات بعد.' : 'No groups yet.',
                _ => isAr
                    ? 'ابحث عن @اسم_المستخدم بالأعلى لبدء محادثة.'
                    : 'Search a @username above to start a conversation.',
              };
    return ChatListEmpty(message: message, icon: icon);
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    // Local palette: Dark Trust values for everything this screen draws,
    // including the parts that read the ambient theme (header title, menus).
    final theme = base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: DarkTrust.accent,
        onSurface: DarkTrust.text,
        onSurfaceVariant: DarkTrust.textSecondary,
        surface: DarkTrust.canvas,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: DarkTrust.surface,
        textStyle: const TextStyle(color: DarkTrust.text),
      ),
    );

    return Theme(
      data: theme,
      child: StreamBuilder<List<LocalAccount>>(
      stream: _accountStream,
      builder: (context, accSnap) {
        final accounts = accSnap.data ?? [];
        final me = accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;
        if (me == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final isAr = Localizations.localeOf(context).languageCode == 'ar';
        final clearance = kGlassDockClearance + viewBottomInset(context);
        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selecting) _exitSelection();
          },
          child: Scaffold(
          backgroundColor: DarkTrust.canvas,
          appBar: _selecting
              ? _selectionBar(me)
              : AppBar(
            backgroundColor: DarkTrust.canvas,
            foregroundColor: DarkTrust.text,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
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
                  MaterialPageRoute<void>(builder: (_) => const CommunitiesHubScreen()),
                ),
              ),
              IconButton(
                tooltip: 'Camera',
                icon: const Icon(Icons.photo_camera_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const StoriesScreen()),
                ),
              ),
              // Starred, the locked vault and Settings live behind one menu so
              // the title keeps room for the handle.
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (value) async {
                  switch (value) {
                    case 'starred':
                      _openStarredMessages(me);
                    case 'vault':
                      if (!_showLockedVault) {
                        final ok = await _promptUnlockChat('__vault__');
                        if (!ok) return;
                      }
                      setState(() => _showLockedVault = !_showLockedVault);
                    case 'settings':
                      if (context.mounted) {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
                        );
                      }
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'starred', child: Text('Starred messages')),
                  PopupMenuItem(
                    value: 'vault',
                    child: Text(_showLockedVault ? 'Hide locked chats' : 'Locked chats'),
                  ),
                  const PopupMenuItem(value: 'settings', child: Text('Settings')),
                ],
              ),
            ],
          ),
          // New Chat floats above the shell's dock.
          floatingActionButton: ChatListNewChatButton(
            bottomClearance: clearance,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()),
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: ChatListSearchPill(
                  controller: _searchCtrl,
                  onChanged: (q) => _onSearchChanged(q, me.uid),
                  onSubmitted: (q) {
                    final query = q.trim();
                    if (query.isNotEmpty && !query.startsWith('@')) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => GeminiChatScreen(initialPrompt: query),
                        ),
                      );
                    }
                  },
                  onClear: () {
                    _searchCtrl.clear();
                    _onSearchChanged('', me.uid);
                  },
                ),
              ),

              if (!_searchingUsers) ...[
                NotesTray(me: me),
                const Divider(height: 8, color: DarkTrust.hairlineSoft),
              ],

              if (_searchingUsers) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      const Text(
                        'Global @username Directory',
                        style: TextStyle(fontSize: 12, color: DarkTrust.textSecondary),
                      ),
                      if (_loadingRemote) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: DarkTrust.accent),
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
                        return DarkTrustCard(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          radius: 14,
                          onTap: () => _startDirectChatWithUser(me, u),
                          child: Row(
                            children: [
                              Text(u['avatar'] as String? ?? '🦊', style: const TextStyle(fontSize: 24)),
                              const SizedBox(width: 10),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u['displayName'] as String? ?? 'User',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700, color: DarkTrust.text),
                                  ),
                                  Text(
                                    '@${u['username']}',
                                    style: const TextStyle(fontSize: 12, color: DarkTrust.accent),
                                  ),
                                ],
                              ),
                              IconButton(
                                tooltip: 'Add Friend',
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 20, color: DarkTrust.accent),
                                onPressed: () async {
                                  try {
                                    await ref.read(friendServiceProvider).sendRequest(
                                          myUid: me.uid,
                                          peerProfile: u,
                                        );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Friend request sent to @${u['username']}')),
                                      );
                                    }
                                  } catch (_) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Could not send the request. Check your connection.')),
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
                const Divider(height: 16, color: DarkTrust.hairlineSoft),
              ],

              if (!_searchingUsers) ...[
                ChatListFilters(
                  labels: const ['All', 'Unread', 'Favorites', 'Groups'],
                  selected: _showArchived
                      ? -1
                      : const ['all', 'unread', 'favorites', 'groups'].indexOf(_filter),
                  onSelected: (i) => setState(() {
                    _filter = const ['all', 'unread', 'favorites', 'groups'][i];
                    _showArchived = false;
                  }),
                ),
                InkWell(
                  onTap: () => setState(() => _showArchived = !_showArchived),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Icon(
                          _showArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
                          size: 20,
                          color: DarkTrust.textSecondary,
                        ),
                        const SizedBox(width: 16),
                        Text(
                          _showArchived ? 'Archived (tap to go back)' : 'Archived',
                          style: const TextStyle(fontSize: 14, color: DarkTrust.text),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              Expanded(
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
                          if (_showArchived) return _archivedIds.contains(c.id);
                          if (_archivedIds.contains(c.id)) return false;
                          return switch (_filter) {
                            'unread' => c.unreadCount > 0,
                            'favorites' => contactMap[c.id]?.isCloseFriend ?? false,
                            'groups' => c.kind != 'direct',
                            _ => true,
                          };
                        }).toList();
                        _visible = chats;
                        final firstRun = !_showLockedVault &&
                            !_showArchived &&
                            _filter == 'all' &&
                            allChats.isEmpty;
                        final rows = [
                          for (final conv in chats)
                            ChatListRowData(
                              id: conv.id,
                              name: contactMap[conv.id]?.privateNickname ?? conv.title,
                              preview: conv.lastMessagePreview.isEmpty
                                  ? (isAr ? 'لا توجد رسائل بعد' : 'No messages yet')
                                  : conv.lastMessagePreview,
                              timestamp: conv.lastMessageAt,
                              avatar: conv.avatar,
                              unreadCount: conv.unreadCount,
                              isPinned: conv.isPinned,
                              isMuted: conv.isMuted || _isMutedNow(conv.id),
                            ),
                        ];
                        Conversation byId(ChatListRowData r) =>
                            chats.firstWhere((c) => c.id == r.id);
                        return ChatListView(
                          rows: rows,
                          selectedIds: _selected,
                          archivedView: _showArchived,
                          bottomPadding: clearance + 88,
                          empty: _emptyFor(isAr, firstRun),
                          onTap: (r) {
                            if (_selecting) {
                              _toggleSelected(r.id);
                            } else {
                              _openConversation(me, byId(r));
                            }
                          },
                          onLongPress: (r) => _toggleSelected(r.id),
                          onPin: (r) => _pinConversations(me, [byId(r)]),
                          onArchive: (r) => _archiveConversations(me, [byId(r)]),
                          onDelete: (r) => _deleteConversations(me, [byId(r)]),
                          onRequests: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MessageRequestsScreen(meUid: me.uid),
                            ),
                          ),
                          requestsLabel: isAr ? 'الطلبات' : 'Requests',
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
      },
    ),
    );
  }
}
