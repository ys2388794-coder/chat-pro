import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../chats/chat_screen.dart';

const double _kTouch = 48;

/// In-code bilingual strings, the app's pattern until ARB lands.
String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

TextStyle _metaStyle(EditorialTokens t) =>
    TextStyle(fontSize: EditorialTokens.previewSize, fontWeight: FontWeight.w400, color: t.inkFaint);

TextStyle _datelineStyle(EditorialTokens t) => TextStyle(
      fontSize: EditorialTokens.datelineSize,
      fontWeight: FontWeight.w500,
      letterSpacing: EditorialTokens.datelineTracking,
      color: t.inkFaint,
    );

Color _rule(EditorialTokens t) => t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity);

/// One community, WhatsApp-community style: the community is the container and
/// its groups live inside it. Backed by `community_channels`, which already
/// holds any number of rows per community, so this is a screen change only.
///
/// A channel still opens the chat on the synthetic id `com_<community>_<channel>`
/// it has always used, so existing channel history is not orphaned.
class CommunityDetailScreen extends ConsumerStatefulWidget {
  const CommunityDetailScreen({super.key, required this.community});

  /// The `communities` row this page was opened from.
  final Map<String, dynamic> community;

  @override
  ConsumerState<CommunityDetailScreen> createState() => _CommunityDetailScreenState();
}

class _CommunityDetailScreenState extends ConsumerState<CommunityDetailScreen> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;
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
    try {
      await supabaseService.ensureInitialized();
      final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
      final rows = await supabaseService.client
          .from('community_channels')
          .select()
          .eq('community_id', _communityId)
          .order('created_at');
      var joined = false;
      if (me != null) {
        final mine = await supabaseService.client
            .from('community_members')
            .select('user_id')
            .eq('community_id', _communityId)
            .eq('user_id', me.uid)
            .maybeSingle();
        joined = mine != null;
      }
      if (!mounted) return;
      setState(() {
        _groups = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
        _joined = joined;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    try {
      await supabaseService.ensureInitialized();
      final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
      if (me == null) return;
      final existing = await supabaseService.client
          .from('community_members')
          .select('user_id')
          .eq('community_id', _communityId)
          .eq('user_id', me.uid)
          .maybeSingle();
      if (existing == null) {
        await supabaseService.client.from('community_members').insert({
          'community_id': _communityId,
          'user_id': me.uid,
          'role': 'member',
        });
        final count = (widget.community['member_count'] as int? ?? 1) + 1;
        await supabaseService.client
            .from('communities')
            .update({'member_count': count}).eq('id', _communityId);
      }
      if (mounted) setState(() => _joined = true);
    } catch (_) {
      // Reading the groups still works for public communities.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createGroup() async {
    final nameCtrl = TextEditingController();
    final t = EditorialTokens.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t(ctx, 'New group in $_name', 'مجموعة جديدة في $_name')),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: _t(ctx, 'Group name', 'اسم المجموعة')),
        ),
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
                await supabaseService.client.from('community_channels').insert({
                  'community_id': _communityId,
                  'name': name,
                  'kind': 'discussion',
                });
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
            child: Text(_t(ctx, 'Create', 'إنشاء')),
          ),
        ],
      ),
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
    final t = EditorialTokens.of(context);
    final count = widget.community['member_count'] as int? ?? 1;
    final description = (widget.community['description'] as String? ?? '').trim();

    return Scaffold(
      backgroundColor: t.paper,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                    EditorialTokens.rowPaddingH - 12, 4, EditorialTokens.rowPaddingH - 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: _t(context, 'Back', 'رجوع'),
                      constraints: const BoxConstraints(minWidth: _kTouch, minHeight: _kTouch),
                      icon: Icon(Icons.arrow_back_outlined, color: t.ink),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: _t(context, 'New group', 'مجموعة جديدة'),
                      constraints: const BoxConstraints(minWidth: _kTouch, minHeight: _kTouch),
                      icon: Icon(Icons.group_add_outlined, color: t.ink),
                      onPressed: _createGroup,
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                    EditorialTokens.rowPaddingH, 0, EditorialTokens.rowPaddingH, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        _name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w300,
                          letterSpacing: -0.8,
                          height: 1.1,
                          color: t.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _t(context, '$count / 5,000 members', '$count / 5,000 عضو'),
                      style: _datelineStyle(t),
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(description, style: _metaStyle(t)),
                    ],
                    if (!_joined) ...[
                      const SizedBox(height: 16),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.ink,
                          foregroundColor: t.paper,
                          minimumSize: const Size(_kTouch, _kTouch),
                          shape: const RoundedRectangleBorder(),
                        ),
                        onPressed: _busy ? null : _join,
                        child: Text(_t(context, 'Join community', 'انضم إلى المجتمع')),
                      ),
                    ],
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
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                    EditorialTokens.rowPaddingH, 18, EditorialTokens.rowPaddingH, 8),
                child: Text(_t(context, 'GROUPS', 'المجموعات'), style: _datelineStyle(t)),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (_groups.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                      EditorialTokens.rowPaddingH, 8, EditorialTokens.rowPaddingH, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _t(context, 'No groups yet', 'لا مجموعات بعد'),
                        style: TextStyle(
                          fontSize: EditorialTokens.nameSize,
                          fontWeight: FontWeight.w500,
                          letterSpacing: EditorialTokens.nameTracking,
                          color: t.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _t(context, 'Groups you add to this community live here.',
                            'المجموعات التي تضيفها إلى هذا المجتمع تظهر هنا.'),
                        style: _metaStyle(t),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: t.accent,
                          minimumSize: const Size(_kTouch, _kTouch),
                        ),
                        onPressed: _createGroup,
                        child: Text(_t(context, 'Create the first group', 'أنشئ أول مجموعة')),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: _groups.length,
                itemBuilder: (_, i) => _groupRow(context, t, _groups[i]),
              ),
            const SliverToBoxAdapter(
              child: SizedBox(height: EditorialTokens.listBottomPadding),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupRow(BuildContext context, EditorialTokens t, Map<String, dynamic> group) {
    final isAnnouncement = (group['kind'] as String? ?? 'discussion') == 'announcement';
    final subtitle = isAnnouncement
        ? _t(context, 'Announcements · admins post', 'إعلانات · النشر للمشرفين')
        : _t(context, 'Group · open to members', 'مجموعة · مفتوحة للأعضاء');
    return Column(
      children: [
        InkWell(
          onTap: () => _openGroup(group),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH, 14, EditorialTokens.rowPaddingH / 2, 14),
            child: Row(
              children: [
                Icon(
                  isAnnouncement ? Icons.campaign_outlined : Icons.tag_outlined,
                  size: 20,
                  color: t.ink,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group['name'] as String? ?? 'Group',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: EditorialTokens.nameSize,
                          fontWeight: FontWeight.w500,
                          letterSpacing: EditorialTokens.nameTracking,
                          color: t.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _metaStyle(t)),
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
