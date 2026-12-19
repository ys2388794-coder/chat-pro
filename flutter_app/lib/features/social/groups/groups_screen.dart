import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/user_friendly_error.dart';
import '../../../core/db/app_database.dart';
import '../../../core/net/fetch_timeout.dart';
import '../../../core/supabase/supabase_service.dart';
import '../../../core/theme/editorial_tokens.dart';
import '../../../core/widgets/editorial_states.dart';
import '../../chats/chat_screen.dart';
import '../../chats/find_friends_screen.dart';
import '../../communities/communities_screen.dart';

class _GroupEntry {
  _GroupEntry(this.row, this.members);
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> members;
  String get id => row['id'] as String? ?? '';
  String get name => row['title'] as String? ?? 'Group';
  String get avatar => (row['avatar_url'] as String?)?.isNotEmpty == true
      ? row['avatar_url'] as String
      : '👥';
}

// Editorial rows: gutters, name, preview and meta sizes all come from
// EditorialTokens. Only the 48dp touch target and field size are local.
const double _kTouch = 48;
const double _kFieldSize = 16;

/// In-code bilingual strings, the app's pattern until ARB lands.
String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

TextStyle _nameStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.nameSize,
  fontWeight: FontWeight.w500,
  letterSpacing: EditorialTokens.nameTracking,
  color: t.ink,
);

TextStyle _metaStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.previewSize,
  fontWeight: FontWeight.w400,
  color: t.inkFaint,
);

TextStyle _datelineStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.datelineSize,
  fontWeight: FontWeight.w500,
  letterSpacing: EditorialTokens.datelineTracking,
  color: t.inkFaint,
);

Color _rule(EditorialTokens t) =>
    t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity);

ButtonStyle _textButton(EditorialTokens t) => TextButton.styleFrom(
  foregroundColor: t.accent,
  minimumSize: const Size(_kTouch, _kTouch),
  textStyle: const TextStyle(
    fontSize: _kFieldSize,
    fontWeight: FontWeight.w500,
  ),
);

InputDecoration _field(EditorialTokens t, String label) {
  final line = UnderlineInputBorder(
    borderSide: BorderSide(
      color: _rule(t),
      width: EditorialTokens.dividerThickness,
    ),
  );
  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(
      fontSize: _kFieldSize,
      fontWeight: FontWeight.w400,
      color: t.inkFaint,
    ),
    filled: false,
    border: line,
    enabledBorder: line,
    focusedBorder: UnderlineInputBorder(
      borderSide: BorderSide(color: t.accent, width: 1),
    ),
    contentPadding: const EdgeInsets.symmetric(vertical: 14),
  );
}

/// One text-only row: name on the left, member count as small caps on the
/// right, hairline underneath. No picture: avatars stay on the list and thread.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.onOpen,
    required this.onSettings,
  });
  final _GroupEntry group;
  final VoidCallback onOpen;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
                EditorialTokens.rowPaddingH / 2,
                EditorialTokens.rowPaddingV,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      group.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _nameStyle(t),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    _t(
                      context,
                      '${group.members.length} members',
                      '${group.members.length} أعضاء',
                    ).toUpperCase(),
                    style: TextStyle(
                      fontSize: EditorialTokens.timeSize,
                      fontWeight: FontWeight.w500,
                      letterSpacing: EditorialTokens.timeTracking,
                      color: t.inkFaint,
                    ),
                  ),
                  IconButton(
                    tooltip: _t(
                      context,
                      'Group Settings & Roles',
                      'إعدادات المجموعة والأدوار',
                    ),
                    constraints: const BoxConstraints(
                      minWidth: _kTouch,
                      minHeight: _kTouch,
                    ),
                    icon: Icon(
                      Icons.admin_panel_settings_outlined,
                      color: t.ink,
                    ),
                    onPressed: onSettings,
                  ),
                ],
              ),
            ),
          ),
        ),
        Divider(
          height: EditorialTokens.dividerThickness,
          thickness: EditorialTokens.dividerThickness,
          indent: EditorialTokens.dividerInset,
          endIndent: EditorialTokens.dividerInset,
          color: _rule(t),
        ),
      ],
    );
  }
}

/// Small-caps section label, same eyebrow style as the header.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        EditorialTokens.rowPaddingH,
        26,
        EditorialTokens.rowPaddingH,
        10,
      ),
      child: Text(text, style: _datelineStyle(t)),
    );
  }
}

