import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/user_friendly_error.dart';
import '../../../core/db/app_database.dart';
import '../../../core/design/dark_trust_components.dart';
import '../../../core/theme/dark_trust.dart';
import '../../chats/chat_screen.dart';
import '../../chats/find_friends_screen.dart';
import '../../communities/communities_widgets.dart';
import 'groups_repository.dart';

/// Section label, same eyebrow style as the communities hub.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 10),
        child: Text(text, style: comLabelStyle),
      );
}

/// Groups (up to 256 members) backed by Supabase `conversations` +
/// `conversation_members`, with Admin roles and group settings.
///
/// Group chats are plaintext. Nothing here shows a lock, an encryption mark or
/// a disappearing-message timer.
class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({
    super.key,
    this.embedded = false,
    this.repository = const SupabaseGroupsRepository(),
  });

  /// True when a parent screen already supplies the title and navigation (the
  /// Communities hub tab). Drops the title and keeps only the new-group
  /// action, so the header does not stack under the hub's app bar.
  final bool embedded;

  /// Data source. Tests pass a fake; the app uses Supabase.
  final GroupsRepository repository;

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
  List<GroupEntry> _groups = [];
  bool _loading = true;
  Object? _error;

  /// Read once; a future created in build() resets its FutureBuilder every frame.
  late Future<LocalAccount?> _account;

  @override
  void initState() {
    super.initState();
    _account = ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await _account;
      if (me == null) return;
      final entries = await widget.repository.listGroups(me.uid);
      if (mounted) {
        setState(() {
          _groups = entries;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  /// Retry from the failure state: clear the error, show the ring, reload.
  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _load();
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
          backgroundColor: DarkTrust.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: DarkTrust.hairline),
          ),
          title: Text(comT(context, 'Create Group (Max 256)', 'إنشاء مجموعة (حتى 256)'),
              style: comNameStyle.copyWith(fontSize: 18)),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(fontSize: 16, color: DarkTrust.text),
                    decoration: comField(comT(context, 'Group Name', 'اسم المجموعة')),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    style: const TextStyle(fontSize: 16, color: DarkTrust.text),
                    decoration: comField(comT(context, 'Description', 'الوصف')),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(comT(context, 'SELECT MEMBERS', 'اختر الأعضاء'), style: comLabelStyle),
                  ),
                  for (final c in contacts)
                    Row(
                      children: [
                        DarkTrustCheckTile(
                          checked: selectedMemberUids.contains(c.peerUid),
                          semanticLabel: c.privateNickname ?? c.displayName,
                          onChanged: (checked) => setDialogState(() {
                            if (checked) {
                              selectedMemberUids.add(c.peerUid);
                            } else {
                              selectedMemberUids.remove(c.peerUid);
                            }
                          }),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.privateNickname ?? c.displayName,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: comNameStyle),
                              Text('@${c.username}', style: comMetaStyle),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: DarkTrust.textSecondary,
                minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(comT(context, 'Cancel', 'إلغاء')),
            ),
            ComPrimaryButton(
              label: comT(context, 'Create', 'إنشاء'),
              onPressed: () async {
                final title = nameCtrl.text.trim();
                if (title.isEmpty) return;
                try {
                  final groupId = await widget.repository.createGroup(
                    title: title,
                    createdBy: me.uid,
                    memberUids: selectedMemberUids,
                  );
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
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openGroupAdminSettings(LocalAccount me, GroupEntry group) async {
    final members = group.members;
    final myRole = members.where((m) => m['user_id'] == me.uid).firstOrNull?['role'] as String?;
    final isAdmin = myRole == 'admin' || myRole == 'owner';
    var tab = 0;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        side: BorderSide(color: DarkTrust.hairline),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(comT(context, 'SETTINGS & ROLES', 'الإعدادات والأدوار'), style: comLabelStyle),
                const SizedBox(height: 6),
                Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: comNameStyle),
                const SizedBox(height: 12),
                DarkTrustSegmentedControl(
                  labels: [
                    comT(context, 'Members', 'الأعضاء'),
                    comT(context, 'Media', 'الوسائط'),
                    comT(context, 'Settings', 'الإعدادات'),
                  ],
                  index: tab,
                  onChanged: (i) => setSheetState(() => tab = i),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 240,
                  child: switch (tab) {
                    0 => ListView.builder(
                        itemCount: members.length,
                        itemBuilder: (_, idx) {
                          final m = members[idx];
                          final mUid = m['user_id'] as String? ?? '';
                          final mRole = m['role'] as String? ?? 'member';
                          final mIsAdmin = mRole == 'admin' || mRole == 'owner';
                          return ListTile(
                            minTileHeight: DarkTrust.minTapTarget,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              mUid == me.uid ? '${me.displayName} (You)' : mUid,
                              style: comNameStyle,
                            ),
                            subtitle: Text(
                              mIsAdmin ? comT(context, 'Admin', 'مشرف') : comT(context, 'Member', 'عضو'),
                              style: comMetaStyle,
                            ),
                            trailing: isAdmin && mUid != me.uid
                                ? TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: DarkTrust.accent,
                                      minimumSize:
                                          const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
                                    ),
                                    onPressed: () async {
                                      try {
                                        await widget.repository.setRole(
                                          groupId: group.id,
                                          userId: mUid,
                                          role: mIsAdmin ? 'member' : 'admin',
                                        );
                                        if (ctx.mounted) Navigator.of(ctx).pop();
                                        _load();
                                      } catch (_) {}
                                    },
                                    child: Text(mIsAdmin
                                        ? comT(context, 'Demote', 'إزالة الإشراف')
                                        : comT(context, 'Make Admin', 'جعله مشرفًا')),
                                  )
                                : null,
                          );
                        },
                      ),
                    1 => Center(
                        child: Text(
                          comT(context, 'Shared media appears in the group chat info.',
                              'تظهر الوسائط المشتركة في معلومات المجموعة.'),
                          style: comMetaStyle,
                        ),
                      ),
                    _ => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            minTileHeight: DarkTrust.minTapTarget,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.people_outline_rounded, color: DarkTrust.text),
                            title: Text(
                                comT(context, '${members.length} members', '${members.length} أعضاء'),
                                style: comNameStyle),
                            subtitle: Text(
                                comT(context, 'Groups support up to 256 members',
                                    'تدعم المجموعات حتى 256 عضوًا'),
                                style: comMetaStyle),
                          ),
                        ],
                      ),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openGroup(GroupEntry g) {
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
  }

  Widget _stateBlock(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: DarkTrustProgressRing()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: DarkTrustBanner(
          message: comT(context, "Couldn't load groups. Tap to retry.",
              'تعذّر تحميل المجموعات. اضغط لإعادة المحاولة.'),
          onTap: _retry,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: DarkTrustCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(comT(context, 'No groups yet', 'لا مجموعات بعد'), style: comNameStyle),
            const SizedBox(height: 6),
            Text(comT(context, 'Groups you join will appear here.', 'المجموعات التي تنضم إليها ستظهر هنا.'),
                style: comMetaStyle),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LocalAccount?>(
      future: _account,
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) {
          return const ColoredBox(
            color: DarkTrust.canvas,
            child: Center(child: DarkTrustProgressRing()),
          );
        }
        final newGroup = ComIconButton(
          tooltip: comT(context, 'New Group', 'مجموعة جديدة'),
          icon: Icons.group_add_outlined,
          onPressed: () => _createGroupDialog(me),
        );

        return Scaffold(
          backgroundColor: DarkTrust.canvas,
          body: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                if (widget.embedded)
                  SliverToBoxAdapter(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 10, top: 4),
                        child: newGroup,
                      ),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 10, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(comT(context, 'GROUPS', 'المجموعات'), style: comLabelStyle),
                                const SizedBox(height: 6),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    comT(context, 'Groups', 'المجموعات'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w600,
                                      height: 1.1,
                                      color: DarkTrust.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          newGroup,
                        ],
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionLabel(comT(context, 'DISCOVER', 'اكتشف')),
                      ComRow(
                        leading: const Icon(Icons.person_add_alt_outlined,
                            size: 22, color: DarkTrust.accent),
                        title: comT(context, 'Find friends', 'إضافة أصدقاء'),
                        subtitle: comT(context, 'By username, phone or contact',
                            'باسم المستخدم أو الهاتف أو جهات الاتصال'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const FindFriendsScreen()),
                        ),
                      ),
                      _SectionLabel(comT(context, 'YOUR GROUPS', 'مجموعاتك')),
                    ],
                  ),
                ),
                if (_loading || _error != null || _groups.isEmpty)
                  SliverToBoxAdapter(child: _stateBlock(context))
                else
                  SliverList.builder(
                    itemCount: _groups.length,
                    itemBuilder: (_, i) {
                      final g = _groups[i];
                      return _GroupRow(
                        group: g,
                        onOpen: () => _openGroup(g),
                        onSettings: () => _openGroupAdminSettings(me, g),
                      );
                    },
                  ),
                const SliverToBoxAdapter(child: PlaintextNote(community: false)),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A group row: name and member count, with a 48dp settings button.
class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, required this.onOpen, required this.onSettings});
  final GroupEntry group;
  final VoidCallback onOpen;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final count = group.members.length;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
      child: DarkTrustCard(
        onTap: onOpen,
        padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DarkTrust.minTapTarget),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(group.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: comNameStyle),
                    Text(comT(context, '$count members', '$count أعضاء'), style: comMetaStyle),
                  ],
                ),
              ),
              ComIconButton(
                tooltip: comT(context, 'Group Settings & Roles', 'إعدادات المجموعة والأدوار'),
                icon: Icons.admin_panel_settings_outlined,
                onPressed: onSettings,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
