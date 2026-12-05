import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../../core/db/app_database.dart';
import '../../core/widgets/one_time_tip.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../chats/chat_service.dart';

/// 24-hour Status / Stories with Close Friends audience filter, Likes, Replies, and Save to Gallery.
class StoriesScreen extends ConsumerStatefulWidget {
  const StoriesScreen({super.key, this.embedded = false});

  /// True when a parent screen already supplies the title and navigation (the
  /// Communities hub tab). Drops this screen's app bar and keeps only the
  /// three create actions, so the header does not stack under the hub's app bar.
  final bool embedded;

  @override
  ConsumerState<StoriesScreen> createState() => _StoriesScreenState();
}

class _StoriesScreenState extends ConsumerState<StoriesScreen> {
  /// Created once, in initState. A future built in build() is a new object on
  /// every frame, which resets its FutureBuilder to waiting every frame, and a
  /// stream built in build() cancels and restarts its query on every frame.
  late Future<LocalAccount?> _account;
  late Stream<List<LocalStory>> _stories;

  @override
  void initState() {
    super.initState();
    final db = ref.read(appDatabaseProvider);
    _account = db.accountsDao.getActiveAccount();
    _stories = db.socialDao.watchActiveStories();
  }

  static const _fontStyles = {
    'default': TextStyle(fontWeight: FontWeight.w700),
    'serif': TextStyle(fontFamily: 'serif', fontWeight: FontWeight.w600),
    'bold': TextStyle(fontWeight: FontWeight.w900, letterSpacing: 0.5),
    'mono': TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600),
  };

  Future<void> _pickAudienceContacts(
    BuildContext ctx,
    List<Contact> contacts,
    Set<String> selected,
    void Function(void Function()) setDialogState,
  ) async {
    await showModalBottomSheet<void>(
      context: ctx,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Choose contacts', style: TextStyle(fontWeight: FontWeight.w700))),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in contacts)
                      CheckboxListTile(
                        value: selected.contains(c.peerUid),
                        title: Text(c.privateNickname ?? c.displayName),
                        subtitle: Text('@${c.username}'),
                        onChanged: (checked) {
                          setSheetState(() {
                            if (checked == true) {
                              selected.add(c.peerUid);
                            } else {
                              selected.remove(c.peerUid);
                            }
                          });
                          setDialogState(() {});
                        },
                      ),
                    if (contacts.isEmpty)
                      const ListTile(title: Text('No contacts yet')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createTextStory(LocalAccount me) async {
    final ctrl = TextEditingController();
    String audience = 'contacts'; // contacts | except | only
    final audienceUids = <String>{};
    String fontStyleKey = 'default';
    String bgHex = '#5B4BDB';
    final contacts = await ref.read(appDatabaseProvider).contactsDao.watchContacts(me.uid).first;
    if (!mounted) return;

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
              const OneTimeTip(
                tipKey: 'tip_stories_privacy',
                icon: Icons.privacy_tip_rounded,
                message: 'Control exactly who sees this Status with the privacy audiences below.',
              ),
              const SizedBox(height: 8),
              // WhatsApp Status privacy: My Contacts / Contacts Except / Only Share With
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'contacts', label: Text('My Contacts')),
                  ButtonSegment(value: 'except', label: Text('Except…')),
                  ButtonSegment(value: 'only', label: Text('Only With…')),
                ],
                selected: {audience},
                onSelectionChanged: (s) async {
                  setDialogState(() => audience = s.first);
                  if (s.first != 'contacts') {
                    await _pickAudienceContacts(ctx, contacts, audienceUids, setDialogState);
                  }
                },
              ),
              if (audience != 'contacts')
                TextButton.icon(
                  onPressed: () => _pickAudienceContacts(ctx, contacts, audienceUids, setDialogState),
                  icon: const Icon(Icons.people_outline_rounded, size: 16),
                  label: Text(audienceUids.isEmpty
                      ? 'Choose contacts'
                      : '${audienceUids.length} selected'),
                ),
              const SizedBox(height: 6),
              // Font styles for text statuses
              Wrap(
                spacing: 8,
                children: _fontStyles.keys.map((key) {
                  return ChoiceChip(
                    label: Text(key, style: _fontStyles[key]),
                    selected: fontStyleKey == key,
                    onSelected: (_) => setDialogState(() => fontStyleKey = key),
                  );
                }).toList(),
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
                        'audience_uids': audienceUids.toList(),
                        'font_style': fontStyleKey,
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

    // Upload to Supabase Storage and publish the story row (best-effort).
    try {
      final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
            file: saved,
            folder: 'stories/${me.uid}',
            contentType: 'image/jpeg',
          );
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('stories').insert({
        'author_id': me.uid,
        'media_type': 'image',
        'text': '',
        'media_key': url,
        'audience': 'contacts',
        'expires_at': expires.toUtc().toIso8601String(),
      });
    } catch (_) {}

    await ref.read(appDatabaseProvider).socialDao.upsertStory(
          LocalStoriesCompanion(
            id: Value(id),
            authorUid: Value(me.uid),
            authorName: Value(me.displayName),
            authorAvatar: Value(me.avatar),
            mediaType: const Value('image'),
            localMediaPath: Value(saved.path),
            audience: const Value('contacts'),
            createdAt: Value(now),
            expiresAt: Value(expires),
          ),
        );
  }

  Future<void> _createVideoStory(LocalAccount me) async {
    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (picked == null) return;

    final docs = await getApplicationDocumentsDirectory();
    final storyDir = Directory(p.join(docs.path, 'stories'));
    if (!await storyDir.exists()) await storyDir.create(recursive: true);

    final id = const Uuid().v4();
    final saved = await File(picked.path).copy(p.join(storyDir.path, '$id.mp4'));
    final now = DateTime.now();
    final expires = now.add(const Duration(hours: 24));

    try {
      final url = await ref.read(supabaseStorageServiceProvider).uploadFile(
            file: saved,
            folder: 'stories/${me.uid}',
            contentType: 'video/mp4',
          );
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('stories').insert({
        'author_id': me.uid,
        'media_type': 'video',
        'text': '',
        'media_key': url,
        'audience': 'contacts',
        'expires_at': expires.toUtc().toIso8601String(),
      });
    } catch (_) {}

    await ref.read(appDatabaseProvider).socialDao.upsertStory(
          LocalStoriesCompanion(
            id: Value(id),
            authorUid: Value(me.uid),
            authorName: Value(me.displayName),
            authorAvatar: Value(me.avatar),
            mediaType: const Value('video'),
            localMediaPath: Value(saved.path),
            audience: const Value('contacts'),
            createdAt: Value(now),
            expiresAt: Value(expires),
          ),
        );
  }

  Future<void> _recordStoryView(LocalAccount me, LocalStory story) async {
    if (story.authorUid == me.uid) return;
    try {
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('story_views').upsert({
        'story_id': story.id,
        'user_id': me.uid,
      });
    } catch (_) {}
  }

  Future<List<String>> _fetchStoryViewers(LocalStory story) async {
    try {
      await supabaseService.ensureInitialized();
      final rows = await supabaseService.client
          .from('story_views')
          .select('user_id')
          .eq('story_id', story.id);
      final ids = (rows as List).map((r) => (r as Map)['user_id'] as String).toList();
      final db = ref.read(appDatabaseProvider);
      final me = await db.accountsDao.getActiveAccount();
      final names = <String>[];
      for (final id in ids) {
        final contact = me == null ? null : await db.contactsDao.getContact(me.uid, id);
        names.add(contact?.privateNickname ?? contact?.displayName ?? '@user');
      }
      return names;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _openStoryViewer(LocalAccount me, LocalStory story) async {
    unawaited(_recordStoryView(me, story));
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
              if (story.authorUid == me.uid)
                IconButton(
                  tooltip: 'Viewers',
                  icon: const Icon(Icons.visibility_outlined),
                  onPressed: () async {
                    final viewers = await _fetchStoryViewers(story);
                    if (!ctx.mounted) return;
                    await showModalBottomSheet<void>(
                      context: ctx,
                      builder: (sheetCtx) => SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Viewed by ${viewers.length}',
                                  style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              if (viewers.isEmpty) const Text('No views yet'),
                              for (final name in viewers)
                                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(name)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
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
                  child: story.mediaType == 'video' && story.localMediaPath != null
                      ? _VideoStoryPlayer(path: story.localMediaPath!)
                      : story.mediaType == 'image' && story.localMediaPath != null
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
                            hintText: 'Reply to this story...',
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
    final theme = Theme.of(context);

    return FutureBuilder<LocalAccount?>(
      future: _account,
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const Center(child: CircularProgressIndicator());

        final storyActions = <Widget>[
          IconButton(
            tooltip: 'Photo Story',
            icon: const Icon(Icons.add_a_photo_outlined),
            onPressed: () => _createPhotoStory(me),
          ),
          IconButton(
            tooltip: 'Video Story',
            icon: const Icon(Icons.videocam_outlined),
            onPressed: () => _createVideoStory(me),
          ),
          IconButton(
            tooltip: 'Text Status',
            icon: const Icon(Icons.edit_note_rounded),
            onPressed: () => _createTextStory(me),
          ),
        ];
        return Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(title: const Text('Status & Stories'), actions: storyActions),
          body: Column(
            children: [
              if (widget.embedded)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10, top: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: storyActions),
                  ),
                ),
              Expanded(
                child: StreamBuilder<List<LocalStory>>(
                  stream: _stories,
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
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Minimal looping video story player (local file).
class _VideoStoryPlayer extends StatefulWidget {
  const _VideoStoryPlayer({required this.path});
  final String path;

  @override
  State<_VideoStoryPlayer> createState() => _VideoStoryPlayerState();
}

class _VideoStoryPlayerState extends State<_VideoStoryPlayer> {
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    final controller = VideoPlayerController.file(File(widget.path));
    _controller = controller;
    controller.initialize().then((_) {
      if (!mounted) return;
      controller
        ..setLooping(true)
        ..play();
      setState(() {});
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return AspectRatio(
      aspectRatio: controller.value.aspectRatio,
      child: VideoPlayer(controller),
    );
  }
}
