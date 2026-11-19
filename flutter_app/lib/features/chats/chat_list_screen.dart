import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/security/security_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widget_service.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import '../settings/settings_screen.dart';
import '../social/notes_widget.dart';
import 'chat_screen.dart';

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
  List<Map<String, dynamic>> _remoteUsers = [];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
          body: Column(
            children: [
              // Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (q) => _onSearchChanged(q, me.uid),
                  decoration: InputDecoration(
                    hintText: 'Search @username or conversations...',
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
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const Divider(height: 16),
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
                        final chats = chatSnap.data ?? [];
                        if (chats.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _showLockedVault ? Icons.lock_rounded : Icons.forum_outlined,
                                    size: 54,
                                    color: theme.colorScheme.outline,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _showLockedVault
                                        ? 'No locked chats in your vault.'
                                        : 'Search a @username above to start an E2EE conversation.',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (!_showLockedVault) ...[
                                    const SizedBox(height: 14),
                                    OutlinedButton.icon(
                                      onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(builder: (_) => const MigrationAndImportScreen()),
                                      ),
                                      icon: const Icon(Icons.upload_file_rounded),
                                      label: const Text('Import WhatsApp .txt History'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                          itemCount: chats.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final conv = chats[idx];
                            final contact = contactMap[conv.id];
                            final displayTitle = contact?.privateNickname ?? conv.title;
                            final streak = contact?.streakCount ?? 0;

                            return FlatSurfaceCard(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              onTap: () => _openConversation(me, conv),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 24,
                                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                                    child: Text(conv.avatar, style: const TextStyle(fontSize: 22)),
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
                                          decoration: BoxDecoration(
                                            color: theme.colorScheme.primary,
                                            borderRadius: BorderRadius.circular(10),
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
