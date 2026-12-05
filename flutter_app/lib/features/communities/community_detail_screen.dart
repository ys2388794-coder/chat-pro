import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/design/dark_trust_components.dart';
import '../../core/theme/dark_trust.dart';
import '../chats/chat_screen.dart';
import 'communities_repository.dart';
import 'communities_widgets.dart';

/// One community, WhatsApp-community style: the community is the container and
/// its groups (channels) live inside it. Backed by `community_channels`.
///
/// A channel still opens the chat on the synthetic id `com_<community>_<channel>`
/// it has always used, so existing channel history is not orphaned. Those chats
/// are plaintext; this screen never shows a lock or a disappearing-message mark.
class CommunityDetailScreen extends ConsumerStatefulWidget {
  const CommunityDetailScreen({
    super.key,
    required this.community,
    this.repository = const SupabaseCommunitiesRepository(),
  });

  /// The `communities` row this page was opened from.
  final Map<String, dynamic> community;

  /// Data source. Tests pass a fake; the app uses Supabase.
  final CommunitiesRepository repository;

  @override
  ConsumerState<CommunityDetailScreen> createState() => _CommunityDetailScreenState();
}

class _CommunityDetailScreenState extends ConsumerState<CommunityDetailScreen> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;
  bool _failed = false;
  bool _joined = false;
  bool _busy = false;

  String get _communityId => widget.community['id'] as String;
  String get _name => widget.community['name'] as String? ?? 'Community';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _failed = false);
    try {
      final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
      final rows = await widget.repository.listChannels(_communityId);
      final joined = me == null ? false : await widget.repository.isMember(_communityId, me.uid);
      if (!mounted) return;
      setState(() {
        _groups = rows;
        _joined = joined;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    try {
      final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
      if (me == null) return;
      await widget.repository.join(
        communityId: _communityId,
        userId: me.uid,
        newMemberCount: (widget.community['member_count'] as int? ?? 1) + 1,
      );
      if (mounted) setState(() => _joined = true);
    } catch (_) {
      // Reading the groups still works for public communities.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createGroup() async {
    final nameCtrl = TextEditingController();
    await showComDialog(
      context,
      title: comT(context, 'New group in $_name', 'مجموعة جديدة في $_name'),
      confirmLabel: comT(context, 'Create', 'إنشاء'),
      fields: [
        TextField(
          controller: nameCtrl,
          autofocus: true,
          style: const TextStyle(color: DarkTrust.text),
          textCapitalization: TextCapitalization.sentences,
          decoration: comField(comT(context, 'Group name', 'اسم المجموعة')),
        ),
      ],
      onConfirm: (ctx) async {
        final name = nameCtrl.text.trim();
        if (name.isEmpty) return;
        try {
          await widget.repository.createChannel(_communityId, name);
          if (ctx.mounted) Navigator.of(ctx).pop();
          await _load();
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
  }

  void _openGroup(Map<String, dynamic> group) {
    final groupName = group['name'] as String? ?? 'Group';
    final avatar = (widget.community['avatar_url'] as String?)?.isNotEmpty == true
        ? widget.community['avatar_url'] as String
        : '🌐';
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChatScreen(
        conversationId: 'com_${_communityId}_${group['id']}',
        title: '$_name · $groupName',
        avatar: avatar,
        kind: 'community',
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.community['member_count'] as int? ?? 1;
    final description = (widget.community['description'] as String? ?? '').trim();

    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 0),
                child: Row(
                  children: [
                    ComIconButton(
                      tooltip: comT(context, 'Back', 'رجوع'),
                      icon: Icons.arrow_back_outlined,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    ComIconButton(
                      tooltip: comT(context, 'New group', 'مجموعة جديدة'),
                      icon: Icons.group_add_outlined,
                      onPressed: _createGroup,
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        _name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          height: 1.15,
                          color: DarkTrust.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      comT(context, '$count / 5,000 members', '$count / 5,000 عضو'),
                      style: comLabelStyle,
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(description, style: comMetaStyle),
                    ],
                    if (!_joined) ...[
                      const SizedBox(height: 16),
                      ComPrimaryButton(
                        label: comT(context, 'Join community', 'انضم إلى المجتمع'),
                        onPressed: _busy ? null : _join,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
                child: Text(comT(context, 'GROUPS', 'المجموعات'), style: comLabelStyle),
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
            else if (_groups.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: DarkTrustCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(comT(context, 'No groups yet', 'لا مجموعات بعد'), style: comNameStyle),
                        const SizedBox(height: 6),
                        Text(
                          comT(context, 'Groups you add to this community live here.',
                              'المجموعات التي تضيفها إلى هذا المجتمع تظهر هنا.'),
                          style: comMetaStyle,
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: DarkTrust.accent,
                            minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
                          ),
                          onPressed: _createGroup,
                          child: Text(comT(context, 'Create the first group', 'أنشئ أول مجموعة')),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: _groups.length,
                itemBuilder: (_, i) => _groupRow(context, _groups[i]),
              ),
            const SliverToBoxAdapter(child: PlaintextNote()),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
      ),
    );
  }

  Widget _groupRow(BuildContext context, Map<String, dynamic> group) {
    final isAnnouncement = (group['kind'] as String? ?? 'discussion') == 'announcement';
    final subtitle = isAnnouncement
        ? comT(context, 'Announcements · admins post', 'إعلانات · النشر للمشرفين')
        : comT(context, 'Group · open to members', 'مجموعة · مفتوحة للأعضاء');
    return ComRow(
      leading: Icon(
        isAnnouncement ? Icons.campaign_outlined : Icons.tag_outlined,
        size: 22,
        color: DarkTrust.accent,
      ),
      title: group['name'] as String? ?? 'Group',
      subtitle: subtitle,
      onTap: () => _openGroup(group),
    );
  }
}
