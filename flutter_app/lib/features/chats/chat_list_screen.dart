import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/security/security_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widget_service.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import '../../core/router/app_router.dart';
import '../settings/settings_screen.dart';
import '../social/friend_service.dart';
import '../ai/gemini_chat_screen.dart';
import '../social/notes_widget.dart';
import '../social/stories_screen.dart';
import 'chat_screen.dart';
import 'find_friends_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return StreamBuilder<List<LocalAccount>>(
      stream: db.accountsDao.watchAllAccounts(),
      builder: (context, accSnap) {
        final accounts = accSnap.data ?? [];
        final me = accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;
        if (me == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => AccountSwitcherSheet.show(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text(me.avatar, style: const TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Chat Pro',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                        ],
                      ),
                      Text(
                        '@${me.username}',
                        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ],
              ),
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
                icon: const Icon(Icons.camera_alt_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const StoriesScreen()),
                ),
              ),
              IconButton(
                tooltip: 'Starred Messages',
                icon: const Icon(Icons.star_outline_rounded),
                onPressed: () => _openStarredMessages(me),
              ),
              IconButton(
                tooltip: _showLockedVault ? 'Hide Locked Chats' : 'Locked Chats Vault',
                icon: Icon(_showLockedVault ? Icons.lock_open_rounded : Icons.lock_outline_rounded),
                onPressed: () async {
                  if (!_showLockedVault) {
                    final ok = await _promptUnlockChat('__vault__');
                    if (!ok) return;
                  }
                  setState(() => _showLockedVault = !_showLockedVault);
                },
              ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            backgroundColor: AppTheme.accentGreen,
            tooltip: 'New Chat / Find Friends',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()),
            ),
            child: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white),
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
                          builder: (_) => GeminiChatScreen(initialPrompt: query),
                        ),
                      );
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Search or ask Gemini...',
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

              // Pinned Gemini assistant entry (single built-in AI).
              if (!_searchingUsers) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const GeminiChatScreen()),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF3390EC), Color(0xFF9B72F2)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Ask Gemini — search or ask anything',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                          ),
                          Icon(Icons.arrow_outward_rounded, color: Colors.white70, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
              ],

              // Prominent Instagram-Style 24h Notes Tray ("Your note" + Friends' active notes)
              if (!_searchingUsers) ...[
                NotesTray(me: me),
                const Divider(height: 8),
              ],

              // Global @username Search Results
              if (_searchingUsers) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      Text('Global @username Directory', style: theme.textTheme.labelMedium),
                      if (_loadingRemote) ...[
                        const SizedBox(width: 8),
                        const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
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
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '@${u['username']}',
                                    style: TextStyle(fontSize: 12, color: theme.colorScheme.primary),
                                  ),
                                ],
                              ),
                              IconButton(
                                tooltip: 'Add Friend',
                                icon: Icon(Icons.person_add_alt_1_rounded,
                                    size: 20, color: AppTheme.accentBlue),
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
                const Divider(height: 16),
              ],

              // WhatsApp-style filter chips + Archived row
              if (!_searchingUsers) ...[
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final chip in const [
                        ('all', 'All'),
                        ('unread', 'Unread'),
                        ('favorites', 'Favorites'),
                        ('groups', 'Groups'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(chip.$2),
                            selected: _filter == chip.$1 && !_showArchived,
                            selectedColor: AppTheme.accentGreen,
                            labelStyle: TextStyle(
                              color: _filter == chip.$1 && !_showArchived ? Colors.white : null,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => setState(() {
                              _filter = chip.$1;
                              _showArchived = false;
                            }),
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('New'),
                        onPressed: () => _searchCtrl.text = '',
                      ),
                    ],
                  ),
                ),
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(
                    _showArchived ? Icons.unarchive_rounded : Icons.archive_outlined,
                    size: 20,
                    color: AppTheme.accentGreen,
                  ),
                  title: Text(_showArchived ? 'Archived (tap to go back)' : 'Archived'),
                  onTap: () => setState(() => _showArchived = !_showArchived),
                ),
              ],

              // Active / Pinned / Locked Conversations List
              Expanded(
                child: StreamBuilder<List<Contact>>(
                  stream: db.contactsDao.watchContacts(me.uid),
                  builder: (context, contactSnap) {
                    final contactMap = {
                      for (final c in (contactSnap.data ?? [])) c.peerUid: c,
                    };

                    return StreamBuilder<List<Conversation>>(
                      stream: _showLockedVault
                          ? db.chatsDao.watchLockedConversations(me.uid)
                          : db.chatsDao.watchConversations(me.uid, includeLocked: false),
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
                        if (chats.isEmpty) {
                          final isAr = Localizations.localeOf(context).languageCode == 'ar';
                          final (emptyIcon, emptyText) = _showLockedVault
                              ? (Icons.lock_rounded, isAr ? 'لا توجد محادثات مقفلة في الخزنة.' : 'No locked chats in your vault.')
                              : _showArchived
                                  ? (Icons.archive_outlined, isAr ? 'لا توجد محادثات مؤرشفة بعد. اضغط مطولاً على أي محادثة لأرشفتها.' : 'No archived chats yet. Long-press any chat to archive it.')
                                  : switch (_filter) {
                                      'unread' => (Icons.mark_chat_read_rounded, isAr ? 'أنت على اطلاع بكل شيء — لا رسائل غير مقروءة.' : 'You are all caught up — no unread chats.'),
                                      'favorites' => (Icons.star_outline_rounded, isAr ? 'لا مفضلة بعد. حدّد الأصدقاء المقربين بنجمة لتراهم هنا.' : 'No favorites yet. Star close friends to pin them here.'),
                                      'groups' => (Icons.groups_outlined, isAr ? 'لا توجد مجموعات بعد.' : 'No groups yet.'),
                                      _ => (Icons.forum_outlined, isAr ? 'ابحث عن @اسم_المستخدم بالأعلى لبدء محادثة مشفرة.' : 'Search a @username above to start an E2EE conversation.'),
                                    };
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(emptyIcon, size: 54, color: theme.colorScheme.outline),
                                  const SizedBox(height: 12),
                                  Text(
                                    emptyText,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (!_showLockedVault && !_showArchived && _filter == 'all') ...[
                                    const SizedBox(height: 14),
                                    FilledButton.icon(
                                      onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()),
                                      ),
                                      icon: const Icon(Icons.person_search_rounded),
                                      label: Text(isAr ? 'العثور على الأصدقاء' : 'Find Friends'),
                                    ),
                                    const SizedBox(height: 8),
                                    OutlinedButton.icon(
                                      onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(builder: (_) => const MigrationAndImportScreen()),
                                      ),
                                      icon: const Icon(Icons.upload_file_rounded),
                                      label: Text(isAr ? 'استيراد سجل واتساب (.txt)' : 'Import WhatsApp .txt History'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }

                        return ListView.separated(
                          // Bottom padding clears the floating glass nav pill and the
                          // floating action button.
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 150),
                          itemCount: chats.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final conv = chats[idx];
                            final contact = contactMap[conv.id];
                            final displayTitle = contact?.privateNickname ?? conv.title;
                            final streak = contact?.streakCount ?? 0;

                            return _EntranceTile(
                              key: ValueKey('chat-${conv.id}'),
                              child: GestureDetector(
                              onLongPress: () => _showChatActions(me, conv),
                              child: FlatSurfaceCard(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              onTap: () => _openConversation(me, conv),
                              child: Row(
                                children: [
                                  Hero(
                                    tag: 'conv-avatar-${conv.id}',
                                    child: Stack(
                                    children: [
                                      CircleAvatar(
                                        radius: 24,
                                        backgroundColor: theme.colorScheme.surfaceContainerHigh,
                                        child: Text(conv.avatar, style: const TextStyle(fontSize: 22)),
                                      ),
                                      if (conv.kind == 'direct')
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: _PresenceDot(peerUid: conv.id),
                                        ),
                                    ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                displayTitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.titleSmall?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (streak > 0) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: AppTheme.streakOrange.withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  '🔥 $streak',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppTheme.streakOrange,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            if (conv.isPinned) ...[
                                              const SizedBox(width: 4),
                                              Icon(Icons.push_pin_rounded, size: 14, color: theme.colorScheme.primary),
                                            ],
                                            if (_isMutedNow(conv.id)) ...[
                                              const SizedBox(width: 4),
                                              Icon(Icons.notifications_off_rounded,
                                                  size: 14, color: theme.colorScheme.onSurfaceVariant),
                                            ],
                                            if (conv.isLocked) ...[
                                              const SizedBox(width: 4),
                                              Icon(Icons.lock_rounded, size: 14, color: theme.colorScheme.tertiary),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          conv.lastMessagePreview.isEmpty
                                              ? 'End-to-end encrypted chat'
                                              : conv.lastMessagePreview,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall?.copyWith(
                                            color: theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (conv.lastMessageAt != null)
                                        Text(
                                          DateFormat.Hm().format(conv.lastMessageAt!),
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      if (conv.unreadCount > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: const BoxDecoration(
                                            color: AppTheme.badgeCoral,
                                            borderRadius: BorderRadius.all(Radius.circular(10)),
                                          ),
                                          child: Text(
                                            '${conv.unreadCount}',
                                            style: TextStyle(
                                              color: theme.colorScheme.onPrimary,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                              ),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Small green presence dot; loads peer presence once (Supabase last_seen).
class _PresenceDot extends ConsumerStatefulWidget {
  const _PresenceDot({required this.peerUid});
  final String peerUid;

  @override
  ConsumerState<_PresenceDot> createState() => _PresenceDotState();
}

class _PresenceDotState extends ConsumerState<_PresenceDot> {
  bool _online = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final online = await ref.read(relayRepositoryProvider).isPeerOnline(widget.peerUid);
      if (mounted) setState(() => _online = online);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_online) return const SizedBox.shrink();
    return Container(
      width: 13,
      height: 13,
      decoration: BoxDecoration(
        color: AppTheme.accentGreen,
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
      ),
    );
  }
}

/// One-time staggered entrance for chat tiles (spring slide + fade).
class _EntranceTile extends StatefulWidget {
  const _EntranceTile({super.key, required this.child});
  final Widget child;

  @override
  State<_EntranceTile> createState() => _EntranceTileState();
}

class _EntranceTileState extends State<_EntranceTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack);
    return AnimatedBuilder(
      animation: curve,
      child: widget.child,
      builder: (context, child) {
        final v = curve.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child),
        );
      },
    );
  }
}
