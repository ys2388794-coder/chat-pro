import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/user_avatar.dart';
import '../chats/chat_screen.dart';

/// Mega-Communities (up to 5,000 members) backed by Supabase
/// `communities` + `community_members` + `community_channels`,
/// with an Announcements channel and join/request flows.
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
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Mega-Community (Up to 5,000)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Community Name')),
          const SizedBox(height: 10),
          TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Community Topic / Rules')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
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
                  {'community_id': comId, 'name': '📢 Announcements', 'kind': 'announcement'},
                  {'community_id': comId, 'name': '💬 General Discussion', 'kind': 'discussion'},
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
            child: const Text('Create'),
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
        await supabaseService.client.from('community_members').insert({
          'community_id': comId,
          'user_id': me.uid,
          'role': 'member',
        });
        final count = (com['member_count'] as int? ?? 1) + 1;
        await supabaseService.client
            .from('communities')
            .update({'member_count': count}).eq('id', comId);
      }
    } catch (_) {
      // Opening channels still works for public communities.
    }
    if (mounted) _openCommunityChannels(me, com);
  }

  Future<void> _openCommunityChannels(LocalAccount me, Map<String, dynamic> com) async {
    final comId = com['id'] as String;
    List<Map<String, dynamic>> channels = [];
    try {
      final rows = await supabaseService.client
          .from('community_channels')
          .select()
          .eq('community_id', comId)
          .order('created_at');
      channels = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
    } catch (_) {}
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${com['name']} · Sub-Channels',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ListView.builder(
              shrinkWrap: true,
              itemCount: channels.length,
              itemBuilder: (_, idx) {
                final ch = channels[idx];
                return ListTile(
                  leading: Icon(ch['kind'] == 'announcement' ? Icons.campaign_rounded : Icons.tag_rounded),
                  title: Text(ch['name'] as String? ?? ''),
                  subtitle: Text(ch['kind'] == 'announcement' ? 'Admins broadcast only' : 'Open member chat'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => ChatScreen(
                        conversationId: 'com_${comId}_${ch['id']}',
                        title: '${com['name']} · ${ch['name']}',
                        avatar: '🌐',
                        kind: 'community',
                      ),
                    ));
                  },
                );
              },
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<LocalAccount?>(
      future: _account,
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const Center(child: CircularProgressIndicator());
        final createAction = IconButton(
          tooltip: 'Create Community',
          icon: const Icon(Icons.add_business_rounded),
          onPressed: () => _createCommunityDialog(me),
        );
        return Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(title: const Text('Mega-Communities'), actions: [createAction]),
          body: Column(
            children: [
              if (widget.embedded)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10, top: 4),
                    child: createAction,
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _communities.isEmpty
                        ? const CommunitiesEmptyState()
                        : ListView.separated(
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
                                onTap: () => _joinCommunity(me, d),
                                child: Row(children: [
                                  UserAvatar(
                                    avatar: avatar,
                                    radius: 24,
                                    backgroundColor: theme.colorScheme.secondaryContainer,
                                    emojiSize: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(d['name'] as String? ?? 'Community',
                                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                      Text('$count / 5,000 members · ${d['description'] ?? ''}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                    ]),
                                  ),
                                  const Icon(Icons.chevron_right_rounded),
                                ]),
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

/// Empty state for the Mega-Communities list: centred, with a horizontal inset
/// so the copy does not run to the left edge of a narrow screen.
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
