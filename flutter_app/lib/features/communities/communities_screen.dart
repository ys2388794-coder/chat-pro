import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/design/dark_trust_components.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/widgets/user_avatar.dart';
import '../social/groups/groups_screen.dart';
import 'communities_repository.dart';
import 'communities_widgets.dart';
import 'community_detail_screen.dart';

/// Communities (up to 5,000 members) backed by `communities` +
/// `community_members` + `community_channels`.
///
/// The list is the container index: opening a community shows the groups
/// inside it. Standalone groups (conversations with no community) still live
/// in the chat list; the group admin screen is reachable from "Your groups".
class CommunitiesScreen extends ConsumerStatefulWidget {
  const CommunitiesScreen({
    super.key,
    this.embedded = false,
    this.repository = const SupabaseCommunitiesRepository(),
  });

  /// True when a parent screen already supplies the title and navigation (the
  /// Communities hub tab). Drops this screen's app bar and keeps only the
  /// create action, so the header does not stack under the hub's app bar.
  final bool embedded;

  /// Data source. Tests pass a fake; the app uses Supabase.
  final CommunitiesRepository repository;

  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends ConsumerState<CommunitiesScreen> {
  List<Map<String, dynamic>> _communities = [];
  bool _loading = true;
  bool _failed = false;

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
    if (mounted) setState(() => _failed = false);
    try {
      final rows = await widget.repository.listCommunities();
      if (mounted) {
        setState(() {
          _communities = rows;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _createCommunityDialog(LocalAccount me) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    await showComDialog(
      context,
      title: comT(context, 'New community', 'مجتمع جديد'),
      confirmLabel: comT(context, 'Create', 'إنشاء'),
      fields: [
        TextField(
          controller: nameCtrl,
          autofocus: true,
          style: const TextStyle(color: DarkTrust.text),
          textCapitalization: TextCapitalization.sentences,
          decoration: comField(comT(context, 'Community name', 'اسم المجتمع')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: descCtrl,
          style: const TextStyle(color: DarkTrust.text),
          decoration: comField(comT(context, 'Topic or rules', 'الموضوع أو القواعد')),
        ),
      ],
      onConfirm: (ctx) async {
        final name = nameCtrl.text.trim();
        if (name.isEmpty) return;
        try {
          await widget.repository.createCommunity(
            name: name,
            description: descCtrl.text.trim(),
            ownerId: me.uid,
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
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  /// Opening a community shows its groups; joining happens on that page, so a
  /// tap never mutates membership by itself.
  void _openCommunity(Map<String, dynamic> community) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CommunityDetailScreen(community: community, repository: widget.repository),
    ));
  }

  void _openYourGroups() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const GroupsScreen(),
    ));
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
        final createAction = ComIconButton(
          tooltip: comT(context, 'New community', 'مجتمع جديد'),
          icon: Icons.add_circle_outline,
          onPressed: () => _createCommunityDialog(me),
        );
        return Scaffold(
          backgroundColor: DarkTrust.canvas,
          appBar: widget.embedded
              ? null
              : AppBar(
                  backgroundColor: DarkTrust.canvas,
                  foregroundColor: DarkTrust.text,
                  surfaceTintColor: Colors.transparent,
                  title: const Text('Communities'),
                ),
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
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 10, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(comT(context, 'COMMUNITIES', 'المجتمعات'),
                                    style: comLabelStyle),
                                const SizedBox(height: 6),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    comT(context, 'Communities', 'المجتمعات'),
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
                          createAction,
                        ],
                      ),
                    ),
                  ),
                if (_loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: DarkTrustProgressRing()),
                    ),
                  )
                else if (_failed)
                  SliverToBoxAdapter(child: ComLoadError(onRetry: _load))
                else if (_communities.isEmpty)
                  const SliverToBoxAdapter(child: SizedBox(height: 360, child: CommunitiesEmptyState()))
                else
                  SliverList.builder(
                    itemCount: _communities.length,
                    itemBuilder: (_, i) => _communityRow(context, _communities[i]),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ComRow(
                      leading: const Icon(Icons.group_outlined, size: 22, color: DarkTrust.accent),
                      title: comT(context, 'Your groups', 'مجموعاتك'),
                      subtitle: comT(context, 'Groups that are not in a community',
                          'المجموعات التي ليست داخل مجتمع'),
                      onTap: _openYourGroups,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _communityRow(BuildContext context, Map<String, dynamic> community) {
    final count = community['member_count'] as int? ?? 1;
    final avatar = (community['avatar_url'] as String?)?.isNotEmpty == true
        ? community['avatar_url'] as String
        : '🌐';
    final description = (community['description'] as String? ?? '').trim();
    return ComRow(
      leading: UserAvatar(
        avatar: avatar,
        radius: 22,
        backgroundColor: DarkTrust.canvas,
        emojiSize: 20,
      ),
      title: community['name'] as String? ?? 'Community',
      subtitle: description.isEmpty
          ? comT(context, '$count / 5,000 members', '$count / 5,000 عضو')
          : '$count / 5,000 · $description',
      subtitleMaxLines: 2,
      onTap: () => _openCommunity(community),
    );
  }
}

/// Empty state for the Communities list: centred, with a horizontal inset so
/// the copy does not run to the left edge of a narrow screen.
class CommunitiesEmptyState extends StatelessWidget {
  const CommunitiesEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DarkTrustOrbitalEmpty(size: 180, icon: Icons.hub_outlined),
            SizedBox(height: 10),
            Text(
              'No Mega-Communities yet. Create one up to 5,000 members!',
              textAlign: TextAlign.center,
              style: TextStyle(color: DarkTrust.textSecondary, fontSize: 14, height: 20 / 14),
            ),
          ],
        ),
      ),
    );
  }
}
