import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/user_avatar.dart';
import '../social/groups/groups_screen.dart';
import 'community_detail_screen.dart';

const double _kTouch = 48;

/// In-code bilingual strings, the app's pattern until ARB lands.
String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

TextStyle _nameStyle(EditorialTokens t) => TextStyle(
      fontSize: EditorialTokens.nameSize,
      fontWeight: FontWeight.w500,
      letterSpacing: EditorialTokens.nameTracking,
      color: t.ink,
    );

TextStyle _metaStyle(EditorialTokens t) =>
    TextStyle(fontSize: EditorialTokens.previewSize, fontWeight: FontWeight.w400, color: t.inkFaint);

TextStyle _datelineStyle(EditorialTokens t) => TextStyle(
      fontSize: EditorialTokens.datelineSize,
      fontWeight: FontWeight.w500,
      letterSpacing: EditorialTokens.datelineTracking,
      color: t.inkFaint,
    );

Color _rule(EditorialTokens t) => t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity);

/// Communities (up to 5,000 members) backed by Supabase `communities` +
/// `community_members` + `community_channels`.
///
/// The list is the container index: opening a community shows the groups
/// inside it. There is no separate Groups tab any more - standalone groups
/// (conversations with no community) still live in the chat list, and the
/// group admin screen is reachable from the "Your groups" row below.
class CommunitiesScreen extends ConsumerStatefulWidget {
  const CommunitiesScreen({super.key, this.embedded = false});

