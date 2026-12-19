import '../../core/widgets/user_avatar.dart';

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/storage/avatar_service.dart';
import '../../core/design/dark_trust_components.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/supabase/supabase_service.dart';
import '../chats/chat_screen.dart';
import '../settings/settings_screen.dart';
import '../social/friend_service.dart';
import '../social/notes_widget.dart';
import '../social/stories_screen.dart';
import '../../core/widgets/avatar_ref.dart';
import 'profile_header.dart';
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
    '🦊',
    '🐼',
    '🐯',
    '🦄',
    '🦉',
    '🐧',
    '🦁',
    '🐨',
    '🤖',
    '👾',
    '🧑‍🚀',
    '🧙',
    '🧛',
    '🥷',
    '🦸',
    '🧜‍♀️',
  ];

  static const _moodEmojis = [
    '✨',
    '🎧',
    '🚀',
    '☕',
    '📚',
    '🎮',
    '🌙',
    '🔥',
    '💻',
    '🌿',
  ];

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

  bool get _isOwnProfile =>
      widget.peerUid == null || widget.peerUid == _me?.uid;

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

      final cachedJson = await db.settingsDao.getString(
        'rich_profile_${active.uid}',
      );
      if (cachedJson != null) {
        _profile = RichProfileModel.fromJsonString(cachedJson);
      }

      try {
        await supabaseService.ensureInitialized();
        final row = await supabaseService.client
            .from('profiles_public')
            .select('details, cover_url, avatar_url')
            .eq('id', active.uid)
            .maybeSingle();
        if (row != null) {
          final details = Map<String, dynamic>.from(
            row['details'] as Map? ?? {},
          );
          _profile = RichProfileModel.fromJson(details);
          _coverHex = (row['cover_url'] as String?)?.isNotEmpty == true
              ? row['cover_url'] as String
              : _coverHex;
          // The profile row is the copy that survives a reinstall and reaches
          // the other person's app, so it wins over the device copy when it
          // holds a photo the device has not seen yet.
          final remoteAvatar = (row['avatar_url'] as String?)?.trim() ?? '';
          if (remoteAvatar.isNotEmpty && remoteAvatar != _avatar) {
            _avatar = remoteAvatar;
            await db.accountsDao.setAvatar(active.uid, remoteAvatar);
          }
          _work = details['work'] as String? ?? '';
          _education = details['education'] as String? ?? '';
          _location = details['location'] as String? ?? '';
          _phone = details['phone'] as String? ?? '';
          await db.settingsDao.setString(
            'rich_profile_${active.uid}',
            _profile.toJsonString(),
          );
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
            .from('profiles_public')
            .select(
              'details, cover_url, display_name, username, avatar_url, bio',
            )
            .eq('id', peerUid)
            .maybeSingle();
        if (row != null) {
          final details = Map<String, dynamic>.from(
            row['details'] as Map? ?? {},
          );
          _profile = RichProfileModel.fromJson(details);
          _displayName = row['display_name'] as String? ?? _displayName;
          _username = row['username'] as String? ?? _username;
          _avatar = (row['avatar_url'] as String?)?.isNotEmpty == true
              ? row['avatar_url'] as String
              : _avatar;
          _coverHex = (row['cover_url'] as String?)?.isNotEmpty == true
              ? row['cover_url'] as String
              : _coverHex;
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
    final ar = _isArabic;
    Future<void> pick() async {
      final service = ref.read(avatarServiceProvider);
      final cropTitle = ar ? 'قص الصورة' : 'Crop photo';
      onStart();
      try {
        var file = await service.pickAndCrop(cropTitle: cropTitle);
        // Android can destroy the activity while the gallery is in front. The
        // pick then comes back through retrieveLostData() instead of the call
        // above, so the photo the user already chose is not dropped.
        file ??= await service.recoverLostPick(cropTitle: cropTitle);
        if (file == null) {
          onCancelled();
          return;
        }
        final bytes = await service.prepare(file);
        final url = await service.upload(uid: uid, bytes: bytes);
        onDone(url);
      } on FormatException {
        onFailed(
          ar
              ? 'تعذر قراءة هذه الصورة. لم يتغير ملفك الشخصي.'
              : "Couldn't read that image. Your avatar was not changed.",
        );
      } catch (_) {
        onFailed(
          ar
              ? 'فشل رفع الصورة. ما زالت صورتك السابقة كما هي. حاول مرة أخرى.'
              : 'Upload failed. Your previous avatar is unchanged. Try again.',
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ar ? 'صورة الملف الشخصي' : 'PHOTO',
          style: TextStyle(
            color: DarkTrust.accent,
            fontSize: EditorialTokens.datelineSize,
            letterSpacing: EditorialTokens.datelineTracking,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            UserAvatar(
              avatar: current,
              radius: 32,
              keepPreviousWhileLoading: true,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: uploading
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ar ? 'جارٍ الرفع…' : 'Uploading…'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(color: DarkTrust.accent),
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
              Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: Theme.of(ctx).colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ),
              TextButton(
                onPressed: pick,
                child: Text(ar ? 'إعادة المحاولة' : 'Retry'),
              ),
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
    final artistsCtrl = TextEditingController(
      text: _profile.favoriteArtists.join(', '),
    );
    final booksCtrl = TextEditingController(
      text: _profile.favoriteBooks.join(', '),
    );
    final authorsCtrl = TextEditingController(
      text: _profile.favoriteAuthors.join(', '),
    );

    final linkControllers = {
      for (final spec in RichProfileModel.supportedPlatforms)
        spec.key: TextEditingController(
          text: _profile.socialLinks[spec.key] ?? '',
        ),
    };

    final workCtrl = TextEditingController(text: _work);
    final educationCtrl = TextEditingController(text: _education);
    final locationCtrl = TextEditingController(text: _location);
    final phoneCtrl = TextEditingController(text: _phone);

    final songs = List<FavoriteSong>.from(_profile.favoriteSongs);
    var selectedAvatar = _avatar;
    var avatarUploading = false;
    String? avatarError;
    var selectedMoodEmoji = _profile.moodEmoji;
    var privDetails = _profile.privacyDetails;
    var privLinks = _profile.privacyLinks;
    var privFavorites = _profile.privacyFavorites;

    final sheetTheme = _darkTrustTheme(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => Theme(
        data: sheetTheme,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.9,
            maxChildSize: 0.95,
            builder: (_, scrollCtrl) => Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Edit Rich Profile',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(ctx).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: (_saving || avatarUploading)
                            ? null
                            : () async {
                                setState(() => _saving = true);
                                _work = workCtrl.text.trim();
                                _education = educationCtrl.text.trim();
                                _location = locationCtrl.text.trim();
                                _phone = phoneCtrl.text.trim();
                                final updatedLinks = <String, String>{};
                                for (final entry in linkControllers.entries) {
                                  if (entry.value.text.trim().isNotEmpty) {
                                    updatedLinks[entry.key] = entry.value.text
                                        .trim();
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
                                await db.settingsDao.setString(
                                  'rich_profile_${me.uid}',
                                  updatedProfile.toJsonString(),
                                );
                                await db.accountsDao.upsertAndActivate(
                                  LocalAccountsCompanion(
                                    uid: Value(me.uid),
                                    email: Value(me.email),
                                    username: Value(me.username),
                                    displayName: Value(
                                      nameCtrl.text.trim().isEmpty
                                          ? me.displayName
                                          : nameCtrl.text.trim(),
                                    ),
                                    avatar: Value(selectedAvatar),
                                    publicKey: Value(me.publicKey),
                                  ),
                                );

                                var remoteSaved = true;
                                try {
                                  await supabaseService.ensureInitialized();
                                  await supabaseService.client
                                      .from('profiles')
                                      .update({
                                        'display_name':
                                            nameCtrl.text.trim().isEmpty
                                            ? me.displayName
                                            : nameCtrl.text.trim(),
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
                                      })
                                      .eq('id', me.uid);
                                } catch (_) {
                                  // The device copy above is saved. The online copy
                                  // is what friends, their notes and the tray read,
                                  // so a failure here must not look like success.
                                  remoteSaved = false;
                                }

                                setState(() {
                                  _displayName = nameCtrl.text.trim().isEmpty
                                      ? me.displayName
                                      : nameCtrl.text.trim();
                                  _avatar = selectedAvatar;
                                  _profile = updatedProfile;
                                  _saving = false;
                                });
                                if (!remoteSaved) {
                                  if (ctx.mounted) {
                                    setSheetState(
                                      () => avatarError = _isArabic
                                          ? 'اتحفظ على جهازك بس، ومتحدّثش أونلاين. أصحابك لسه شايفين صورتك القديمة. دوس حفظ تاني.'
                                          : 'Saved on this device only, not online. Friends still see your old photo. Tap Save again to retry.',
                                    );
                                  }
                                  return;
                                }
                                if (ctx.mounted) Navigator.of(ctx).pop();
                              },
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
                    onDone: (url) async {
                      final stored = avatarValueForStorage(url);
                      setSheetState(() {
                        avatarUploading = false;
                        selectedAvatar = stored;
                      });
                      if (mounted) setState(() => _avatar = stored);
                      // The photo is saved the moment it lands, not only when
                      // Save is tapped: backing out of the sheet, or the app
                      // being killed, must not lose the photo the user just
                      // uploaded.
                      final savedOnline = await ref
                          .read(avatarServiceProvider)
                          .saveToProfile(uid: me.uid, stored: stored);
                      if (!savedOnline && ctx.mounted) {
                        setSheetState(
                          () => avatarError = _isArabic
                              ? 'الصورة اتحفظت على جهازك بس، ومتحدّثتش أونلاين. أصحابك لسه شايفين صورتك القديمة. جرّب تختارها تاني.'
                              : 'The photo is saved on this device but not online, so friends still see your old one. Choose it again to retry.',
                        );
                      }
                    },
                    onCancelled: () =>
                        setSheetState(() => avatarUploading = false),
                    onFailed: (msg) => setSheetState(() {
                      avatarUploading = false;
                      avatarError = msg;
                    }),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '3D / Illustrated Avatar',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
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
                            border: active
                                ? Border.all(
                                    color: Theme.of(ctx).colorScheme.primary,
                                    width: 2,
                                  )
                                : null,
                          ),
                          child: Text(av, style: const TextStyle(fontSize: 24)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Display Name',
                    ),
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
                  Row(
                    children: [
                      DropdownButton<String>(
                        value: selectedMoodEmoji,
                        items: _moodEmojis
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(
                                  e,
                                  style: const TextStyle(fontSize: 22),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null)
                            setSheetState(() => selectedMoodEmoji = v);
                        },
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: moodTextCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Current Mood (e.g. Coding late)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Social & Media Links Hub (9 Platforms)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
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
                  const Text(
                    'Interactive Favorites Showcase',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: artistsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Favorite Artists (comma separated)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: booksCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Favorite Books (comma separated)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: authorsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Favorite Authors (comma separated)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Favorite Songs (Spotify / YouTube)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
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
                                  TextField(
                                    controller: tCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Song Title',
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: aCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Artist',
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: uCtrl,
                                    decoration: const InputDecoration(
                                      labelText:
                                          'Spotify or YouTube URL (optional)',
                                    ),
                                  ),
                                ],
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(dCtx).pop(),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () {
                                    if (tCtrl.text.trim().isNotEmpty) {
                                      setSheetState(() {
                                        songs.add(
                                          FavoriteSong(
                                            title: tCtrl.text.trim(),
                                            artist: aCtrl.text.trim(),
                                            spotifyUrl:
                                                uCtrl.text.contains('spotify')
                                                ? uCtrl.text.trim()
                                                : '',
                                            youtubeUrl:
                                                !uCtrl.text.contains('spotify')
                                                ? uCtrl.text.trim()
                                                : '',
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
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        onPressed: () =>
                            setSheetState(() => songs.removeAt(idx)),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Granular Privacy Controls',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  _privacyDropdown(
                    'Bio & Mood Visibility',
                    privDetails,
                    (v) => setSheetState(() => privDetails = v),
                  ),
                  const SizedBox(height: 8),
                  _privacyDropdown(
                    'Social Links Hub Visibility',
                    privLinks,
                    (v) => setSheetState(() => privLinks = v),
                  ),
                  const SizedBox(height: 8),
                  _privacyDropdown(
                    'Favorites Showcase Visibility',
                    privFavorites,
                    (v) => setSheetState(() => privFavorites = v),
                  ),
                ],
              ),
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

  Widget _privacyDropdown(
    String label,
    String current,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      value: current,
      decoration: InputDecoration(labelText: label),
      items: const [
        DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
        DropdownMenuItem(
          value: 'contacts',
          child: Text('Mutual Contacts Only'),
        ),
        DropdownMenuItem(value: 'nobody', child: Text('Only Me (Private)')),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  /// The screen is always Dark Trust, whatever the app theme is: it carries
  /// its own dark theme so the sheets and buttons below read the same values.
  ThemeData _darkTrustTheme(BuildContext context) {
    final base = Theme.of(context);
    const scheme = ColorScheme.dark(
      primary: DarkTrust.accent,
      onPrimary: DarkTrust.canvas,
      secondary: DarkTrust.accent,
      onSecondary: DarkTrust.canvas,
      primaryContainer: DarkTrust.accentGlow,
      onPrimaryContainer: DarkTrust.text,
      secondaryContainer: DarkTrust.accentGlow,
      onSecondaryContainer: DarkTrust.text,
      tertiary: DarkTrust.accent,
      onTertiary: DarkTrust.canvas,
      errorContainer: DarkTrust.dangerTint,
      onErrorContainer: DarkTrust.danger,
      surface: DarkTrust.canvas,
      onSurface: DarkTrust.text,
      surfaceContainerLowest: DarkTrust.canvas,
      surfaceContainerLow: DarkTrust.surface,
      surfaceContainer: DarkTrust.surface,
      surfaceContainerHighest: DarkTrust.surface,
      onSurfaceVariant: DarkTrust.textSecondary,
      surfaceContainerHigh: DarkTrust.surface,
      outline: DarkTrust.hairline,
      outlineVariant: DarkTrust.hairlineSoft,
      error: DarkTrust.danger,
    );
    const stadium = StadiumBorder();
    const minSize = Size(48, DarkTrust.minTapTarget);
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: DarkTrust.canvas,
      textTheme: base.textTheme.apply(
        bodyColor: DarkTrust.text,
        displayColor: DarkTrust.text,
      ),
      iconTheme: const IconThemeData(color: DarkTrust.text),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: DarkTrust.accent,
          foregroundColor: DarkTrust.canvas,
          minimumSize: minSize,
          shape: stadium,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DarkTrust.text,
          minimumSize: minSize,
          shape: stadium,
          side: const BorderSide(color: DarkTrust.hairline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: DarkTrust.text,
          minimumSize: minSize,
          shape: stadium,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: DarkTrust.text,
          minimumSize: minSize,
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
    child: Text(
      text,
      style: const TextStyle(
        color: DarkTrust.textTertiary,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Theme(
        data: _darkTrustTheme(context),
        child: const Scaffold(body: Center(child: DarkTrustProgressRing())),
      );
    }

    final activeLinks = RichProfileModel.supportedPlatforms
        .where(
          (spec) => (_profile.socialLinks[spec.key] ?? '').trim().isNotEmpty,
        )
        .toList();

    final db = ref.watch(appDatabaseProvider);

    return Theme(
      data: _darkTrustTheme(context),
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: DarkTrust.text,
          title: _isOwnProfile ? null : Text('@$_username'),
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
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
              ),
              // The only place a profile is edited: the top bar.
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12, start: 4),
                child: FilledButton(
                  key: const Key('profile_edit_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: DarkTrust.surface,
                    foregroundColor: DarkTrust.text,
                    side: const BorderSide(color: DarkTrust.hairline),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: _openEditProfileSheet,
                  child: Text(_isArabic ? 'تعديل الملف' : 'Edit Profile'),
                ),
              ),
            ],
          ],
        ),
        body: ListView(
          // Clears the floating glass navigation pill.
          padding: const EdgeInsets.only(bottom: 128),
          children: [
            ProfileHeader(
              displayName: _peerContact?.privateNickname ?? _displayName,
              username: _username,
              avatar: _avatar,
              resolveAvatarUrl: ref.read(avatarUrlResolverProvider).resolve,
              storyTooltip: _isArabic ? 'إضافة إلى القصة' : 'Add to story',
              onStoryTap: _isOwnProfile && _me != null
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StoriesScreen(),
                      ),
                    )
                  : null,
              actions: [
                if (_isOwnProfile && _me != null)
                  IconButton(
                    key: const Key('profile_note_button'),
                    tooltip: _isArabic ? 'ملاحظة' : 'Note',
                    icon: const Icon(Icons.sticky_note_2_outlined),
                    onPressed: () => NoteComposerSheet.show(context, ref, _me!),
                  ),
              ],
            ),
            if (activeLinks.isNotEmpty && _sectionFilter != 'media')
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Wrap(
                  children: [
                    for (final spec in activeLinks)
                      IconButton(
                        tooltip: spec.label,
                        icon: Icon(_platformIcon(spec.key), size: 22),
                        onPressed: () => _openUrl(
                          _profile.socialLinks[spec.key]!,
                          spec.prefixUrl,
                        ),
                      ),
                  ],
                ),
              ),
            if (_profile.bio.isNotEmpty) ...[
              _sectionLabel(_isArabic ? 'نبذة' : 'Biography'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _profile.bio,
                  style: const TextStyle(
                    color: DarkTrust.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ),
            ],
            // Preserve the tip counters: active local stories (Posts), Friends
            // and the best contact Streak.
            if (_me != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: StreamBuilder<List<Contact>>(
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
                          children: [
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _countStat(
                                  myStories.toString(),
                                  'Posts',
                                ),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _countStat(
                                  contacts.length.toString(),
                                  'Friends',
                                ),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _countStat('🔥 $bestStreak', 'Streak'),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            if (_isOwnProfile)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: DarkTrust.accent,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const StoriesScreen(),
                          ),
                        ),
                        icon: const Icon(
                          Icons.add_circle_outline_rounded,
                          size: 18,
                        ),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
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
                        icon: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Message'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_mutualFriends > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    '$_mutualFriends mutual friends',
                    style: const TextStyle(
                      color: DarkTrust.textTertiary,
                      fontSize: 13,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('Private Nickname'),
                      onPressed: () async {
                        final ctrl = TextEditingController(
                          text: _peerContact?.privateNickname ?? '',
                        );
                        // `context` is above this screen's Theme, so the dialog
                        // carries the dark theme explicitly.
                        final dialogTheme = _darkTrustTheme(context);
                        await showDialog<void>(
                          context: context,
                          builder: (ctx) => Theme(
                            data: dialogTheme,
                            child: AlertDialog(
                              title: const Text('Private Custom Nickname'),
                              content: TextField(
                                controller: ctrl,
                                decoration: const InputDecoration(
                                  hintText: 'Only visible to you',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () async {
                                    await ref
                                        .read(appDatabaseProvider)
                                        .contactsDao
                                        .setNickname(
                                          _me!.uid,
                                          widget.peerUid!,
                                          ctrl.text,
                                        );
                                    await _loadProfile();
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                  },
                                  child: const Text('Save'),
                                ),
                              ],
                            ),
                          ),
                        );
                        ctrl.dispose();
                      },
                    ),
                    OutlinedButton.icon(
                      icon: Icon(
                        Icons.stars_rounded,
                        size: 18,
                        color: (_peerContact?.isCloseFriend ?? false)
                            ? DarkTrust.accent
                            : DarkTrust.text,
                      ),
                      label: const Text('Close Friend'),
                      onPressed: () async {
                        await ref
                            .read(appDatabaseProvider)
                            .contactsDao
                            .setCloseFriend(
                              _me!.uid,
                              widget.peerUid!,
                              !(_peerContact?.isCloseFriend ?? false),
                            );
                        await _loadProfile();
                      },
                    ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: DarkTrustSegmentedControl(
                labels: const ['All', 'Media', 'About'],
                index: const ['all', 'media', 'about'].indexOf(_sectionFilter),
                onChanged: (i) => setState(
                  () => _sectionFilter = const ['all', 'media', 'about'][i],
                ),
              ),
            ),

            if (_isOwnProfile && _me != null && _sectionFilter != 'about')
              _ownMediaSection(db, _me!),

            if (_sectionFilter != 'media')
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: DarkTrustCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      if (_work.isNotEmpty)
                        _detailRow(
                          Icons.work_outline_rounded,
                          'Works at',
                          _work,
                        ),
                      if (_education.isNotEmpty)
                        _detailRow(
                          Icons.school_outlined,
                          'Studied at',
                          _education,
                        ),
                      if (_location.isNotEmpty)
                        _detailRow(Icons.place_outlined, 'Lives in', _location),
                      if (_phone.isNotEmpty)
                        _detailRow(Icons.phone_outlined, 'Phone', _phone),
                      if (_me != null && _isOwnProfile)
                        _detailRow(Icons.email_outlined, 'Email', _me!.email),
                      _detailRow(
                        Icons.alternate_email_rounded,
                        'Username',
                        '@$_username',
                      ),
                      _detailRow(
                        Icons.lock_outline_rounded,
                        'Account',
                        'Secured account',
                      ),
                    ],
                  ),
                ),
              ),

            // Interactive Favorites Showcase
            if (_sectionFilter != 'about' &&
                (_profile.favoriteSongs.isNotEmpty ||
                    _profile.favoriteArtists.isNotEmpty ||
                    _profile.favoriteBooks.isNotEmpty ||
                    _profile.favoriteAuthors.isNotEmpty)) ...[
              _sectionLabel('Favorites Showcase'),
              if (_profile.favoriteSongs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: DarkTrustCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🎵 Favorite Tracks',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        for (final song in _profile.favoriteSongs)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.play_circle_fill_rounded),
                            title: Text(
                              song.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(song.artist),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: 'Play on Spotify',
                                  icon: const Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () => _openUrl(
                                    song.spotifyUrl.isNotEmpty
                                        ? song.spotifyUrl
                                        : '${song.title} ${song.artist}',
                                    'https://open.spotify.com/search/',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Play on YouTube Music',
                                  icon: const Icon(
                                    Icons.ondemand_video_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () => _openUrl(
                                    song.youtubeUrl.isNotEmpty
                                        ? song.youtubeUrl
                                        : '${song.title} ${song.artist}',
                                    'https://music.youtube.com/search?q=',
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (_profile.favoriteArtists.isNotEmpty)
                _favoritesChipCard('🎤 Artists', _profile.favoriteArtists),
              if (_profile.favoriteBooks.isNotEmpty)
                _favoritesChipCard('📚 Books', _profile.favoriteBooks),
              if (_profile.favoriteAuthors.isNotEmpty)
                _favoritesChipCard('✍️ Authors', _profile.favoriteAuthors),
            ],
          ],
        ),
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
            await friends.sendRequest(
              myUid: me.uid,
              peerProfile: {
                'uid': peerUid,
                'username': _username,
                'displayName': _displayName,
                'avatar': _avatar,
                'identityKey': _peerContact?.identityKey ?? '',
              },
            );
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
            const SnackBar(
              content: Text(
                'Something went wrong. Check your connection and try again.',
              ),
            ),
          );
        }
      }
    }

    return switch (status) {
      FriendStatus.none => FilledButton.icon(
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
        final mine = (snap.data ?? [])
            .where((s) => s.authorUid == me.uid)
            .toList();
        final imageStories = mine
            .where((s) => s.localMediaPath != null)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Highlights',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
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
                            // Accent ring: two alpha steps of the one accent,
                            // never the old multi-hue story gradient.
                            gradient: LinearGradient(
                              colors: [
                                DarkTrust.accent,
                                DarkTrust.accentGlass,
                              ],
                              begin: Alignment.bottomLeft,
                              end: Alignment.topRight,
                            ),
                          ),
                          child: UserAvatar(
                            avatar: s.authorAvatar,
                            radius: 27,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHigh,
                            emojiSize: 24,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.mediaType == 'text' ? 'Status' : 'Story',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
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
                  for (final tab in const [
                    ('posts', Icons.grid_view_rounded),
                    ('stories', Icons.auto_awesome_motion_rounded),
                  ])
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
                child: Center(
                  child: Text(
                    'No active stories. Add one from the Stories tab!',
                  ),
                ),
              )
            else if (_gridTab == 'posts' && imageStories.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('Your photo posts will appear here.'),
                ),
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
                        errorBuilder: (_, __, ___) =>
                            Container(color: DarkTrust.surface),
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
                        style: const TextStyle(
                          color: DarkTrust.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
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

  /// Legacy rows stored the old indigo / green / red story colours. They are
  /// mapped onto Dark Trust so no old palette shows up in the grid.
  static const Map<String, Color> _legacyStoryColors = {
    '#5B4BDB': DarkTrust.canvas,
    '#1E2433': DarkTrust.surface,
    '#00A884': DarkTrust.accent,
    '#E53935': DarkTrust.danger,
  };

  Color _hexToColor(String hex) {
    final legacy = _legacyStoryColors[hex.toUpperCase()];
    if (legacy != null) return legacy;
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return DarkTrust.accent;
  }

  Widget _countStat(String value, String label) {
    return DarkTrustCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: DarkTrust.textTertiary),
          ),
        ],
      ),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: DarkTrustCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: items
                  .map(
                    (item) => Chip(
                      label: Text(item),
                      backgroundColor: DarkTrust.canvas,
                      side: const BorderSide(color: DarkTrust.hairline),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}
