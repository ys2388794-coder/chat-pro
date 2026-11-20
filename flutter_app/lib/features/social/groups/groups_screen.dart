import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/user_friendly_error.dart';
import '../../../core/db/app_database.dart';
import '../../../core/supabase/supabase_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../chats/chat_screen.dart';

class _GroupEntry {
  _GroupEntry(this.row, this.members);
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> members;
  String get id => row['id'] as String? ?? '';
  String get name => row['title'] as String? ?? 'Group';
  String get avatar => (row['avatar_url'] as String?)?.isNotEmpty == true ? row['avatar_url'] as String : '👥';
}

/// Groups (up to 256 members) backed by Supabase `conversations` +
/// `conversation_members`, with Admin roles and group settings.
class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({super.key});

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
  List<_GroupEntry> _groups = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<LocalAccount?> _me() =>
      ref.read(appDatabaseProvider).accountsDao.getActiveAccount();

  Future<void> _load() async {
    try {
      final me = await _me();
      if (me == null) return;
      await supabaseService.ensureInitialized();
      final memberships = await supabaseService.client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', me.uid);
      final ids = (memberships as List)
          .map((r) => (r as Map)['conversation_id'] as String)
          .toList();
      if (ids.isEmpty) {
        if (mounted) {
          setState(() {
            _groups = [];
            _loading = false;
          });
        }
        return;
      }
      final convs = await supabaseService.client
          .from('conversations')
          .select()
          .inFilter('id', ids)
          .eq('kind', 'group')
          .order('created_at', ascending: false);
      final entries = <_GroupEntry>[];
      for (final row in convs as List) {
        final map = Map<String, dynamic>.from(row as Map);
        final members = await supabaseService.client
            .from('conversation_members')
            .select('user_id, role')
            .eq('conversation_id', map['id']);
        entries.add(_GroupEntry(
          map,
          (members as List).map((m) => Map<String, dynamic>.from(m as Map)).toList(),
        ));
      }
      if (mounted) {
        setState(() {
          _groups = entries;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createGroupDialog(LocalAccount me) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final db = ref.read(appDatabaseProvider);
    final contacts = await db.contactsDao.watchContacts(me.uid).first;
    final selectedMemberUids = <String>{me.uid};

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Create Group (Max 256)'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Group Name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Select Members:', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  for (final c in contacts)
                    CheckboxListTile(
                      dense: true,
                      value: selectedMemberUids.contains(c.peerUid),
                      title: Text(c.privateNickname ?? c.displayName),
                      subtitle: Text('@${c.username}'),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selectedMemberUids.add(c.peerUid);
                          } else {
                            selectedMemberUids.remove(c.peerUid);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final title = nameCtrl.text.trim();
                if (title.isEmpty) return;
                try {
                  await supabaseService.ensureInitialized();
                  final created = await supabaseService.client
                      .from('conversations')
                      .insert({
                        'kind': 'group',
                        'title': title,
                        'avatar_url': '👥',
                        'created_by': me.uid,
                      })
                      .select('id')
                      .single();
                  final groupId = created['id'] as String;
                  await supabaseService.client.from('conversation_members').insert([
                    for (final uid in selectedMemberUids.take(256))
                      {
                        'conversation_id': groupId,
                        'user_id': uid,
                        'role': uid == me.uid ? 'owner' : 'member',
                      },
                  ]);

                  await db.chatsDao.upsertConversation(
                    ConversationsCompanion(
                      id: Value('grp_$groupId'),
                      ownerUid: Value(me.uid),
                      kind: const Value('group'),
                      title: Value(title),
                      avatar: const Value('👥'),
                      lastMessageAt: Value(DateTime.now()),
                    ),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _load();
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(friendlyErrorMessage(e, isArabic: false))),
                    );
                  }
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openGroupAdminSettings(LocalAccount me, _GroupEntry group) async {
    final members = group.members;
    final myRole = members.where((m) => m['user_id'] == me.uid).firstOrNull?['role'] as String?;
    final isAdmin = myRole == 'admin' || myRole == 'owner';

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${group.name} · Settings & Roles',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                // Tabs: Members / Media / Settings summary
                DefaultTabController(
                  length: 3,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const TabBar(
                        tabs: [
                          Tab(text: 'Members'),
                          Tab(text: 'Media'),
                          Tab(text: 'Settings'),
                        ],
                      ),
                      SizedBox(
                        height: 240,
                        child: TabBarView(
                          children: [
                            ListView.builder(
                              itemCount: members.length,
                              itemBuilder: (_, idx) {
                                final m = members[idx];
                                final mUid = m['user_id'] as String? ?? '';
                                final mRole = m['role'] as String? ?? 'member';
                                final mIsAdmin = mRole == 'admin' || mRole == 'owner';
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(mUid == me.uid ? '${me.displayName} (You)' : mUid),
                                  subtitle: Text(mIsAdmin ? 'Admin' : 'Member'),
                                  trailing: isAdmin && mUid != me.uid
                                      ? TextButton(
                                          onPressed: () async {
                                            try {
                                              await supabaseService.client
                                                  .from('conversation_members')
                                                  .update({'role': mIsAdmin ? 'member' : 'admin'})
                                                  .eq('conversation_id', group.id)
                                                  .eq('user_id', mUid);
                                              if (ctx.mounted) Navigator.of(ctx).pop();
                                              _load();
                                            } catch (_) {}
                                          },
                                          child: Text(mIsAdmin ? 'Demote' : 'Make Admin'),
                                        )
                                      : null,
                                );
                              },
                            ),
                            const Center(child: Text('Shared media appears in the group chat info.')),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.people_outline_rounded),
                                  title: Text('${members.length} members'),
                                  subtitle: const Text('Groups support up to 256 members'),
                                ),
                                const ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.lock_outline_rounded),
                                  title: Text('End-to-end encrypted'),
                                  subtitle: Text('Group keys rotate when members change'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const Center(child: CircularProgressIndicator());

        return Scaffold(
          appBar: AppBar(
            title: const Text('Groups'),
            actions: [
              IconButton(
                tooltip: 'New Group',
                icon: const Icon(Icons.group_add_rounded),
                onPressed: () => _createGroupDialog(me),
              ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _groups.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.groups_outlined, size: 54, color: theme.colorScheme.outline),
                          const SizedBox(height: 10),
                          const Text('No groups yet. Tap + above to create one.'),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _groups.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final g = _groups[i];
                        return FlatSurfaceCard(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ChatScreen(
                                  conversationId: 'grp_${g.id}',
                                  title: g.name,
                                  avatar: g.avatar,
                                  kind: 'group',
                                ),
                              ),
                            );
                          },
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 24,
                                backgroundColor: theme.colorScheme.primaryContainer,
                                child: Text(g.avatar, style: const TextStyle(fontSize: 22)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      g.name,
                                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      '${g.members.length} members',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Group Settings & Roles',
                                icon: const Icon(Icons.admin_panel_settings_outlined),
                                onPressed: () => _openGroupAdminSettings(me, g),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        );
      },
    );
  }
}