  /// True when a parent screen already supplies the title and navigation (the
  /// Communities hub tab). Drops this screen's app bar and keeps only the
  /// create action, so the header does not stack under the hub's app bar.
  final bool embedded;

  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends ConsumerState<CommunitiesScreen> {
  List<Map<String, dynamic>> _communities = [];
  bool _loading = true;

  /// Read once, in initState. A future created in build() is a new object on
  /// every frame, which resets its FutureBuilder to waiting every frame.
  late Future<LocalAccount?> _account;

  @override
  void initState() {
    super.initState();
    _account = ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
    _load();
  }

  Future<void> _load() async {
    try {
      await supabaseService.ensureInitialized();
      final rows = await supabaseService.client
          .from('communities')
          .select()
          .order('created_at', ascending: false)
          .limit(30);
      if (mounted) {
        setState(() {
          _communities = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createCommunityDialog(LocalAccount me) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final t = EditorialTokens.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t(ctx, 'New community', 'مجتمع جديد')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nameCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: _t(ctx, 'Community name', 'اسم المجتمع')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: descCtrl,
            decoration: InputDecoration(labelText: _t(ctx, 'Topic or rules', 'الموضوع أو القواعد')),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(_t(ctx, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: t.ink,
              foregroundColor: t.paper,
              shape: const RoundedRectangleBorder(),
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              try {
                await supabaseService.ensureInitialized();
                final created = await supabaseService.client
                    .from('communities')
                    .insert({
                      'name': name,
                      'description': descCtrl.text.trim(),
                      'avatar_url': '🌐',
                      'owner_id': me.uid,
                      'member_count': 1,
                      'max_members': 5000,
                    })
                    .select('id')
                    .single();
                final comId = created['id'] as String;
                await supabaseService.client.from('community_members').insert({
                  'community_id': comId,
                  'user_id': me.uid,
                  'role': 'owner',
                });
                await supabaseService.client.from('community_channels').insert([
                  {'community_id': comId, 'name': 'Announcements', 'kind': 'announcement'},
                  {'community_id': comId, 'name': 'General', 'kind': 'discussion'},
                ]);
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
            child: Text(_t(ctx, 'Create', 'إنشاء')),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  /// Opening a community shows its groups; joining happens on that page, so a
  /// tap never mutates membership by itself.
  void _openCommunity(Map<String, dynamic> community) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CommunityDetailScreen(community: community),
    ));
  }

  void _openYourGroups() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const GroupsScreen(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return FutureBuilder<LocalAccount?>(
      future: _account,
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const Center(child: CircularProgressIndicator());
        final createAction = IconButton(
          tooltip: _t(context, 'New community', 'مجتمع جديد'),
          constraints: const BoxConstraints(minWidth: _kTouch, minHeight: _kTouch),
          icon: Icon(Icons.add_circle_outline, color: t.ink),
          onPressed: () => _createCommunityDialog(me),
        );
        return Scaffold(
          backgroundColor: t.paper,
          appBar: widget.embedded ? null : AppBar(title: const Text('Communities')),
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
                        child: createAction,
                      ),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          EditorialTokens.rowPaddingH, 16, 20, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_t(context, 'COMMUNITIES', 'المجتمعات'),
                                    style: _datelineStyle(t)),
                                const SizedBox(height: 6),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    _t(context, 'Communities', 'المجتمعات'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: EditorialTokens.titleSize,
                                      fontWeight: FontWeight.w300,
                                      letterSpacing: EditorialTokens.titleTracking,
                                      height: 1.1,
                                      color: t.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          createAction,
                        ],
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Divider(
                    height: EditorialTokens.dividerThickness,
                    thickness: EditorialTokens.dividerThickness,
                    indent: EditorialTokens.rowPaddingH,
                    endIndent: EditorialTokens.rowPaddingH,
                    color: _rule(t),
                  ),
                ),
                if (_loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (_communities.isEmpty)
                  SliverToBoxAdapter(child: SizedBox(height: 320, child: const CommunitiesEmptyState()))
                else
                  SliverList.builder(
                    itemCount: _communities.length,
                    itemBuilder: (_, i) => _communityRow(context, t, _communities[i]),
                  ),
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      Divider(
                        height: EditorialTokens.dividerThickness,
                        thickness: EditorialTokens.dividerThickness,
                        indent: EditorialTokens.rowPaddingH,
                        endIndent: EditorialTokens.rowPaddingH,
                        color: _rule(t),
                      ),
                      InkWell(
                        onTap: _openYourGroups,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                              EditorialTokens.rowPaddingH, 16, EditorialTokens.rowPaddingH / 2, 16),
                          child: Row(
                            children: [
                              Icon(Icons.group_outlined, size: 20, color: t.ink),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_t(context, 'Your groups', 'مجموعاتك'), style: _nameStyle(t)),
                                    const SizedBox(height: 2),
                                    Text(
                                      _t(context, 'Groups that are not in a community',
                                          'المجموعات التي ليست داخل مجتمع'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _metaStyle(t),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_outlined, color: t.inkFaint),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: EditorialTokens.listBottomPadding),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _communityRow(BuildContext context, EditorialTokens t, Map<String, dynamic> community) {
    final count = community['member_count'] as int? ?? 1;
    final avatar = (community['avatar_url'] as String?)?.isNotEmpty == true
        ? community['avatar_url'] as String
        : '🌐';
    final description = (community['description'] as String? ?? '').trim();
    return Column(
      children: [
        InkWell(
          onTap: () => _openCommunity(community),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH, 14, EditorialTokens.rowPaddingH / 2, 14),
            child: Row(
              children: [
                UserAvatar(
                  avatar: avatar,
                  radius: 22,
                  backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                  emojiSize: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        community['name'] as String? ?? 'Community',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _nameStyle(t),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        description.isEmpty
                            ? _t(context, '$count / 5,000 members', '$count / 5,000 عضو')
                            : '$count / 5,000 · $description',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _metaStyle(t),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_outlined, color: t.inkFaint),
              ],
            ),
          ),
        ),
        Divider(
          height: EditorialTokens.dividerThickness,
          thickness: EditorialTokens.dividerThickness,
          indent: EditorialTokens.rowPaddingH,
          endIndent: EditorialTokens.rowPaddingH,
          color: _rule(t),
        ),
      ],
    );
  }
}

/// Empty state for the Communities list: centred, with a horizontal inset so
/// the copy does not run to the left edge of a narrow screen.
class CommunitiesEmptyState extends StatelessWidget {
  const CommunitiesEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hub_outlined, size: 54, color: theme.colorScheme.outline),
            const SizedBox(height: 10),
            const Text(
              'No Mega-Communities yet. Create one up to 5,000 members!',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
