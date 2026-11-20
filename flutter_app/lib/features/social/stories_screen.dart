import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../chats/chat_service.dart';

/// 24-hour Status / Stories with Close Friends audience filter, Likes, E2EE Replies, and Save to Gallery.
class StoriesScreen extends ConsumerStatefulWidget {
  const StoriesScreen({super.key});

  @override
  ConsumerState<StoriesScreen> createState() => _StoriesScreenState();
}

class _StoriesScreenState extends ConsumerState<StoriesScreen> {
  Future<void> _createTextStory(LocalAccount me) async {
    final ctrl = TextEditingController();
    String audience = 'all';
    String bgHex = '#5B4BDB';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('New 24h Status'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                maxLines: 3,
                maxLength: 220,
                decoration: const InputDecoration(hintText: 'Write your status update...'),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All Contacts')),
                  ButtonSegment(value: 'close', label: Text('Close Friends')),
                ],
                selected: {audience},
                onSelectionChanged: (s) => setDialogState(() => audience = s.first),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: ['#5B4BDB', '#00A884', '#E53935', '#1E2433'].map((hex) {
                  return ChoiceChip(
                    label: Text(hex),
                    selected: bgHex == hex,
                    onSelected: (_) => setDialogState(() => bgHex = hex),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (ctrl.text.trim().isEmpty) return;
                final db = ref.read(appDatabaseProvider);
                final closeList = audience == 'close'
                    ? await db.contactsDao.getCloseFriendUids(me.uid)
                    : <String>[];
                final id = const Uuid().v4();
                final now = DateTime.now();
                final expires = now.add(const Duration(hours: 24));

                // Publish to Supabase (server assigns the canonical id).
                try {
                  await supabaseService.ensureInitialized();
                  final created = await supabaseService.client
                      .from('stories')
                      .insert({
                        'author_id': me.uid,
                        'media_type': 'text',
                        'text': ctrl.text.trim(),
                        'bg_hex': bgHex,
                        'audience': audience,
                        'expires_at': expires.toUtc().toIso8601String(),
                      })
                      .select('id')
                      .single();
                } catch (_) {
                  // Local story still shows; remote sync is best-effort.
                }

                await db.socialDao.upsertStory(
                  LocalStoriesCompanion(
                    id: Value(id),
                    authorUid: Value(me.uid),
                    authorName: Value(me.displayName),
                    authorAvatar: Value(me.avatar),
                    mediaType: const Value('text'),
                    textContent: Value(ctrl.text.trim()),
                    bgColorHex: Value(bgHex),
                    audience: Value(audience),
                    createdAt: Value(now),
                    expiresAt: Value(expires),
                  ),
                );

                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Post Status'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _createPhotoStory(LocalAccount me) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;

    final docs = await getApplicationDocumentsDirectory();
    final storyDir = Directory(p.join(docs.path, 'stories'));
    if (!await storyDir.exists()) await storyDir.create(recursive: true);

    final id = const Uuid().v4();
    final saved = await File(picked.path).copy(p.join(storyDir.path, '$id.jpg'));
    final now = DateTime.now();
    final expires = now.add(const Duration(hours: 24));

    await ref.read(appDatabaseProvider).socialDao.upsertStory(
          LocalStoriesCompanion(
            id: Value(id),
            authorUid: Value(me.uid),
            authorName: Value(me.displayName),
            authorAvatar: Value(me.avatar),
            mediaType: const Value('image'),
            localMediaPath: Value(saved.path),
            audience: const Value('all'),
            createdAt: Value(now),
            expiresAt: Value(expires),
          ),
        );
  }

  Future<void> _openStoryViewer(LocalAccount me, LocalStory story) async {
    final replyCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Row(
              children: [
                Text(story.authorAvatar, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Text(story.authorName),
              ],
            ),
            actions: [
              if (story.localMediaPath != null && File(story.localMediaPath!).existsSync())
                IconButton(
                  tooltip: 'Save to Gallery',
                  icon: const Icon(Icons.download_rounded),
                  onPressed: () async {
                    await Gal.putImage(story.localMediaPath!);
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Saved to device gallery!')),
                      );
                    }
                  },
                ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Center(
                  child: story.mediaType == 'image' && story.localMediaPath != null
                      ? Image.file(File(story.localMediaPath!), fit: BoxFit.contain)
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            story.textContent,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700),
                          ),
                        ),
                ),
              ),
              if (story.authorUid != me.uid)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          story.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          color: story.likedByMe ? Colors.red : Colors.white,
                        ),
                        onPressed: () async {
                          await ref.read(appDatabaseProvider).socialDao.toggleStoryLike(story.id, !story.likedByMe);
                          try {
                            await supabaseService.ensureInitialized();
                            await supabaseService.client.from('story_reactions').upsert({
                              'story_id': story.id,
                              'user_id': me.uid,
                              'liked': !story.likedByMe,
                            });
                          } catch (_) {
                            // Remote reaction sync is best-effort.
                          }
                        },
                      ),
                      Expanded(
                        child: TextField(
                          controller: replyCtrl,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            hintText: 'Reply privately (E2EE)...',
                            hintStyle: TextStyle(color: Colors.white60),
                            fillColor: Colors.white12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        icon: const Icon(Icons.send_rounded),
                        onPressed: () async {
                          if (replyCtrl.text.trim().isEmpty) return;
                          await ref.read(chatServiceProvider).sendTextMessage(
                                myUid: me.uid,
                                myName: me.displayName,
                                peerUid: story.authorUid,
                                body: 'Replied to your Status:\n${replyCtrl.text.trim()}',
                              );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    replyCtrl.dispose();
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
          appBar: AppBar(
            title: const Text('Status & Stories'),
            actions: [
              IconButton(
                tooltip: 'Photo Story',
                icon: const Icon(Icons.add_a_photo_outlined),
                onPressed: () => _createPhotoStory(me),
              ),
              IconButton(
                tooltip: 'Text Status',
                icon: const Icon(Icons.edit_note_rounded),
                onPressed: () => _createTextStory(me),
              ),
            ],
          ),
          body: StreamBuilder<List<LocalStory>>(
            stream: db.socialDao.watchActiveStories(),
            builder: (context, snap) {
              final stories = snap.data ?? [];
              if (stories.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome_motion_outlined, size: 52, color: theme.colorScheme.outline),
                      const SizedBox(height: 10),
                      const Text('No active 24h stories. Tap + above to post one!'),
                    ],
                  ),
                );
              }

              return GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.78,
                ),
                itemCount: stories.length,
                itemBuilder: (_, i) {
                  final s = stories[i];
                  return FlatSurfaceCard(
                    padding: const EdgeInsets.all(12),
                    onTap: () => _openStoryViewer(me, s),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(s.authorAvatar, style: const TextStyle(fontSize: 20)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                s.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ),
                            if (s.audience == 'close')
                              const Icon(Icons.stars_rounded, size: 16, color: AppTheme.secondaryAccent),
                          ],
                        ),
                        const Spacer(),
                        if (s.mediaType == 'image' && s.localMediaPath != null && File(s.localMediaPath!).existsSync())
                          Expanded(
                            flex: 4,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(File(s.localMediaPath!), width: double.infinity, fit: BoxFit.cover),
                            ),
                          )
                        else
                          Text(
                            s.textContent,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                        const Spacer(),
                        Text(
                          'Expires in ${s.expiresAt.difference(DateTime.now()).inHours}h',
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}
