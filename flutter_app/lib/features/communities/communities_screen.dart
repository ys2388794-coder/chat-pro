import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/editorial_states.dart';
import '../../core/widgets/user_avatar.dart';
import '../chats/chat_screen.dart';

/// Mega-Communities (up to 5,000 members) backed by Supabase
/// `communities` + `community_members` + `community_channels`,
/// with an Announcements channel and join/request flows.
class CommunitiesScreen extends ConsumerStatefulWidget {
  const CommunitiesScreen({super.key}) : _preview = null;

  /// Renders one state without the database or Supabase. Used by the render
  /// test only, so the loading and failure shapes can be looked at.
  @visibleForTesting
  const CommunitiesScreen.preview({
    super.key,
    bool loading = false,
    bool failed = false,
  }) : _preview = (loading: loading, failed: failed);

  final ({bool loading, bool failed})? _preview;

  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends ConsumerState<CommunitiesScreen> {
  List<Map<String, dynamic>> _communities = [];
  bool _loading = true;
  Object? _error;

  /// Arabic first, English for an English device, like the rest of the app.
  String _t(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  @override
  void initState() {
    super.initState();
    final preview = widget._preview;
    if (preview != null) {
      _loading = preview.loading;
      if (preview.failed) _error = StateError('preview');
      return;
    }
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
          _communities = (rows as List)
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList();
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      // A failed load is not an empty list: saying "no communities yet" over a
      // request that never answered sends the person looking for the wrong
      // thing. The screen shows the failure and a retry instead.
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e;
        });
      }
    }
  }

  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _load();
  }

  Future<void> _createCommunityDialog(LocalAccount me) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          _t(
            'Create Mega-Community (Up to 5,000)',
            'إنشاء مجتمع كبير (حتى 5,000 عضو)',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: _t('Community Name', 'اسم المجتمع'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: InputDecoration(
                labelText: _t(
                  'Community Topic / Rules',
                  'موضوع المجتمع / قواعده',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(_t('Cancel', 'إلغاء')),
          ),
          FilledButton(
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
                  {
                    'community_id': comId,
                    'name': '📢 Announcements',
                    'kind': 'announcement',
                  },
                  {
                    'community_id': comId,
                    'name': '💬 General Discussion',
                    'kind': 'discussion',
                  },
                ]);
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
            child: Text(_t('Create', 'إنشاء')),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _joinCommunity(LocalAccount me, Map<String, dynamic> com) async {
    final comId = com['id'] as String;
    try {
      await supabaseService.ensureInitialized();
      final existing = await supabaseService.client
          .from('community_members')
          .select('user_id')
          .eq('community_id', comId)
          .eq('user_id', me.uid)
          .maybeSingle();
      if (existing == null) {
        // Server-side: adds the membership and recounts members (a client
        // may not write another user's community row under RLS).
        await supabaseService.client.rpc(
          'join_community',
          params: {'p_community_id': comId},
        );
      }
    } catch (_) {
      // Opening channels still works for public communities.
    }
    if (mounted) _openCommunityChannels(me, com);
  }

  Future<void> _openCommunityChannels(
    LocalAccount me,
    Map<String, dynamic> com,
  ) async {
    final comId = com['id'] as String;
    List<Map<String, dynamic>> channels = [];
    try {
      final rows = await supabaseService.client
          .from('community_channels')
          .select()
          .eq('community_id', comId)
          .order('created_at');
      channels = (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
    } catch (_) {}
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${com['name']} · Sub-Channels',
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              ListView.builder(
                shrinkWrap: true,
                itemCount: channels.length,
                itemBuilder: (_, idx) {
                  final ch = channels[idx];
                  return ListTile(
                    leading: Icon(
                      ch['kind'] == 'announcement'
                          ? Icons.campaign_rounded
                          : Icons.tag_rounded,
                    ),
                    title: Text(ch['name'] as String? ?? ''),
                    subtitle: Text(
                      ch['kind'] == 'announcement'
                          ? _t('Admins broadcast only', 'المشرفون فقط ينشرون')
                          : _t('Open member chat', 'محادثة مفتوحة للأعضاء'),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChatScreen(
                            conversationId: 'com_${comId}_${ch['id']}',
                            title: '${com['name']} · ${ch['name']}',
                            avatar: '🌐',
                            kind: 'community',
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget._preview != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_t('Mega-Communities', 'المجتمعات الكبيرة')),
        ),
        body: _body(null),
      );
    }
    final db = ref.watch(appDatabaseProvider);
    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) {
          // The list's own loading shape, not a spinner in the middle.
          return const Scaffold(body: EditorialRowSkeleton(rows: 6));
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(_t('Mega-Communities', 'المجتمعات الكبيرة')),
            actions: [
              IconButton(
                tooltip: _t('Create Community', 'إنشاء مجتمع'),
                icon: const Icon(Icons.add_business_rounded),
                onPressed: () => _createCommunityDialog(me),
              ),
            ],
          ),
          body: _body(me),
        );
      },
    );
  }

  Widget _body(LocalAccount? me) {
    final theme = Theme.of(context);
    if (_loading) return const EditorialRowSkeleton(rows: 6);
    if (_error != null) {
      // Arabic first, like the rest of the app: the screen around this state is
      // still English-only, but the failure a person actually reads is not.
      final ar = Localizations.localeOf(context).languageCode == 'ar';
      return EditorialStateView(
        phase: EditorialPhase.failure,
        headline: ar ? 'تعذّر تحميل المجتمعات' : "Couldn't load communities",
        failureHeadline: ar
            ? 'تعذّر تحميل المجتمعات'
            : "Couldn't load communities",
        body: ar
            ? 'اتأكد من اتصالك بالإنترنت وجرّب تاني.'
            : 'Check your connection and try again.',
        failureBody: ar
            ? 'اتأكد من اتصالك بالإنترنت وجرّب تاني.'
            : 'Check your connection and try again.',
        actionLabel: ar ? 'حاول مرة أخرى' : 'Try again',
        onAction: _retry,
        populated: const SizedBox.shrink(),
      );
    }
    if (_communities.isEmpty) return const CommunitiesEmptyState();
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _communities.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final d = _communities[i];
        final count = d['member_count'] as int? ?? 1;
        final avatar = (d['avatar_url'] as String?)?.isNotEmpty == true
            ? d['avatar_url'] as String
            : '🌐';
        return FlatSurfaceCard(
          // A preview has no account: the row is drawn, not tappable.
          onTap: me == null ? null : () => _joinCommunity(me, d),
          child: Row(
            children: [
              UserAvatar(
                avatar: avatar,
                radius: 24,
                backgroundColor: theme.colorScheme.secondaryContainer,
                emojiSize: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d['name'] as String? ?? _t('Community', 'مجتمع'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '$count / 5,000 members · ${d['description'] ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        );
      },
    );
  }
}

/// Nothing to list yet. Kept as its own widget because the render test pumps it
/// on its own, and because the icon-and-copy shape is this screen's own.
class CommunitiesEmptyState extends StatelessWidget {
  const CommunitiesEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.hub_outlined,
              size: 54,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              ar
                  ? 'لا مجتمعات كبيرة بعد. أنشئ واحدًا حتى 5,000 عضو!'
                  : 'No Mega-Communities yet. Create one up to 5,000 members!',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
