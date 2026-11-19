import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../chats/chat_screen.dart';

/// Groups (up to 256 members) with Admin roles, Group Settings, and single-doc queue fan-out.
class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({super.key});

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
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
                final refDoc = await FirebaseFirestore.instance.collection('groups').add({
                  'name': title,
                  'description': descCtrl.text.trim(),
                  'avatar': '👥',
                  'ownerUid': me.uid,
                  'admins': [me.uid],
                  'members': selectedMemberUids.toList(),
                  'onlyAdminsCanPost': false,
                  'createdAt': FieldValue.serverTimestamp(),
                });

                await db.chatsDao.upsertConversation(
                  ConversationsCompanion(
                    id: Value('grp_${refDoc.id}'),
                    ownerUid: Value(me.uid),
                    kind: const Value('group'),
                    title: Value(title),
                    avatar: const Value('👥'),
                    lastMessageAt: Value(DateTime.now()),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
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

  Future<void> _openGroupAdminSettings(LocalAccount me, DocumentSnapshot<Map<String, dynamic>> doc) async {
    final data = doc.data() ?? {};
    final admins = List<String>.from(data['admins'] as List? ?? []);
    final members = List<String>.from(data['members'] as List? ?? []);
    final isAdmin = admins.contains(me.uid);
    bool onlyAdmins = data['onlyAdminsCanPost'] as bool? ?? false;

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
                  '${data['name']} · Settings & Roles',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (isAdmin)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Only Admins Can Send Messages'),
                    value: onlyAdmins,
                    onChanged: (v) async {
                      setSheetState(() => onlyAdmins = v);
                      await doc.reference.update({'onlyAdminsCanPost': v});
                    },
                  ),
                Text('Members (${members.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: members.length,
                    itemBuilder: (_, idx) {
                      final mUid = members[idx];
                      final mIsAdmin = admins.contains(mUid);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(mUid == me.uid ? '${me.displayName} (You)' : mUid),
                        subtitle: Text(mIsAdmin ? 'Admin' : 'Member'),
                        trailing: isAdmin && mUid != me.uid
                            ? TextButton(
                                onPressed: () async {
                                  await doc.reference.update({
                                    'admins': mIsAdmin
                                        ? FieldValue.arrayRemove([mUid])
                                        : FieldValue.arrayUnion([mUid]),
                                  });
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                                child: Text(mIsAdmin ? 'Demote' : 'Make Admin'),
                              )
                            : null,
                      );
                    },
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
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('groups')
                .where('members', arrayContains: me.uid)
                .snapshots(),
            builder: (context, snap) {
              final groups = snap.data?.docs ?? [];
              if (groups.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.groups_outlined, size: 54, color: theme.colorScheme.outline),
                      const SizedBox(height: 10),
                      const Text('No groups yet. Tap + above to create one.'),
                    ],
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: groups.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final g = groups[i];
                  final d = g.data();
                  final members = List<String>.from(d['members'] as List? ?? []);
                  return FlatSurfaceCard(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChatScreen(
                            conversationId: 'grp_${g.id}',
                            title: d['name'] as String? ?? 'Group',
                            avatar: d['avatar'] as String? ?? '👥',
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
                          child: Text(d['avatar'] as String? ?? '👥', style: const TextStyle(fontSize: 22)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d['name'] as String? ?? 'Group',
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${members.length} members · ${d['description'] ?? ''}',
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
              );
            },
          ),
        );
      },
    );
  }
}
