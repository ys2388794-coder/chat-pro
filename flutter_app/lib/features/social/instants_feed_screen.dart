import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';

/// Posts / "Instants" lightweight social feed backed by Firestore `/instants`.
class InstantsFeedScreen extends ConsumerStatefulWidget {
  const InstantsFeedScreen({super.key});

  @override
  ConsumerState<InstantsFeedScreen> createState() => _InstantsFeedScreenState();
}

class _InstantsFeedScreenState extends ConsumerState<InstantsFeedScreen> {
  final _postCtrl = TextEditingController();
  bool _posting = false;

  @override
  void dispose() {
    _postCtrl.dispose();
    super.dispose();
  }

  Future<void> _publishInstant(LocalAccount me) async {
    final text = _postCtrl.text.trim();
    if (text.isEmpty) return;

    setState(() => _posting = true);
    try {
      await FirebaseFirestore.instance.collection('instants').add({
        'author': me.uid,
        'authorName': me.displayName,
        'authorUsername': me.username,
        'authorAvatar': me.avatar,
        'text': text,
        'likeCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _postCtrl.clear();
    } finally {
      if (mounted) setState(() => _posting = false);
    }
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
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('instants')
                      .orderBy('createdAt', descending: true)
                      .limit(50)
                      .snapshots(),
                  builder: (context, snap) {
                    final docs = snap.data?.docs ?? [];
                    if (docs.isEmpty) {
                      return const Center(child: Text('No Instants posted yet.'));
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final doc = docs[i];
                        final d = doc.data();
                        final isMine = d['author'] == me.uid;
                        final ts = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
                        final likes = d['likeCount'] as int? ?? 0;

                        return FlatSurfaceCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                                    child: Text(d['authorAvatar'] as String? ?? '🦊'),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          d['authorName'] as String? ?? 'User',
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                        Text(
                                          '@${d['authorUsername'] ?? 'user'} · ${DateFormat.yMMMd().add_jm().format(ts)}',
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
                                      onPressed: () => doc.reference.delete(),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(d['text'] as String? ?? '', style: const TextStyle(fontSize: 15)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => doc.reference.update({'likeCount': FieldValue.increment(1)}),
                                    icon: const Icon(Icons.favorite_border_rounded, size: 18),
                                    label: Text('$likes'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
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