/// A navigation row (Communities, Find friends): name, one line of
/// description, hairline underneath. Pushes a real screen via [onTap].
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: _nameStyle(t)),
                        const SizedBox(height: 4),
                        Text(subtitle, style: _metaStyle(t)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: t.inkFaint),
                ],
              ),
            ),
          ),
        ),
        Divider(
          height: EditorialTokens.dividerThickness,
          thickness: EditorialTokens.dividerThickness,
          indent: EditorialTokens.dividerInset,
          endIndent: EditorialTokens.dividerInset,
          color: _rule(t),
        ),
      ],
    );
  }
}

/// Groups (up to 256 members) backed by Supabase `conversations` +
/// `conversation_members`, with Admin roles and group settings.
class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({
    super.key,
    this.embedded = false,
    this.statusStrip,
    this.showDiscover,
  }) : previewLoading = false;

  /// Renders the loading shape without the database or Supabase. Used by the
  /// render test only.
  @visibleForTesting
  const GroupsScreen.preview({super.key})
    : embedded = false,
      statusStrip = null,
      showDiscover = false,
      previewLoading = true;

  /// True only for the preview constructor above.
  final bool previewLoading;

  /// True when a parent screen already supplies the title and navigation (the
  /// Communities hub tab). Drops the dateline and 56pt title and keeps only the
  /// new-group action, so the header does not stack under the hub's app bar.
  final bool embedded;

  /// Content pinned under the title, above the group list. The shell passes the
  /// 24h statuses here: Groups is where statuses live now.
  final Widget? statusStrip;

  /// Whether the Discover rows (Communities, Find friends) are shown. Null
  /// follows [embedded]; the shell hides them because it has its own
  /// destinations for both.
  final bool? showDiscover;

  bool get _discoverVisible => showDiscover ?? !embedded;

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
  List<_GroupEntry> _groups = [];
  bool _loading = true;
  Object? _error;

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
      await withFetchTimeout(
        supabaseService.ensureInitialized(),
        label: 'groups',
      );
      final memberships = await withFetchTimeout(
        supabaseService.client
            .from('conversation_members')
            .select('conversation_id')
            .eq('user_id', me.uid),
        label: 'groups',
      );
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
      final convs = await withFetchTimeout(
        supabaseService.client
            .from('conversations')
            .select()
            .inFilter('id', ids)
            .eq('kind', 'group')
            .order('created_at', ascending: false),
        label: 'groups',
      );
      final entries = <_GroupEntry>[];
      for (final row in convs as List) {
        final map = Map<String, dynamic>.from(row as Map);
        final members = await withFetchTimeout(
          supabaseService.client
              .from('conversation_members')
              .select('user_id, role')
              .eq('conversation_id', map['id']),
          label: 'groups',
        );
        entries.add(
          _GroupEntry(
            map,
            (members as List)
                .map((m) => Map<String, dynamic>.from(m as Map))
                .toList(),
          ),
        );
      }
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

  /// Pull-to-refresh: re-runs the same fetch the screen started with. Rows
  /// already on screen stay while it runs, so a failed refresh never blanks a
  /// list the person can still use.
  Future<void> _refresh() async {
    if (mounted) setState(() => _error = null);
    await _load();
  }

  /// Retry from the failure state: clear the error, show the skeleton, reload.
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
    final t = EditorialTokens.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: t.paper,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: _rule(t),
              width: EditorialTokens.dividerThickness,
            ),
          ),
          title: Text(
            _t(
              context,
              'Create Group (Max 256)',
              'إنشاء مجموعة (حتى 256)',
            ).toUpperCase(),
            style: _datelineStyle(t),
          ),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(fontSize: _kFieldSize, color: t.ink),
                    decoration: _field(
                      t,
                      _t(context, 'Group Name', 'اسم المجموعة'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    style: TextStyle(fontSize: _kFieldSize, color: t.ink),
                    decoration: _field(t, _t(context, 'Description', 'الوصف')),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _t(
                        context,
                        'Select Members',
                        'اختر الأعضاء',
                      ).toUpperCase(),
                      style: _datelineStyle(t),
                    ),
                  ),
                  for (final c in contacts)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: t.accent,
                      checkColor: t.paper,
                      side: BorderSide(color: t.inkFaint),
                      value: selectedMemberUids.contains(c.peerUid),
                      title: Text(
                        c.privateNickname ?? c.displayName,
                        style: _nameStyle(t),
                      ),
                      subtitle: Text('@${c.username}', style: _metaStyle(t)),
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
            TextButton(
              style: _textButton(t),
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(_t(context, 'Cancel', 'إلغاء')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.paper,
                minimumSize: const Size(_kTouch, _kTouch),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                textStyle: const TextStyle(
                  fontSize: _kFieldSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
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
                  await supabaseService.client
                      .from('conversation_members')
                      .insert([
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
                      SnackBar(
                        content: Text(friendlyErrorMessage(e, isArabic: false)),
                      ),
                    );
                  }
                }
              },
              child: Text(_t(context, 'Create', 'إنشاء')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openGroupAdminSettings(
    LocalAccount me,
    _GroupEntry group,
  ) async {
    final members = group.members;
    final myRole =
        members.where((m) => m['user_id'] == me.uid).firstOrNull?['role']
            as String?;
    final isAdmin = myRole == 'admin' || myRole == 'owner';
    final t = EditorialTokens.of(context);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.paper,
      shape: Border(
        top: BorderSide(
          color: _rule(t),
          width: EditorialTokens.dividerThickness,
        ),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              EditorialTokens.rowPaddingH,
              20,
              EditorialTokens.rowPaddingH,
              16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t(
                    context,
                    'Settings & Roles',
                    'الإعدادات والأدوار',
                  ).toUpperCase(),
                  style: _datelineStyle(t),
                ),
                const SizedBox(height: 6),
                Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: EditorialTokens.nameSize,
                    fontWeight: FontWeight.w500,
                    letterSpacing: EditorialTokens.nameTracking,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 8),
                // Tabs: Members / Media / Settings summary
                DefaultTabController(
                  length: 3,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TabBar(
                        labelColor: t.ink,
                        unselectedLabelColor: t.inkFaint,
                        labelStyle: const TextStyle(
                          fontSize: _kFieldSize,
                          fontWeight: FontWeight.w500,
                        ),
                        unselectedLabelStyle: const TextStyle(
                          fontSize: _kFieldSize,
                          fontWeight: FontWeight.w400,
                        ),
                        indicatorColor: t.accent,
                        indicatorSize: TabBarIndicatorSize.label,
                        dividerColor: _rule(t),
                        dividerHeight: EditorialTokens.dividerThickness,
                        overlayColor: const WidgetStatePropertyAll(
                          Colors.transparent,
                        ),
                        tabs: [
                          Tab(text: _t(context, 'Members', 'الأعضاء')),
                          Tab(text: _t(context, 'Media', 'الوسائط')),
                          Tab(text: _t(context, 'Settings', 'الإعدادات')),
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
                                final mIsAdmin =
                                    mRole == 'admin' || mRole == 'owner';
                                return ListTile(
                                  minTileHeight: _kTouch,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    mUid == me.uid
                                        ? '${me.displayName} (You)'
                                        : mUid,
                                    style: _nameStyle(t),
                                  ),
                                  subtitle: Text(
                                    mIsAdmin
                                        ? _t(context, 'Admin', 'مشرف')
                                        : _t(context, 'Member', 'عضو'),
                                    style: _metaStyle(t),
                                  ),
                                  trailing: isAdmin && mUid != me.uid
                                      ? TextButton(
                                          style: _textButton(t),
                                          onPressed: () async {
                                            try {
                                              await supabaseService.client
                                                  .from('conversation_members')
                                                  .update({
                                                    'role': mIsAdmin
                                                        ? 'member'
                                                        : 'admin',
                                                  })
                                                  .eq(
                                                    'conversation_id',
                                                    group.id,
                                                  )
                                                  .eq('user_id', mUid);
                                              if (ctx.mounted)
                                                Navigator.of(ctx).pop();
                                              _load();
                                            } catch (_) {}
                                          },
                                          child: Text(
                                            mIsAdmin
                                                ? _t(
                                                    context,
                                                    'Demote',
                                                    'إزالة الإشراف',
                                                  )
                                                : _t(
                                                    context,
                                                    'Make Admin',
                                                    'جعله مشرفًا',
                                                  ),
                                          ),
                                        )
                                      : null,
                                );
                              },
                            ),
                            Center(
                              child: Text(
                                _t(
                                  context,
                                  'Shared media appears in the group chat info.',
                                  'تظهر الوسائط المشتركة في معلومات المجموعة.',
                                ),
                                style: _metaStyle(t),
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                  minTileHeight: _kTouch,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.people_outline_rounded,
                                    color: t.ink,
                                  ),
                                  title: Text(
                                    _t(
                                      context,
                                      '${members.length} members',
                                      '${members.length} أعضاء',
                                    ),
                                    style: _nameStyle(t),
                                  ),
                                  subtitle: Text(
                                    _t(
                                      context,
                                      'Groups support up to 256 members',
                                      'تدعم المجموعات حتى 256 عضوًا',
                                    ),
                                    style: _metaStyle(t),
                                  ),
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
    final t = EditorialTokens.of(context);
    if (widget.previewLoading) {
      return Scaffold(
        backgroundColor: t.paper,
        body: const SafeArea(child: EditorialRowSkeleton(rows: 6)),
      );
    }
    final db = ref.watch(appDatabaseProvider);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) {
          // The list's own loading shape, on the list's own paper.
          return Scaffold(
            backgroundColor: t.paper,
            body: const SafeArea(child: EditorialRowSkeleton(rows: 6)),
          );
        }

        return Scaffold(
          backgroundColor: t.paper,
          body: SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: t.accent,
              backgroundColor: t.paper,
              onRefresh: _refresh,
              child: CustomScrollView(
                // Always scrollable so the pull works from the failure and empty
                // states too: a stuck screen recovers by pulling, not by force
                // quitting the app.
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.embedded)
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(
                            end: 10,
                            top: 4,
                          ),
                          child: IconButton(
                            tooltip: _t(context, 'New Group', 'مجموعة جديدة'),
                            constraints: const BoxConstraints(
                              minWidth: _kTouch,
                              minHeight: _kTouch,
                            ),
                            icon: Icon(Icons.group_add_outlined, color: t.ink),
                            onPressed: () => _createGroupDialog(me),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          EditorialTokens.rowPaddingH,
                          16,
                          20,
                          8,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  _t(context, 'Groups', 'المجموعات'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: t.ink,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _t(context, 'New Group', 'مجموعة جديدة'),
                              constraints: const BoxConstraints(
                                minWidth: _kTouch,
                                minHeight: _kTouch,
                              ),
                              icon: Icon(
                                Icons.group_add_outlined,
                                color: t.ink,
                              ),
                              onPressed: () => _createGroupDialog(me),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (widget.statusStrip != null)
                    SliverToBoxAdapter(child: widget.statusStrip!),
                  SliverToBoxAdapter(
                    child: Divider(
                      height: EditorialTokens.dividerThickness,
                      thickness: EditorialTokens.dividerThickness,
                      indent: EditorialTokens.rowPaddingH,
                      endIndent: EditorialTokens.rowPaddingH,
                      color: _rule(t),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget._discoverVisible)
                          _SectionLabel(_t(context, 'DISCOVER', 'اكتشف')),
                        // The hub already has a Communities tab.
                        if (widget._discoverVisible)
                          _EntryRow(
                            title: _t(context, 'Communities', 'المجتمعات'),
                            subtitle: _t(
                              context,
                              'Large communities with channels',
                              'مجتمعات كبيرة بقنوات فرعية',
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const CommunitiesScreen(),
                              ),
                            ),
                          ),
                        if (widget._discoverVisible)
                          _EntryRow(
                            title: _t(context, 'Find friends', 'إضافة أصدقاء'),
                            subtitle: _t(
                              context,
                              'By username, phone or contact',
                              'باسم المستخدم أو الهاتف أو جهات الاتصال',
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const FindFriendsScreen(),
                              ),
                            ),
                          ),
                        _SectionLabel(_t(context, 'YOUR GROUPS', 'مجموعاتك')),
                      ],
                    ),
                  ),
                  if (_loading || _error != null || _groups.isEmpty)
                    SliverToBoxAdapter(
                      child: EditorialStateView(
                        phase: resolveEditorialPhase(
                          loading: _loading,
                          empty: _groups.isEmpty,
                          error: _error,
                        ),
                        headline: _t(
                          context,
                          'No groups yet',
                          'لا مجموعات بعد',
                        ),
                        body: _t(
                          context,
                          'Groups you join will appear here.',
                          'المجموعات التي تنضم إليها ستظهر هنا.',
                        ),
                        failureHeadline: _t(
                          context,
                          "Couldn't load groups",
                          'تعذّر تحميل المجموعات',
                        ),
                        failureBody: _t(
                          context,
                          'Check your connection and try again.',
                          'تحقّق من الاتصال وحاول مرة أخرى.',
                        ),
                        actionLabel: _t(context, 'Retry', 'إعادة المحاولة'),
                        onAction: _retry,
                        // An empty groups list still has the one useful thing on
                        // this screen: making a group.
                        emptyActionLabel: _t(
                          context,
                          'New group',
                          'مجموعة جديدة',
                        ),
                        emptyAction: () => _createGroupDialog(me),
                        populated: const SizedBox.shrink(),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: _groups.length,
                      itemBuilder: (_, i) {
                        final g = _groups[i];
                        return _GroupRow(
                          group: g,
                          onSettings: () => _openGroupAdminSettings(me, g),
                          onOpen: () {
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
                        );
                      },
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: EditorialTokens.listBottomPadding),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
