import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';
import '../social/notes_widget.dart';
import 'profile_model.dart';

/// Rich User Profile Screen (supports viewing/editing own profile or viewing a peer's profile).
/// Features:
///  - Hovering `ProfileNoteAvatar` Thought Bubble at the top
///  - 3D/Illustrated Avatar selector
///  - Current Mood badge & Bio
///  - Private Custom Contact Nickname (for peers)
///  - 9-Platform Social & Media Links Hub (Instagram, Facebook, WhatsApp, TikTok, YouTube, YT Music, Spotify, Netflix, Lark Player)
///  - Interactive Favorites Showcase (Artists, Songs with Spotify/YouTube launch, Books, Authors)
///  - Granular Privacy Controls
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.peerUid});

  /// Null = current active user's own profile; non-null = viewing another user's profile.
  final String? peerUid;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  static const _illustratedAvatars = [
    '🦊', '🐼', '🐯', '🦄', '🦉', '🐧', '🦁', '🐨',
    '🤖', '👾', '🧑‍🚀', '🧙', '🧛', '🥷', '🦸', '🧜‍♀️',
  ];

  static const _moodEmojis = ['✨', '🎧', '🚀', '☕', '📚', '🎮', '🌙', '🔥', '💻', '🌿'];

  bool _loading = true;
  bool _saving = false;
  LocalAccount? _me;
  Contact? _peerContact;
  String _displayName = '';
  String _username = '';
  String _avatar = '🦊';
  RichProfileModel _profile = const RichProfileModel();

  bool get _isOwnProfile => widget.peerUid == null || widget.peerUid == _me?.uid;

  IconData _platformIcon(String key) => switch (key) {
        'instagram' => Icons.camera_alt_rounded,
        'facebook' => Icons.groups_rounded,
        'whatsapp' => Icons.chat_rounded,
        'tiktok' => Icons.music_note_rounded,
        'youtube' => Icons.smart_display_rounded,
        'youtube_music' => Icons.library_music_rounded,
        'spotify' => Icons.graphic_eq_rounded,
        'netflix' => Icons.movie_rounded,
        'lark_player' => Icons.play_circle_rounded,
        _ => Icons.link_rounded,
      };

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final db = ref.read(appDatabaseProvider);
    final active = await db.accountsDao.getActiveAccount();
    if (active == null) return;
    _me = active;

    if (_isOwnProfile) {
      _displayName = active.displayName;
      _username = active.username;
      _avatar = active.avatar;

      final cachedJson = await db.settingsDao.getString('rich_profile_${active.uid}');
      if (cachedJson != null) {
        _profile = RichProfileModel.fromJsonString(cachedJson);
      }

      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(active.uid)
            .collection('profile')
            .doc('details')
            .get();
        if (doc.exists && doc.data() != null) {
          _profile = RichProfileModel.fromJson(doc.data()!);
          await db.settingsDao.setString('rich_profile_${active.uid}', _profile.toJsonString());
        }
      } catch (_) {}
    } else {
      final peerUid = widget.peerUid!;
      _peerContact = await db.contactsDao.getContact(active.uid, peerUid);
      _displayName = _peerContact?.displayName ?? 'User';
      _username = _peerContact?.username ?? 'user';
      _avatar = _peerContact?.avatar ?? '🦊';
      if (_peerContact != null) {
        _profile = RichProfileModel.fromJsonString(_peerContact!.profileJson);
      }

      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(peerUid)
            .collection('profile')
            .doc('details')
            .get();
        if (doc.exists && doc.data() != null) {
          _profile = RichProfileModel.fromJson(doc.data()!);
          if (_peerContact != null) {
            await db.contactsDao.upsertContact(
              ContactsCompanion(
                ownerUid: Value(active.uid),
                peerUid: Value(peerUid),
                username: Value(_peerContact!.username),
                displayName: Value(_peerContact!.displayName),
                avatar: Value(_peerContact!.avatar),
                identityKey: Value(_peerContact!.identityKey),
                profileJson: Value(_profile.toJsonString()),
              ),
            );
          }
        }
      } catch (_) {}
    }

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openUrl(String raw, String fallbackPrefix) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final uri = trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? Uri.parse(trimmed)
        : Uri.parse('$fallbackPrefix${Uri.encodeComponent(trimmed)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openEditProfileSheet() async {
    final me = _me;
    if (me == null) return;

    final nameCtrl = TextEditingController(text: _displayName);
    final bioCtrl = TextEditingController(text: _profile.bio);
    final moodTextCtrl = TextEditingController(text: _profile.moodText);
    final artistsCtrl = TextEditingController(text: _profile.favoriteArtists.join(', '));
    final booksCtrl = TextEditingController(text: _profile.favoriteBooks.join(', '));
    final authorsCtrl = TextEditingController(text: _profile.favoriteAuthors.join(', '));

    final linkControllers = {
      for (final spec in RichProfileModel.supportedPlatforms)
        spec.key: TextEditingController(text: _profile.socialLinks[spec.key] ?? ''),
    };

    final songs = List<FavoriteSong>.from(_profile.favoriteSongs);
    var selectedAvatar = _avatar;
    var selectedMoodEmoji = _profile.moodEmoji;
    var privDetails = _profile.privacyDetails;
    var privLinks = _profile.privacyLinks;
    var privFavorites = _profile.privacyFavorites;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.9,
          maxChildSize: 0.95,
          builder: (_, scrollCtrl) => Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: ListView(
              controller: scrollCtrl,
              children: [
                Row(
                  children: [
                    Text('Edit Rich Profile', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const Spacer(),
                    FilledButton(
                      onPressed: _saving
                          ? null
                          : () async {
                              setState(() => _saving = true);
                              final updatedLinks = <String, String>{};
                              for (final entry in linkControllers.entries) {
                                if (entry.value.text.trim().isNotEmpty) {
                                  updatedLinks[entry.key] = entry.value.text.trim();
                                }
                              }

                              List<String> splitCsv(String raw) => raw
                                  .split(',')
                                  .map((e) => e.trim())
                                  .where((e) => e.isNotEmpty)
                                  .toList();

                              final updatedProfile = RichProfileModel(
                                bio: bioCtrl.text.trim(),
                                moodEmoji: selectedMoodEmoji,
                                moodText: moodTextCtrl.text.trim(),
                                socialLinks: updatedLinks,
                                favoriteArtists: splitCsv(artistsCtrl.text),
                                favoriteSongs: songs,
                                favoriteBooks: splitCsv(booksCtrl.text),
                                favoriteAuthors: splitCsv(authorsCtrl.text),
                                privacyDetails: privDetails,
                                privacyLinks: privLinks,
                                privacyFavorites: privFavorites,
                              );

                              final db = ref.read(appDatabaseProvider);
                              await db.settingsDao.setString('rich_profile_${me.uid}', updatedProfile.toJsonString());
                              await db.accountsDao.upsertAndActivate(
                                LocalAccountsCompanion(
                                  uid: Value(me.uid),
                                  email: Value(me.email),
                                  username: Value(me.username),
                                  displayName: Value(nameCtrl.text.trim().isEmpty ? me.displayName : nameCtrl.text.trim()),
                                  avatar: Value(selectedAvatar),
                                  publicKey: Value(me.publicKey),
                                ),
                              );

                              final fs = FirebaseFirestore.instance;
                              await fs.collection('users').doc(me.uid).update({
                                'displayName': nameCtrl.text.trim().isEmpty ? me.displayName : nameCtrl.text.trim(),
                                'avatar': selectedAvatar,
                              });
                              await fs
                                  .collection('users')
                                  .doc(me.uid)
                                  .collection('profile')
                                  .doc('details')
                                  .set(updatedProfile.toJson());

                              setState(() {
                                _displayName = nameCtrl.text.trim().isEmpty ? me.displayName : nameCtrl.text.trim();
                                _avatar = selectedAvatar;
                                _profile = updatedProfile;
                                _saving = false;
                              });
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                      child: const Text('Save Profile'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('3D / Illustrated Avatar', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _illustratedAvatars.map((av) {
                    final active = av == selectedAvatar;
                    return GestureDetector(
                      onTap: () => setSheetState(() => selectedAvatar = av),
                      child: Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? Theme.of(ctx).colorScheme.primaryContainer
                              : Theme.of(ctx).colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(12),
                          border: active ? Border.all(color: Theme.of(ctx).colorScheme.primary, width: 2) : null,
                        ),
                        child: Text(av, style: const TextStyle(fontSize: 24)),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Display Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bioCtrl,
                  maxLines: 2,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Bio'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    DropdownButton<String>(
                      value: selectedMoodEmoji,
                      items: _moodEmojis
                          .map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 22))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => selectedMoodEmoji = v);
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: moodTextCtrl,
                        decoration: const InputDecoration(labelText: 'Current Mood (e.g. Coding late)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Social & Media Links Hub (9 Platforms)', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final spec in RichProfileModel.supportedPlatforms) ...[
                  TextField(
                    controller: linkControllers[spec.key],
                    decoration: InputDecoration(
                      labelText: spec.label,
                      hintText: spec.placeholder,
                      prefixIcon: Icon(_platformIcon(spec.key)),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 14),
                const Text('Interactive Favorites Showcase', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(
                  controller: artistsCtrl,
                  decoration: const InputDecoration(labelText: 'Favorite Artists (comma separated)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: booksCtrl,
                  decoration: const InputDecoration(labelText: 'Favorite Books (comma separated)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: authorsCtrl,
                  decoration: const InputDecoration(labelText: 'Favorite Authors (comma separated)'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('Favorite Songs (Spotify / YouTube)', style: TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Song'),
                      onPressed: () async {
                        final tCtrl = TextEditingController();
                        final aCtrl = TextEditingController();
                        final uCtrl = TextEditingController();
                        await showDialog<void>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Add Favorite Song'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextField(controller: tCtrl, decoration: const InputDecoration(labelText: 'Song Title')),
                                const SizedBox(height: 8),
                                TextField(controller: aCtrl, decoration: const InputDecoration(labelText: 'Artist')),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: uCtrl,
                                  decoration: const InputDecoration(labelText: 'Spotify or YouTube URL (optional)'),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.of(dCtx).pop(), child: const Text('Cancel')),
                              FilledButton(
                                onPressed: () {
                                  if (tCtrl.text.trim().isNotEmpty) {
                                    setSheetState(() {
                                      songs.add(
                                        FavoriteSong(
                                          title: tCtrl.text.trim(),
                                          artist: aCtrl.text.trim(),
                                          spotifyUrl: uCtrl.text.contains('spotify') ? uCtrl.text.trim() : '',
                                          youtubeUrl: !uCtrl.text.contains('spotify') ? uCtrl.text.trim() : '',
                                        ),
                                      );
                                    });
                                  }
                                  Navigator.of(dCtx).pop();
                                },
                                child: const Text('Add'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                for (var idx = 0; idx < songs.length; idx++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.music_note_rounded),
                    title: Text(songs[idx].title),
                    subtitle: Text(songs[idx].artist),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      onPressed: () => setSheetState(() => songs.removeAt(idx)),
                    ),
                  ),
                const SizedBox(height: 16),
                const Text('Granular Privacy Controls', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _privacyDropdown('Bio & Mood Visibility', privDetails, (v) => setSheetState(() => privDetails = v)),
                const SizedBox(height: 8),
                _privacyDropdown('Social Links Hub Visibility', privLinks, (v) => setSheetState(() => privLinks = v)),
                const SizedBox(height: 8),
                _privacyDropdown('Favorites Showcase Visibility', privFavorites, (v) => setSheetState(() => privFavorites = v)),
              ],
            ),
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    bioCtrl.dispose();
    moodTextCtrl.dispose();
    artistsCtrl.dispose();
    booksCtrl.dispose();
    authorsCtrl.dispose();
    for (final c in linkControllers.values) {
      c.dispose();
    }
  }

  Widget _privacyDropdown(String label, String current, ValueChanged<String> onChanged) {
    return DropdownButtonFormField<String>(
      value: current,
      decoration: InputDecoration(labelText: label),
      items: const [
        DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
        DropdownMenuItem(value: 'contacts', child: Text('Mutual Contacts Only')),
        DropdownMenuItem(value: 'nobody', child: Text('Only Me (Private)')),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final theme = Theme.of(context);
    final activeLinks = RichProfileModel.supportedPlatforms
        .where((spec) => (_profile.socialLinks[spec.key] ?? '').trim().isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isOwnProfile ? 'My Profile' : '@$_username'),
        actions: [
          if (_isOwnProfile)
            IconButton(
              tooltip: 'Edit Profile',
              icon: const Icon(Icons.edit_rounded),
              onPressed: _openEditProfileSheet,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          // Header Card with Hovering Instagram-Style Note Thought Bubble
          FlatSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                if (_isOwnProfile && _me != null)
                  ProfileNoteAvatar(me: _me!)
                else
                  CircleAvatar(
                    radius: 42,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text(_avatar, style: const TextStyle(fontSize: 40)),
                  ),
                const SizedBox(height: 10),
                Text(
                  _peerContact?.privateNickname ?? _displayName,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  '@$_username',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary),
                ),
                if (_profile.moodText.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Chip(
                    avatar: Text(_profile.moodEmoji),
                    label: Text(_profile.moodText),
                  ),
                ],
                if (_profile.bio.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _profile.bio,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                if (!_isOwnProfile && _me != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text('Private Nickname'),
                        onPressed: () async {
                          final ctrl = TextEditingController(text: _peerContact?.privateNickname ?? '');
                          await showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Private Custom Nickname'),
                              content: TextField(
                                controller: ctrl,
                                decoration: const InputDecoration(hintText: 'Only visible to you'),
                              ),
                              actions: [
                                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                                FilledButton(
                                  onPressed: () async {
                                    await ref
                                        .read(appDatabaseProvider)
                                        .contactsDao
                                        .setNickname(_me!.uid, widget.peerUid!, ctrl.text);
                                    await _loadProfile();
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                  },
                                  child: const Text('Save'),
                                ),
                              ],
                            ),
                          );
                          ctrl.dispose();
                        },
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        selected: _peerContact?.isCloseFriend ?? false,
                        avatar: const Icon(Icons.stars_rounded, size: 16),
                        label: const Text('Close Friend'),
                        onSelected: (val) async {
                          await ref
                              .read(appDatabaseProvider)
                              .contactsDao
                              .setCloseFriend(_me!.uid, widget.peerUid!, val);
                          await _loadProfile();
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // 9-Platform Social & Media Links Hub
          if (activeLinks.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Social & Media Links Hub', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            FlatSurfaceCard(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: activeLinks.map((spec) {
                  final rawVal = _profile.socialLinks[spec.key]!;
                  return ActionChip(
                    avatar: Icon(_platformIcon(spec.key), size: 18),
                    label: Text(spec.label),
                    onPressed: () => _openUrl(rawVal, spec.prefixUrl),
                  );
                }).toList(),
              ),
            ),
          ],

          // Interactive Favorites Showcase
          if (_profile.favoriteSongs.isNotEmpty ||
              _profile.favoriteArtists.isNotEmpty ||
              _profile.favoriteBooks.isNotEmpty ||
              _profile.favoriteAuthors.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Favorites Showcase', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (_profile.favoriteSongs.isNotEmpty)
              FlatSurfaceCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('🎵 Favorite Tracks', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    for (final song in _profile.favoriteSongs)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.play_circle_fill_rounded),
                        title: Text(song.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(song.artist),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'Play on Spotify',
                              icon: const Icon(Icons.graphic_eq_rounded, size: 20),
                              onPressed: () => _openUrl(
                                song.spotifyUrl.isNotEmpty ? song.spotifyUrl : '${song.title} ${song.artist}',
                                'https://open.spotify.com/search/',
                              ),
                            ),
                            IconButton(
                              tooltip: 'Play on YouTube Music',
                              icon: const Icon(Icons.ondemand_video_rounded, size: 20),
                              onPressed: () => _openUrl(
                                song.youtubeUrl.isNotEmpty ? song.youtubeUrl : '${song.title} ${song.artist}',
                                'https://music.youtube.com/search?q=',
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (_profile.favoriteArtists.isNotEmpty) ...[
              const SizedBox(height: 8),
              _favoritesChipCard('🎤 Artists', _profile.favoriteArtists),
            ],
            if (_profile.favoriteBooks.isNotEmpty) ...[
              const SizedBox(height: 8),
              _favoritesChipCard('📚 Books', _profile.favoriteBooks),
            ],
            if (_profile.favoriteAuthors.isNotEmpty) ...[
              const SizedBox(height: 8),
              _favoritesChipCard('✍️ Authors', _profile.favoriteAuthors),
            ],
          ],
        ],
      ),
    );
  }

  Widget _favoritesChipCard(String title, List<String> items) {
    return FlatSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: items.map((item) => Chip(label: Text(item))).toList(),
          ),
        ],
      ),
    );
  }
}
