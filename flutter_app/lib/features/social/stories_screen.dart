import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/widgets/avatar_ref.dart';
import '../../core/widgets/user_avatar.dart';
import '../../core/widgets/one_time_tip.dart';
import '../../core/storage/supabase_storage_service.dart';
import '../../core/supabase/supabase_service.dart';
import 'story_viewer.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/widgets/editorial_states.dart';

/// 24-hour Status / Stories with Close Friends audience filter, Likes, Replies, and Save to Gallery.
class StoriesScreen extends ConsumerStatefulWidget {
  const StoriesScreen({super.key});

  @override
  ConsumerState<StoriesScreen> createState() => _StoriesScreenState();
}

class _StoriesScreenState extends ConsumerState<StoriesScreen> {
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
    String bgHex = '#080A0E';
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
                children: ['#080A0E', '#12161D', '#00D1A9'].map((hex) {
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
                  await supabaseService.client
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
        // Store the object path, not the public URL, so the row keeps
        // working when the bucket is private.
        'media_key': mediaObjectPath(url) ?? url,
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
        // Store the object path, not the public URL, so the row keeps
        // working when the bucket is private.
        'media_key': mediaObjectPath(url) ?? url,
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

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const EditorialRowSkeleton(rows: 5);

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
                tooltip: 'Video Story',
                icon: const Icon(Icons.videocam_outlined),
                onPressed: () => _createVideoStory(me),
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
                    onTap: () => openStoryViewer(context, ref, me, s),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            UserAvatar(avatar: storyAvatarOf(s, me), radius: 12),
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
                              const Icon(Icons.stars_rounded, size: 16, color: DarkTrust.accent),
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
