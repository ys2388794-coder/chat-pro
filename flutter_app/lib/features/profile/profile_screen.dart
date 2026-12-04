import '../../core/widgets/user_avatar.dart';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/storage/avatar_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../chats/chat_screen.dart';
import '../settings/settings_screen.dart';
import '../social/friend_service.dart';
import '../social/notes_widget.dart';
import '../social/stories_screen.dart';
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
  String _sectionFilter = 'all'; // all | media | about
  String _gridTab = 'posts'; // posts | stories
  FriendStatus? _friendStatus;
  int _mutualFriends = 0;
  String _coverHex = '#3390EC';
  String _work = '';
  String _education = '';
  String _location = '';
  String _phone = '';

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
        await supabaseService.ensureInitialized();
        final row = await supabaseService.client
            .from('profiles')
            .select('details, cover_url')
            .eq('id', active.uid)
            .maybeSingle();
        if (row != null) {
          final details = Map<String, dynamic>.from(row['details'] as Map? ?? {});
          _profile = RichProfileModel.fromJson(details);
          _coverHex = (row['cover_url'] as String?)?.isNotEmpty == true
              ? row['cover_url'] as String
              : _coverHex;
          _work = details['work'] as String? ?? '';
          _education = details['education'] as String? ?? '';
          _location = details['location'] as String? ?? '';
          _phone = details['phone'] as String? ?? '';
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
        final friends = ref.read(friendServiceProvider);
        _friendStatus = await friends.status(active.uid, peerUid);
        final mine = await friends.friendIds(active.uid);
        final theirs = await friends.friendIds(peerUid);
        _mutualFriends = mine.intersection(theirs).length;
      } catch (_) {
        _friendStatus = FriendStatus.none;
      }

      try {
        await supabaseService.ensureInitialized();
        final row = await supabaseService.client
            .from('profiles')
            .select('details, cover_url, display_name, username, avatar_url, bio')
            .eq('id', peerUid)
            .maybeSingle();
        if (row != null) {
          final details = Map<String, dynamic>.from(row['details'] as Map? ?? {});
          _profile = RichProfileModel.fromJson(details);
          _displayName = row['display_name'] as String? ?? _displayName;
          _username = row['username'] as String? ?? _username;
          _avatar = (row['avatar_url'] as String?)?.isNotEmpty == true ? row['avatar_url'] as String : _avatar;
          _coverHex = (row['cover_url'] as String?)?.isNotEmpty == true ? row['cover_url'] as String : _coverHex;
          _work = details['work'] as String? ?? '';
          _education = details['education'] as String? ?? '';
          _location = details['location'] as String? ?? '';
          _phone = details['phone'] as String? ?? '';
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

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  /// Share text for the own profile. The app has no profile deep link (the
  /// only registered link is the `chatpro://oauth-callback` sign-in return),
  /// so this is a plain line with the username, not a URL.
  String _shareProfileText() => _isArabic
      ? 'أنا @$_username على Chat Pro. ابحث عن اسم المستخدم هذا في "العثور على أصدقاء" لتضيفني.'
      : "I'm @$_username on Chat Pro. Search this username under Find Friends to add me.";

  Future<void> _shareProfile() async {
    if (_username.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(
        text: _shareProfileText(),
        subject: _isArabic ? 'ملفي على Chat Pro' : 'My Chat Pro profile',
      ),
    );
  }

  /// Photo upload block inside the edit sheet. The avatar value is only
  /// replaced after the upload succeeded; any failure leaves the previous
  /// avatar in place and says so on screen.
  Widget _buildPhotoAvatarSection({
    required BuildContext ctx,
    required String uid,
    required String current,
    required bool uploading,
    required String? error,
    required VoidCallback onStart,
    required void Function(String url) onDone,
    required VoidCallback onCancelled,
    required void Function(String message) onFailed,
  }) {
    final ed = EditorialTokens.of(ctx);
    final ar = _isArabic;
    Future<void> pick() async {
      final service = ref.read(avatarServiceProvider);
      onStart();
      try {
        final file = await service.pickAndCrop(cropTitle: ar ? 'قص الصورة' : 'Crop photo');
        if (file == null) {
          onCancelled();
          return;
        }
        final bytes = await service.prepare(file);
        final url = await service.upload(uid: uid, bytes: bytes);
        onDone(url);
      } on FormatException {
        onFailed(ar
            ? 'تعذر قراءة هذه الصورة. لم يتغير ملفك الشخصي.'
            : "Couldn't read that image. Your avatar was not changed.");
      } catch (_) {
        onFailed(ar
            ? 'فشل رفع الصورة. ما زالت صورتك السابقة كما هي. حاول مرة أخرى.'
            : 'Upload failed. Your previous avatar is unchanged. Try again.');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ar ? 'صورة الملف الشخصي' : 'PHOTO',
          style: TextStyle(
            color: ed.accent,
            fontSize: EditorialTokens.datelineSize,
            letterSpacing: EditorialTokens.datelineTracking,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            UserAvatar(avatar: current, radius: 32),
            const SizedBox(width: 14),
            Expanded(
              child: uploading
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ar ? 'جارٍ الرفع…' : 'Uploading…'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(color: ed.accent),
                      ],
                    )
                  : OutlinedButton.icon(
                      onPressed: pick,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(ar ? 'اختر صورة' : 'Choose photo'),
                    ),
            ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: Theme.of(ctx).colorScheme.error),
              const SizedBox(width: 6),
              Expanded(
                child: Text(error, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ),
              TextButton(onPressed: pick, child: Text(ar ? 'إعادة المحاولة' : 'Retry')),
            ],
          ),
        ],
      ],
    );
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

    final workCtrl = TextEditingController(text: _work);
    final educationCtrl = TextEditingController(text: _education);
    final locationCtrl = TextEditingController(text: _location);
    final phoneCtrl = TextEditingController(text: _phone);
    var coverHexLocal = _coverHex;

    final songs = List<FavoriteSong>.from(_profile.favoriteSongs);
    var selectedAvatar = _avatar;
    var avatarUploading = false;
    String? avatarError;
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
                      onPressed: (_saving || avatarUploading)
                          ? null
                          : () async {
                              setState(() => _saving = true);
                              _work = workCtrl.text.trim();
                              _education = educationCtrl.text.trim();
                              _location = locationCtrl.text.trim();
                              _phone = phoneCtrl.text.trim();
                              _coverHex = coverHexLocal;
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

                              try {
                                await supabaseService.ensureInitialized();
                                await supabaseService.client.from('profiles').update({
                                  'display_name': nameCtrl.text.trim().isEmpty ? me.displayName : nameCtrl.text.trim(),
                                  'avatar_url': selectedAvatar,
                                  'bio': updatedProfile.bio,
                                  'cover_url': _coverHex,
                                  'details': {
                                    ...updatedProfile.toJson(),
                                    'work': _work,
                                    'education': _education,
                                    'location': _location,
                                    'phone': _phone,
                                  },
                                }).eq('id', me.uid);
                              } catch (_) {
                                // Cached locally above; will sync next sign-in.
                              }

                              setState(() {
                                _displayName = nameCtrl.text.trim().isEmpty ? me.displayName : nameCtrl.text.trim();
                                _avatar = selectedAvatar;
                                _profile = updatedProfile;
                                _saving = false;
                              });
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                      style: FilledButton.styleFrom(backgroundColor: AppTheme.accentGreen),
                      child: const Text('Save Profile'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _buildPhotoAvatarSection(
                  ctx: ctx,
                  uid: me.uid,
                  current: selectedAvatar,
                  uploading: avatarUploading,
                  error: avatarError,
                  onStart: () => setSheetState(() {
                    avatarUploading = true;
                    avatarError = null;
                  }),
                  onDone: (url) => setSheetState(() {
                    avatarUploading = false;
                    selectedAvatar = url;
                  }),
                  onCancelled: () => setSheetState(() => avatarUploading = false),
                  onFailed: (msg) => setSheetState(() {
                    avatarUploading = false;
                    avatarError = msg;
                  }),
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
                  decoration: const InputDecoration(
                    labelText: 'Bio',
                    prefixIcon: Icon(Icons.info_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: workCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Work',
                    prefixIcon: Icon(Icons.work_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: educationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Education',
                    prefixIcon: Icon(Icons.school_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Location',
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: TextField(
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Code',
                          hintText: '+20',
                          prefixIcon: Icon(Icons.flag_outlined),
                        ),
                        onChanged: (v) {
                          final rest = phoneCtrl.text.contains(' ')
                              ? phoneCtrl.text.split(' ').skip(1).join(' ')
                              : phoneCtrl.text;
                          phoneCtrl.text = '${v.trim()} $rest'.trim();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Cover color', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: ['#3390EC', '#25D366', '#5B4BDB', '#E53935', '#1E2433', '#F59E0B'].map((hex) {
                    final selected = coverHexLocal == hex;
                    return GestureDetector(
                      onTap: () => setSheetState(() => coverHexLocal = hex),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: _hexToColor(hex),
                          shape: BoxShape.circle,
                          border: selected ? Border.all(color: Colors.white, width: 2.5) : null,
                        ),
                        child: selected ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                      ),
                    );
                  }).toList(),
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
    workCtrl.dispose();
    educationCtrl.dispose();
    locationCtrl.dispose();
    phoneCtrl.dispose();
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

    final db = ref.watch(appDatabaseProvider);
    final cover = _hexToColor(_coverHex);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isOwnProfile ? 'My Profile' : '@$_username'),
        actions: [
          if (_isOwnProfile) ...[
            IconButton(
              tooltip: _isArabic ? 'مشاركة الملف الشخصي' : 'Share profile',
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: _username.isEmpty ? null : _shareProfile,
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              ),
            ),
            IconButton(
              tooltip: 'Edit Profile',
              icon: const Icon(Icons.edit_rounded),
              onPressed: _openEditProfileSheet,
            ),
          ],
        ],
      ),
      body: ListView(
        // Clears the floating glass navigation pill.
        padding: const EdgeInsets.only(bottom: 128),
        children: [
          // ── Facebook-style cover with camera badge ──
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                height: 168,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [cover, cover.withValues(alpha: 0.55)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              if (_isOwnProfile)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: _coverBadge(
                    icon: Icons.camera_alt_rounded,
                    onTap: _openEditProfileSheet,
                  ),
                ),
            ],
          ),
          // ── Overlapping avatar + identity ──
          Transform.translate(
            offset: const Offset(0, -46),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: theme.scaffoldBackgroundColor, width: 4),
                      ),
                      child: _isOwnProfile && _me != null
                          ? ProfileNoteAvatar(me: _me!)
                          : UserAvatar(avatar: _avatar, radius: 46, backgroundColor: theme.colorScheme.primaryContainer, emojiSize: 42),
                    ),
                    if (_isOwnProfile)
                      Positioned(
                        right: -2,
                        bottom: 2,
                        child: _coverBadge(
                          icon: Icons.camera_alt_rounded,
                          small: true,
                          onTap: _openEditProfileSheet,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _peerContact?.privateNickname ?? _displayName,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  '@$_username',
                  style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.accentBlue),
                ),
                if (_profile.moodText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Chip(
                    avatar: Text(_profile.moodEmoji),
                    label: Text(_profile.moodText),
                  ),
                ],
                const SizedBox(height: 12),
                // ── Counts row (Posts · Friends · Best streak) ──
                if (_me != null)
                  StreamBuilder<List<Contact>>(
                    stream: db.contactsDao.watchContacts(_me!.uid),
                    builder: (context, contactSnap) {
                      final contacts = contactSnap.data ?? [];
                      final bestStreak = contacts.fold<int>(
                        0,
                        (best, c) => c.streakCount > best ? c.streakCount : best,
                      );
                      return StreamBuilder<List<LocalStory>>(
                        stream: db.socialDao.watchActiveStories(),
                        builder: (context, storySnap) {
                          final myStories = (storySnap.data ?? [])
                              .where((s) => s.authorUid == _me!.uid)
                              .length;
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _countStat(myStories.toString(), 'Posts'),
                              _countStat(contacts.length.toString(), 'Friends'),
                              _countStat('🔥 $bestStreak', 'Streak'),
                            ],
                          );
                        },
                      );
                    },
                  ),
                if (_profile.bio.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Text(
                      _profile.bio,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_isOwnProfile)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: AppTheme.accentGreen),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => const StoriesScreen()),
                            ),
                            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                            label: const Text('Add to story'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _openEditProfileSheet,
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit profile'),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!_isOwnProfile && _me != null) ...[
                  const SizedBox(height: 14),
                  // Facebook-style friend actions
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(child: _friendButton()),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ChatScreen(
                                  peerUid: widget.peerUid,
                                  title: _displayName,
                                  avatar: _avatar,
                                  kind: 'direct',
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                            label: const Text('Message'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_mutualFriends > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '$_mutualFriends mutual friends',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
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
                const SizedBox(height: 16),
                // ── Filter pills ──
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      for (final pill in const [('all', 'All'), ('media', 'Media'), ('about', 'About')])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(pill.$2),
                            selected: _sectionFilter == pill.$1,
                            onSelected: (_) => setState(() => _sectionFilter = pill.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (_isOwnProfile && _me != null && _sectionFilter != 'about') ...[
            _ownMediaSection(db, _me!),
          ],

          // ── Icon-led details (About) ──
          if (_sectionFilter != 'media') ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FlatSurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    if (_work.isNotEmpty)
                      _detailRow(Icons.work_outline_rounded, 'Works at', _work),
                    if (_education.isNotEmpty)
                      _detailRow(Icons.school_outlined, 'Studied at', _education),
                    if (_location.isNotEmpty)
                      _detailRow(Icons.place_outlined, 'Lives in', _location),
                    if (_phone.isNotEmpty)
                      _detailRow(Icons.phone_outlined, 'Phone', _phone),
                    if (_me != null && _isOwnProfile)
                      _detailRow(Icons.email_outlined, 'Email', _me!.email),
                    _detailRow(Icons.alternate_email_rounded, 'Username', '@$_username'),
                    _detailRow(Icons.lock_outline_rounded, 'Account', 'Clerk-secured account'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 9-Platform Social & Media Links Hub
          if (activeLinks.isNotEmpty && _sectionFilter != 'media') ...[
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
          if (_sectionFilter != 'about' &&
              (_profile.favoriteSongs.isNotEmpty ||
                  _profile.favoriteArtists.isNotEmpty ||
                  _profile.favoriteBooks.isNotEmpty ||
                  _profile.favoriteAuthors.isNotEmpty)) ...[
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

  Widget _friendButton() {
    final status = _friendStatus ?? FriendStatus.none;
    final me = _me;
    if (me == null || widget.peerUid == null) return const SizedBox.shrink();
    final peerUid = widget.peerUid!;

    Future<void> act() async {
      final friends = ref.read(friendServiceProvider);
      try {
        switch (status) {
          case FriendStatus.none:
            await friends.sendRequest(myUid: me.uid, peerProfile: {
              'uid': peerUid,
              'username': _username,
              'displayName': _displayName,
              'avatar': _avatar,
              'identityKey': _peerContact?.identityKey ?? '',
            });
            setState(() => _friendStatus = FriendStatus.requestedOut);
          case FriendStatus.requestedOut:
          case FriendStatus.friends:
            await friends.removeRelation(me.uid, peerUid);
            setState(() => _friendStatus = FriendStatus.none);
          case FriendStatus.requestedIn:
            await friends.acceptRequest(me.uid, peerUid);
            setState(() => _friendStatus = FriendStatus.friends);
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Something went wrong. Check your connection and try again.')),
          );
        }
      }
    }

    return switch (status) {
      FriendStatus.none => FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.accentBlue),
          onPressed: act,
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
          label: const Text('Add Friend'),
        ),
      FriendStatus.requestedOut => OutlinedButton.icon(
          onPressed: act,
          icon: const Icon(Icons.schedule_rounded, size: 18),
          label: const Text('Cancel Request'),
        ),
      FriendStatus.requestedIn => FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.accentGreen),
          onPressed: act,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Accept Request'),
        ),
      FriendStatus.friends => OutlinedButton.icon(
          onPressed: act,
          icon: const Icon(Icons.people_rounded, size: 18),
          label: const Text('Friends'),
        ),
    };
  }

  /// Instagram-style highlights (own stories) + posts/stories media grid.
  Widget _ownMediaSection(AppDatabase db, LocalAccount me) {
    return StreamBuilder<List<LocalStory>>(
      stream: db.socialDao.watchActiveStories(),
      builder: (context, snap) {
        final mine = (snap.data ?? []).where((s) => s.authorUid == me.uid).toList();
        final imageStories = mine.where((s) => s.localMediaPath != null).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text('Highlights',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: mine.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final s = mine[i];
                    return Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.4),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [Color(0xFFFEDA75), Color(0xFFD62976), Color(0xFF4F5BD5)],
                              begin: Alignment.bottomLeft,
                              end: Alignment.topRight,
                            ),
                          ),
                          child: UserAvatar(avatar: s.authorAvatar, radius: 27, backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh, emojiSize: 24),
                        ),
                        const SizedBox(height: 4),
                        Text(s.mediaType == 'text' ? 'Status' : 'Story',
                            style: Theme.of(context).textTheme.labelSmall),
                      ],
                    );
                  },
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final tab in const [('posts', Icons.grid_view_rounded), ('stories', Icons.auto_awesome_motion_rounded)])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        avatar: Icon(tab.$2, size: 16),
                        label: Text(tab.$1 == 'posts' ? 'Posts' : 'Stories'),
                        selected: _gridTab == tab.$1,
                        onSelected: (_) => setState(() => _gridTab = tab.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_gridTab == 'stories' && mine.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No active stories. Add one from the Stories tab!')),
              )
            else if (_gridTab == 'posts' && imageStories.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Your photo posts will appear here.')),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: (_gridTab == 'stories' ? mine : imageStories).length,
                itemBuilder: (_, i) {
                  final s = (_gridTab == 'stories' ? mine : imageStories)[i];
                  if (s.localMediaPath != null) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.file(
                        File(s.localMediaPath!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(color: const Color(0xFF161E24)),
                      ),
                    );
                  }
                  return Container(
                    decoration: BoxDecoration(
                      color: _hexToColor(s.bgColorHex),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Center(
                      child: Text(
                        s.textContent,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }

  Color _hexToColor(String hex) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return AppTheme.accentBlue;
  }

  Widget _coverBadge({required IconData icon, required VoidCallback onTap, bool small = false}) {
    return Material(
      color: AppTheme.elevatedCard,
      shape: const CircleBorder(side: BorderSide(color: Color(0xFF27343C))),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(small ? 6 : 8),
          child: Icon(icon, size: small ? 15 : 18, color: Colors.white),
        ),
      ),
    );
  }

  Widget _countStat(String value, String label) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(value),
      subtitle: Text(label),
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
