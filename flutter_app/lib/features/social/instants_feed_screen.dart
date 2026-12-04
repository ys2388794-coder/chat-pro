import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/user_avatar.dart';

/// Posts / "Instants" lightweight social feed backed by Supabase `instants_posts`.
class InstantsFeedScreen extends ConsumerStatefulWidget {
  const InstantsFeedScreen({super.key});

  @override
  ConsumerState<InstantsFeedScreen> createState() => _InstantsFeedScreenState();
}

class _InstantsFeedScreenState extends ConsumerState<InstantsFeedScreen> {
  final _postCtrl = TextEditingController();
  bool _posting = false;
  List<Map<String, dynamic>> _posts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _postCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await supabaseService.ensureInitialized();
      final rows = await supabaseService.client
          .from('instants_posts')
          .select('*, profiles!instants_posts_author_id_fkey(username, display_name, avatar_url)')
          .order('created_at', ascending: false)
          .limit(50);
      if (mounted) {
        setState(() {
          _posts = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
          _loading = false;
        });
      }
    } catch (_) {
      // Fallback: plain select without the profile join.
      try {
        final rows = await supabaseService.client
            .from('instants_posts')
            .select()
            .order('created_at', ascending: false)
            .limit(50);
        if (mounted) {
          setState(() {
            _posts = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
            _loading = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  Future<void> _publishInstant(LocalAccount me) async {
    final text = _postCtrl.text.trim();
    if (text.isEmpty) return;

    setState(() => _posting = true);
    try {
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('instants_posts').insert({
        'author_id': me.uid,
        'text': text,
        'like_count': 0,
      });
      _postCtrl.clear();
      _load();
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<void> _like(Map<String, dynamic> post) async {
    final id = post['id'] as String?;
    if (id == null) return;
    final likes = (post['like_count'] as int? ?? 0) + 1;
    setState(() => post['like_count'] = likes);
    try {
      await supabaseService.client.from('instants_posts').update({'like_count': likes}).eq('id', id);
    } catch (_) {}
  }

  Future<void> _delete(Map<String, dynamic> post) async {
    final id = post['id'] as String?;
    if (id == null) return;
    try {
      await supabaseService.client.from('instants_posts').delete().eq('id', id);
      _load();
    } catch (_) {}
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
          appBar: AppBar(title: const Text('Instants Feed')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FlatSurfaceCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _postCtrl,
                        maxLines: 3,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          hintText: 'Share an Instant update with your network...',
                          border: InputBorder.none,
                          filled: false,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: _posting ? null : () => _publishInstant(me),
                          icon: const Icon(Icons.send_rounded, size: 16),
                          label: const Text('Post Instant'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _posts.isEmpty
                        ? const Center(child: Text('No Instants posted yet.'))
                        : ListView.separated(
                            // Clears the floating glass navigation pill.
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 116),
                            itemCount: _posts.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final d = _posts[i];
                              final profile = d['profiles'] as Map<String, dynamic>?;
                              final isMine = d['author_id'] == me.uid;
                              final ts = DateTime.tryParse(d['created_at'] as String? ?? '')?.toLocal() ??
                                  DateTime.now();
                              final likes = d['like_count'] as int? ?? 0;

                              return FlatSurfaceCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        UserAvatar(
                                          avatar: profile?['avatar_url'] as String? ?? '🦊',
                                          radius: 18,
                                          backgroundColor: theme.colorScheme.surfaceContainerHigh,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                profile?['display_name'] as String? ?? 'User',
                                                style: const TextStyle(fontWeight: FontWeight.w700),
                                              ),
                                              Text(
                                                '@${profile?['username'] ?? 'user'} · ${DateFormat.yMMMd().add_jm().format(ts)}',
                                                style: theme.textTheme.labelSmall?.copyWith(
                                                  color: theme.colorScheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (isMine)
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline_rounded, size: 20),
                                            onPressed: () => _delete(d),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(d['text'] as String? ?? '', style: const TextStyle(fontSize: 15)),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        TextButton.icon(
                                          onPressed: () => _like(d),
                                          icon: const Icon(Icons.favorite_border_rounded, size: 18),
                                          label: Text('$likes'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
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
