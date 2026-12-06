import 'dart:async';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/widgets/user_avatar.dart';
import '../../core/theme/dark_trust.dart';
import '../chats/chat_service.dart';

/// The avatar to draw for a story's author.
///
/// A story row carries the avatar its author had when it was posted, so the
/// signed-in user's own row kept showing the emoji, or the photo before the
/// last one, after they set a new profile photo. The live account value is the
/// truth for the signed-in user; a peer's row keeps what their app sent.
String storyAvatarOf(LocalStory story, LocalAccount me) =>
    story.authorUid == me.uid && me.avatar.trim().isNotEmpty
        ? me.avatar
        : story.authorAvatar;

/// The one 24h-status viewer.
///
/// Extracted from the Status page so the Groups tab can open the same viewer
/// from its status strip: one implementation, one set of privacy rules, one
/// place where a view is recorded.

  Future<void> recordStoryView(WidgetRef ref, LocalAccount me, LocalStory story) async {
    if (story.authorUid == me.uid) return;
    try {
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('story_views').upsert({
        'story_id': story.id,
        'user_id': me.uid,
      });
    } catch (_) {}
  }

  Future<List<String>> fetchStoryViewers(WidgetRef ref, LocalStory story) async {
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

  Future<void> openStoryViewer(
  BuildContext context,
  WidgetRef ref,
  LocalAccount me,
  LocalStory story,
) async {
    unawaited(recordStoryView(ref, me, story));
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
                UserAvatar(avatar: storyAvatarOf(story, me), radius: 16),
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
                    final viewers = await fetchStoryViewers(ref, story);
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
                      ? StoryVideoPlayer(path: story.localMediaPath!)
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
                          color: story.likedByMe ? DarkTrust.accent : DarkTrust.text,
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

/// Minimal looping video story player (local file).
class StoryVideoPlayer extends StatefulWidget {
  const StoryVideoPlayer({super.key, required this.path});
  final String path;

  @override
  State<StoryVideoPlayer> createState() => _StoryVideoPlayerState();
}

class _StoryVideoPlayerState extends State<StoryVideoPlayer> {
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
