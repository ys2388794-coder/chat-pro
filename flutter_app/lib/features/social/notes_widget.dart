import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import 'friend_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_tokens.dart';
import '../chats/chat_service.dart';
import '../../core/widgets/user_avatar.dart';

/// Data model representing a 24-hour Instagram-style Note stored in Supabase `notes` (one row per author).
class SocialNoteModel {
  SocialNoteModel({
    required this.uid,
    required this.username,
    required this.displayName,
    required this.avatar,
    required this.text,
    required this.bgColorHex,
    required this.textColorHex,
    required this.audience,
    required this.closeFriendUids,
    required this.likedBy,
    required this.viewedBy,
    required this.createdAt,
    required this.expiresAt,
    this.songTitle = '',
    this.songArtist = '',
    this.songUrl = '',
  });

  final String uid;
  final String username;
  final String displayName;
  final String avatar;
  final String text;
  final String bgColorHex;
  final String textColorHex;
  final String audience; // 'mutual' | 'close'
  final List<String> closeFriendUids;
  final List<String> likedBy;
  final List<String> viewedBy;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String songTitle;
  final String songArtist;
  final String songUrl;

  bool get hasMusic => songTitle.trim().isNotEmpty;
  bool get isExpired => DateTime.now().isAfter(expiresAt);

 factory SocialNoteModel.fromRow(Map<String, dynamic> row) {
    final created = DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now();
    final expires = DateTime.tryParse(row['expires_at'] as String? ?? '') ??
        created.add(const Duration(hours: 24));

    return SocialNoteModel(
      uid: row['author_id'] as String? ?? '',
      username: row['username'] as String? ?? 'user',
      displayName: row['display_name'] as String? ?? 'User',
      avatar: row['avatar_url'] as String? ?? '🦊',
      text: row['text'] as String? ?? '',
      bgColorHex: row['bg_hex'] as String? ?? '#FFFFFF',
      textColorHex: row['text_hex'] as String? ?? '#111827',
      audience: row['audience'] as String? ?? 'mutual',
      closeFriendUids: List<String>.from(row['close_friend_uids'] as List? ?? const []),
      likedBy: List<String>.from(row['liked_by'] as List? ?? const []),
      viewedBy: List<String>.from(row['viewed_by'] as List? ?? const []),
      createdAt: created,
      expiresAt: expires,
      songTitle: row['song_title'] as String? ?? '',
      songArtist: row['song_artist'] as String? ?? '',
      songUrl: row['music_url'] as String? ?? '',
    );
  }
}

Color _parseHexColor(String hex, Color fallback) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  } else if (clean.length == 8) {
    final val = int.tryParse(clean, radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

String _formatRelativeTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inHours < 1) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  return '1d';
}

/// Animated 3-bar audio waveform (`|||`) shown when a Note has a music track attached.
class AnimatedAudioWaveform extends StatefulWidget {
  const AnimatedAudioWaveform({super.key, required this.color});
  final Color color;

  @override
  State<AnimatedAudioWaveform> createState() => _AnimatedAudioWaveformState();
}

class _AnimatedAudioWaveformState extends State<AnimatedAudioWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        final h1 = 4.0 + (t * 8.0);
        final h2 = 12.0 - (t * 7.0);
        final h3 = 5.0 + ((1.0 - t) * 7.0);
        return SizedBox(
          width: 14,
          height: 14,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _bar(h1),
              _bar(h2),
              _bar(h3),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(double height) => Container(
        width: 2.5,
        height: height,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

/// Auto-scrolling marquee text for Song Title & Artist inside the thought bubble.
class AutoScrollMarquee extends StatefulWidget {
  const AutoScrollMarquee({required this.text, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<AutoScrollMarquee> createState() => AutoScrollMarqueeState();
}

class AutoScrollMarqueeState extends State<AutoScrollMarquee> {
  final _scrollCtrl = ScrollController();
  Timer? _timer;

  /// True while the 45 ms scroll timer is alive. Test hook: the timer must be
  /// gone whenever there is nothing to scroll.
  bool get isAutoScrolling => _timer != null;

  /// Current horizontal offset, for tests that assert the marquee moved.
  double get scrollOffset => _scrollCtrl.hasClients ? _scrollCtrl.offset : 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startScroll());
  }

  void _startScroll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 45), (_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final max = _scrollCtrl.position.maxScrollExtent;
      // Nothing overflows: stop the timer instead of waking 22 times a second
      // forever.
      if (max <= 0) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      final next = _scrollCtrl.offset + 1.2;
      if (next >= max) {
        _scrollCtrl.jumpTo(0);
      } else {
        _scrollCtrl.jumpTo(next);
      }
    });
  }

  @override
  void didUpdateWidget(AutoScrollMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text && _timer == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startScroll());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollCtrl,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text('${widget.text}    •    ${widget.text}', style: widget.style, maxLines: 1),
    );
  }
}

/// Core Instagram-Style Thought Bubble floating directly above a circular Avatar,
/// complete with two descending circular tail dots connecting to the top-left of the avatar.
class NoteThoughtBubble extends StatelessWidget {
  const NoteThoughtBubble({
    super.key,
    required this.avatar,
    required this.labelBelow,
    this.note,
    this.isOwnEmptyPlaceholder = false,
    this.avatarRadius = 32,
    this.onTap,
  });

  final String avatar;
  final String labelBelow;
  final SocialNoteModel? note;
  final bool isOwnEmptyPlaceholder;
  final double avatarRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final defaultBg = isDark ? const Color(0xFF242B3B) : Colors.white;
    final defaultFg = theme.colorScheme.onSurface;

    final bgColor = note != null ? _parseHexColor(note!.bgColorHex, defaultBg) : defaultBg;
    final fgColor = note != null ? _parseHexColor(note!.textColorHex, defaultFg) : defaultFg;
    final borderColor = isDark ? const Color(0xFF333D52) : const Color(0xFFE0E4EB);

    final hasContent = note != null && !note!.isExpired;
    final isCloseFriendNote = hasContent && note!.audience == 'close';
    final ringWidth = isCloseFriendNote ? 2.5 : 1.5;

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: (avatarRadius * 2) + 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: (avatarRadius * 2) + 38,
              child: Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [
                  // Circular Avatar with Instagram-style gradient ring when
                  // the contact has an active (unexpired) note/story.
                  Container(
                    padding: EdgeInsets.all(hasContent ? 2.6 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: hasContent
                          ? const LinearGradient(
                              colors: [
                                Color(0xFFFEDA75),
                                Color(0xFFFA7E1E),
                                Color(0xFFD62976),
                                Color(0xFF962FBF),
                                Color(0xFF4F5BD5),
                              ],
                              begin: Alignment.bottomLeft,
                              end: Alignment.topRight,
                            )
                          : null,
                    ),
                    child: Container(
                      width: avatarRadius * 2,
                      height: avatarRadius * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.surfaceContainerHigh,
                        border: Border.all(
                          color: isCloseFriendNote ? AppTheme.secondaryAccent : borderColor,
                          width: ringWidth,
                        ),
                      ),
                      alignment: Alignment.center,
                      // The shared avatar widget: a photo URL renders as a
                      // clipped image, an emoji as text, an empty value as the
                      // silhouette. The radius is inset by the ring width so
                      // the avatar still fills the circle exactly.
                      child: UserAvatar(
                        avatar: avatar,
                        radius: avatarRadius - ringWidth,
                        backgroundColor: Colors.transparent,
                        emojiSize: avatarRadius * 0.95,
                      ),
                    ),
                  ),

                  // Floating Thought Bubble + Descending Tail Dots
                  if (hasContent || isOwnEmptyPlaceholder)
                    Positioned(
                      top: 0,
                      left: 2,
                      right: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CustomPaint(
                            painter: _NoteBubbleSurfacePainter(
                              clipper: _NoteBubbleClipper(rtl: Directionality.of(context) == TextDirection.rtl),
                              fill: bgColor,
                              stroke: borderColor,
                              shadowAlpha: isDark ? 0.35 : 0.08,
                            ),
                            child: ClipPath(
                              clipper: _NoteBubbleClipper(rtl: Directionality.of(context) == TextDirection.rtl),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(10, 7, 10, 16),
                                decoration: BoxDecoration(color: bgColor),
                                child: hasContent
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (note!.hasMusic) ...[
                                        Row(
                                          children: [
                                            AnimatedAudioWaveform(color: fgColor),
                                            const SizedBox(width: 5),
                                            Expanded(
                                              child: AutoScrollMarquee(
                                                text: '${note!.songTitle} · ${note!.songArtist}',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: fgColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (note!.text.trim().isNotEmpty) const SizedBox(height: 2),
                                      ],
                                      if (note!.text.trim().isNotEmpty)
                                        Text(
                                          note!.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            height: 1.15,
                                            fontWeight: FontWeight.w600,
                                            color: fgColor,
                                          ),
                                        ),
                                    ],
                                  )
                                : Text(
                                    'Note...',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                          ),
                          ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (labelBelow.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                labelBelow,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Horizontal scrollable Notes Tray placed at the top of `ChatListScreen`.
class NotesTray extends ConsumerWidget {
  const NotesTray({super.key, required this.me});

  /// Height of one tray slot. A bubble needs its fixed avatar block (2r + 38),
  /// a 4pt gap and one labelSmall line (about 16pt at the default text scale);
  /// the tray adds 4pt of padding above and below. At 126 the label line had no
  /// room and the column overflowed by 4pt at the bottom.
  static const double itemHeight = 132;

  final LocalAccount me;

  @override
  Future<List<SocialNoteModel>> _loadNotes() async {
    try {
      await supabaseService.ensureInitialized();
      final rows = await supabaseService.client
          .from('notes')
          .select()
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .limit(40);
      return (rows as List)
          .map((r) => SocialNoteModel.fromRow(Map<String, dynamic>.from(r as Map)))
          .where((n) => !n.isExpired)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);

    return StreamBuilder<List<Contact>>(
      stream: db.contactsDao.watchContacts(me.uid),
      builder: (context, contactSnap) {
        final contacts = contactSnap.data ?? [];
        final contactMap = {for (final c in contacts) c.peerUid: c};

        return FutureBuilder<List<SocialNoteModel>>(
          future: _loadNotes(),
          builder: (context, notesSnap) {
            final parsed = notesSnap.data ?? [];

            final myNote = parsed.where((n) => n.uid == me.uid).firstOrNull;
            final friendNotes = parsed.where((n) {
              if (n.uid == me.uid) return false;
              if (!contactMap.containsKey(n.uid)) return false;
              if (n.audience == 'close' && !n.closeFriendUids.contains(me.uid)) return false;
              return true;
            }).toList();

            return SizedBox(
              height: itemHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                itemCount: (friendNotes.length + 1).toInt(),
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return NoteThoughtBubble(
                      avatar: me.avatar,
                      labelBelow: 'Your note',
                      note: myNote,
                      isOwnEmptyPlaceholder: myNote == null,
                      onTap: () {
                        if (myNote == null) {
                          NoteComposerSheet.show(context, ref, me);
                        } else {
                          OwnNoteSheet.show(context, ref, me, myNote, contactMap);
                        }
                      },
                    );
                  }

                  final fNote = friendNotes[index - 1];
                  final c = contactMap[fNote.uid];
                  final label = c?.privateNickname ?? c?.displayName ?? fNote.displayName;

                  return NoteThoughtBubble(
                    avatar: c?.avatar ?? fNote.avatar,
                    labelBelow: label,
                    note: fNote,
                    onTap: () => FriendNoteSheet.show(context, ref, me, fNote, label),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

/// Interactive Note Composer Bottom Sheet (max 60 chars, music search/attach, custom bubble colors, audience selector).
class NoteComposerSheet extends ConsumerStatefulWidget {
  const NoteComposerSheet({super.key, required this.me, this.existing});
  final LocalAccount me;
  final SocialNoteModel? existing;

  static Future<void> show(BuildContext context, WidgetRef ref, LocalAccount me, {SocialNoteModel? existing}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => NoteComposerSheet(me: me, existing: existing),
    );
  }

  @override
  ConsumerState<NoteComposerSheet> createState() => _NoteComposerSheetState();
}

class _NoteComposerSheetState extends ConsumerState<NoteComposerSheet> {
  late final TextEditingController _textCtrl;
  final _musicQueryCtrl = TextEditingController();

  String _bgColorHex = '#FFFFFF';
  String _textColorHex = '#111827';
  String _audience = 'mutual'; // 'mutual' | 'close'
  String _songTitle = '';
  String _songArtist = '';
  String _songUrl = '';
  bool _searchingMusic = false;
  List<Map<String, dynamic>> _musicResults = [];
  bool _saving = false;

  static const _colorPresets = [
    {'bg': '#FFFFFF', 'fg': '#111827', 'label': 'Classic'},
    {'bg': '#1E2433', 'fg': '#F9FAFB', 'label': 'Midnight'},
    {'bg': '#5B4BDB', 'fg': '#FFFFFF', 'label': 'Indigo'},
    {'bg': '#00A884', 'fg': '#FFFFFF', 'label': 'Emerald'},
    {'bg': '#FDE68A', 'fg': '#78350F', 'label': 'Amber'},
    {'bg': '#FCE7F3', 'fg': '#831843', 'label': 'Rose'},
  ];

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.existing?.text ?? '');
    if (widget.existing != null) {
      _bgColorHex = widget.existing!.bgColorHex;
      _textColorHex = widget.existing!.textColorHex;
      _audience = widget.existing!.audience;
      _songTitle = widget.existing!.songTitle;
      _songArtist = widget.existing!.songArtist;
      _songUrl = widget.existing!.songUrl;
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _musicQueryCtrl.dispose();
    super.dispose();
  }

  /// Free iTunes Search API (no API key required, $0) to attach real song metadata & YouTube Music deep link.
  Future<void> _searchSongs(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _searchingMusic = true);
    try {
      final uri = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeComponent(query.trim())}&media=music&limit=6',
      );
      final res = await http.get(uri);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final items = (body['results'] as List<dynamic>? ?? []);
        setState(() {
          _musicResults = items.map((e) {
            final track = e['trackName'] as String? ?? 'Unknown Track';
            final artist = e['artistName'] as String? ?? 'Artist';
            final ytSearch = Uri.encodeComponent('$track $artist');
            return {
              'title': track,
              'artist': artist,
              'url': 'https://music.youtube.com/search?q=$ytSearch',
            };
          }).toList();
        });
      }
    } finally {
      if (mounted) setState(() => _searchingMusic = false);
    }
  }

  Future<void> _publishNote() async {
    if (_textCtrl.text.trim().isEmpty && _songTitle.isEmpty) return;
    setState(() => _saving = true);

    try {
      final db = ref.read(appDatabaseProvider);
      final closeFriends = _audience == 'close'
          ? await db.contactsDao.getCloseFriendUids(widget.me.uid)
          : <String>[];

      final now = DateTime.now();
      final expires = now.add(const Duration(hours: 24));

      await supabaseService.ensureInitialized();
      await supabaseService.client.from('notes').upsert({
        'author_id': widget.me.uid,
        'text': _textCtrl.text.trim(),
        'bg_hex': _bgColorHex,
        'text_hex': _textColorHex,
        'audience': _audience,
        'close_friend_uids': closeFriends,
        'song_title': _songTitle,
        'song_artist': _songArtist,
        'music_url': _songUrl,
        'liked_by': <String>[],
        'viewed_by': <String>[],
        'created_at': now.toUtc().toIso8601String(),
        'expires_at': expires.toUtc().toIso8601String(),
        'updated_at': now.toUtc().toIso8601String(),
      });

      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final previewNote = SocialNoteModel(
      uid: widget.me.uid,
      username: widget.me.username,
      displayName: widget.me.displayName,
      avatar: widget.me.avatar,
      text: _textCtrl.text,
      bgColorHex: _bgColorHex,
      textColorHex: _textColorHex,
      audience: _audience,
      closeFriendUids: const [],
      likedBy: const [],
      viewedBy: const [],
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
      songTitle: _songTitle,
      songArtist: _songArtist,
      songUrl: _songUrl,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('New Note (24h)', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const Spacer(),
                FilledButton(
                  onPressed: _saving ? null : _publishNote,
                  child: const Text('Share'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: NoteThoughtBubble(
                avatar: widget.me.avatar,
                labelBelow: '@${widget.me.username}',
                note: previewNote,
                avatarRadius: 38,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _textCtrl,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Share a thought (up to 60 chars)...',
              ),
            ),
            const SizedBox(height: 8),
            // Bubble Style Presets
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _colorPresets.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final preset = _colorPresets[i];
                  final selected = preset['bg'] == _bgColorHex;
                  return ChoiceChip(
                    label: Text(preset['label']!),
                    selected: selected,
                    onSelected: (_) => setState(() {
                      _bgColorHex = preset['bg']!;
                      _textColorHex = preset['fg']!;
                    }),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            // Music Attachment Section
            if (_songTitle.isNotEmpty)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                tileColor: theme.colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: const Icon(Icons.music_note_rounded),
                title: Text(_songTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(_songArtist, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _songTitle = '';
                    _songArtist = '';
                    _songUrl = '';
                  }),
                ),
              )
            else ...[
              TextField(
                controller: _musicQueryCtrl,
                decoration: InputDecoration(
                  hintText: 'Attach a song (Search title or artist)...',
                  prefixIcon: const Icon(Icons.music_note_outlined),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _searchSongs(_musicQueryCtrl.text),
                  ),
                ),
                onSubmitted: _searchSongs,
              ),
              if (_searchingMusic) const LinearProgressIndicator(),
              for (final track in _musicResults)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.album_rounded),
                  title: Text(track['title']!),
                  subtitle: Text(track['artist']!),
                  onTap: () => setState(() {
                    _songTitle = track['title']!;
                    _songArtist = track['artist']!;
                    _songUrl = track['url']!;
                    _musicResults = [];
                    _musicQueryCtrl.clear();
                  }),
                ),
            ],
            const SizedBox(height: 12),
            // Audience Selector: Mutual Contacts vs Close Friends
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'mutual',
                  icon: Icon(Icons.people_alt_outlined),
                  label: Text('Mutual Contacts'),
                ),
                ButtonSegment(
                  value: 'close',
                  icon: Icon(Icons.stars_rounded),
                  label: Text('Close Friends'),
                ),
              ],
              selected: {_audience},
              onSelectionChanged: (s) => setState(() => _audience = s.first),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds/removes the signed-in user in a note's liked_by / viewed_by. Done in
/// the database (`note_set_flag`): under RLS a client cannot write another
/// user's note row. [uid] is unused; the database uses auth.uid().
Future<void> _appendNoteArray(String authorId, String column, String uid, {required bool add}) async {
  try {
    await supabaseService.ensureInitialized();
    await supabaseService.client.rpc('note_set_flag', params: {
      'p_author': authorId,
      'p_column': column,
      'p_add': add,
    });
  } catch (_) {}
}

/// Bottom Sheet when tapping a Friend's Note: shows note, music link, quick emoji reactions, Heart toggle & direct reply.
class FriendNoteSheet extends ConsumerStatefulWidget {
  const FriendNoteSheet({
    super.key,
    required this.me,
    required this.note,
    required this.displayName,
  });

  final LocalAccount me;
  final SocialNoteModel note;
  final String displayName;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    LocalAccount me,
    SocialNoteModel note,
    String displayName,
  ) {
    // Record view (best-effort).
    unawaited(_appendNoteArray(note.uid, 'viewed_by', me.uid, add: true));

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FriendNoteSheet(me: me, note: note, displayName: displayName),
    );
  }

  @override
  ConsumerState<FriendNoteSheet> createState() => _FriendNoteSheetState();
}

class _FriendNoteSheetState extends ConsumerState<FriendNoteSheet> {
  final _replyCtrl = TextEditingController();
  late bool _liked;
  bool _sendingReply = false;

  /// What the last attempt tried to send, so RETRY also works after an emoji tap.
  String _lastReplyText = '';

  /// null = nothing to show, 'sent' = delivered, 'failed' = not sent.
  String? _replyStatus;

  static const _quickEmojis = ['❤️', '😂', '🔥', '😮', '👏', '🥹'];

  @override
  void initState() {
    super.initState();
    _liked = widget.note.likedBy.contains(widget.me.uid);
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleLike() async {
    setState(() => _liked = !_liked);
    await _appendNoteArray(widget.note.uid, 'liked_by', widget.me.uid, add: _liked);
  }

  /// Sends the reply as a text message into the 1:1 conversation, through the
  /// same Supabase `messages` path the chat screen uses, so it shows up in the
  /// thread. That path is not end-to-end encrypted, so nothing here says it is.
  /// A failure keeps the typed text and shows NOT SENT with a retry.
  Future<void> _sendReply(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || _sendingReply) return;

    final noteSnippet = widget.note.text.isNotEmpty
        ? '"${widget.note.text}"'
        : '🎵 ${widget.note.songTitle}';
    final quotedBody = 'Replied to your note ($noteSnippet):\n$clean';

    _lastReplyText = clean;
    setState(() {
      _sendingReply = true;
      _replyStatus = null;
    });

    final db = ref.read(appDatabaseProvider);
    final me = widget.me;
    final peerUid = widget.note.uid;

    // 1. Same refusal the old ChatService.sendTextMessage path had: never send
    //    to someone he blocked.
    //    If the lookup itself fails we cannot tell, so we do not send.
    Contact? peer;
    try {
      peer = await db.contactsDao.getContact(me.uid, peerUid);
    } catch (e) {
      debugPrint('notes reply: contact lookup failed, not sending: $e');
      if (!mounted) return;
      setState(() {
        _sendingReply = false;
        _replyStatus = 'failed';
      });
      return;
    }
    if (peer != null && peer.isBlocked) {
      if (!mounted) return;
      setState(() {
        _sendingReply = false;
        _replyStatus = 'blocked';
      });
      return;
    }

    // A reply opens a direct conversation, which needs a mutual friendship.
    // Say so instead of letting the insert fail as a generic error.
    try {
      final status = await ref.read(friendServiceProvider).status(me.uid, peerUid);
      if (status != FriendStatus.friends) {
        if (!mounted) return;
        setState(() {
          _sendingReply = false;
          _replyStatus = 'not_friends';
        });
        return;
      }
    } catch (_) {
      // If the check itself fails, let the send try and report its own error.
    }

    // 2. Send over Supabase. A failure here means nothing was delivered.
    Map<String, dynamic> sent;
    try {
      final chat = ref.read(supabaseChatServiceProvider);
      final convId = await chat.ensureDirectConversation(
        myUid: me.uid,
        peerUid: peerUid,
      );
      sent = await chat.sendMessage(
        conversationId: convId,
        senderId: me.uid,
        type: 'text',
        body: quotedBody,
        notifyPeerUid: peerUid,
        senderName: me.displayName,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sendingReply = false;
        _replyStatus = 'failed';
      });
      return;
    }

    // 3. The reply is delivered. The thread renders from the local Drift cache
    //    only, and Realtime mirrors rows only while that chat screen is open,
    //    so store the returned row and the list summary here. If this fails the
    //    reply WAS sent, so say that instead of offering a retry (a retry would
    //    double-send).
    var mirrored = true;
    try {
      await _mirrorSentReply(db, peer, sent, quotedBody);
    } catch (e, st) {
      mirrored = false;
      debugPrint('notes reply: sent to Supabase but local mirror failed: $e\n$st');
    }
    if (!mounted) return;
    _replyCtrl.clear();
    setState(() {
      _sendingReply = false;
      _replyStatus = mirrored ? 'sent' : 'sent_unsynced';
    });
  }

  /// Mirrors a just-sent Supabase row into the local thread and chat list, the
  /// same way ChatScreen does for its own sends (chat_screen.dart _storeRemoteRow).
  Future<void> _mirrorSentReply(
    AppDatabase db,
    Contact? peer,
    Map<String, dynamic> row,
    String fallbackBody,
  ) async {
    final me = widget.me;
    final peerUid = widget.note.uid;
    final created =
        DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ??
            DateTime.now();
    final body = row['body'] as String? ?? fallbackBody;

    await db.messagesDao.insertMessage(
      MessagesCompanion(
        id: Value(row['id'] as String),
        ownerUid: Value(me.uid),
        conversationId: Value(peerUid),
        senderUid: Value(me.uid),
        senderName: Value(me.displayName),
        type: const Value('text'),
        body: Value(body),
        metadataJson: Value(jsonEncode({'mediaUrl': row['media_key']})),
        replyToId: Value(row['reply_to_id'] as String?),
        deliveryStatus: const Value('sent'),
        createdAt: Value(created),
      ),
    );

    final existing = await db.chatsDao.getConversation(me.uid, peerUid);
    await db.chatsDao.upsertConversation(
      ConversationsCompanion(
        id: Value(peerUid),
        ownerUid: Value(me.uid),
        kind: const Value('direct'),
        title: Value(existing?.title ??
            peer?.privateNickname ??
            peer?.displayName ??
            widget.note.username),
        avatar: Value(existing?.avatar ?? peer?.avatar ?? '🦊'),
        lastMessagePreview: Value(body),
        lastMessageAt: Value(created),
        unreadCount: Value(existing?.unreadCount ?? 0),
        isPinned: Value(existing?.isPinned ?? false),
        isLocked: Value(existing?.isLocked ?? false),
      ),
    );
    await db.contactsDao.recordDailyActivity(me.uid, peerUid, created);
  }

  Widget _replyStatusLine() {
    final status = _replyStatus;
    if (status == null) return const SizedBox.shrink();
    final t = EditorialTokens.of(context);
    final failed = status == 'failed';
    final attention =
        failed || status == 'blocked' || status == 'not_friends' || status == 'sent_unsynced';
    final user = widget.note.username.toUpperCase();
    final label = switch (status) {
      'failed' => 'NOT SENT',
      'blocked' => 'NOT SENT. UNBLOCK @$user FIRST',
      'not_friends' => 'NOT SENT. ADD @$user AS A FRIEND TO REPLY',
      'sent_unsynced' => 'SENT TO @$user. NOT IN YOUR CHAT YET, OPEN THE CHAT TO SYNC',
      _ => 'SENT TO @$user',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w600,
              color: attention ? t.accent : t.inkFaint,
            ),
          ),
          if (failed) ...[
            const SizedBox(width: 10),
            InkWell(
              onTap: () => _sendReply(_lastReplyText),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'RETRY',
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w800,
                    decoration: TextDecoration.underline,
                    decorationColor: t.accent,
                    color: t.accent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = widget.note;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              UserAvatar(avatar: n.avatar, radius: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.displayName, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      '@${n.username} · ${_formatRelativeTime(n.createdAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: _liked ? Colors.red : null,
                ),
                onPressed: _toggleLike,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FlatSurfaceCard(
              color: _parseHexColor(n.bgColorHex, theme.colorScheme.surfaceContainerLow),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (n.hasMusic)
                    InkWell(
                      onTap: () {
                        if (n.songUrl.isNotEmpty) {
                          launchUrl(Uri.parse(n.songUrl), mode: LaunchMode.externalApplication);
                        }
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedAudioWaveform(
                            color: _parseHexColor(n.textColorHex, theme.colorScheme.onSurface),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '${n.songTitle} — ${n.songArtist}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _parseHexColor(n.textColorHex, theme.colorScheme.onSurface),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 14,
                            color: _parseHexColor(n.textColorHex, theme.colorScheme.onSurface),
                          ),
                        ],
                      ),
                    ),
                  if (n.hasMusic && n.text.isNotEmpty) const SizedBox(height: 8),
                  if (n.text.isNotEmpty)
                    Text(
                      n.text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: _parseHexColor(n.textColorHex, theme.colorScheme.onSurface),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: _quickEmojis
                .map(
                  (emoji) => InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _sendReply(emoji),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(emoji, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _replyCtrl,
                  decoration: InputDecoration(
                    hintText: 'Reply to @${n.username}...',
                  ),
                  onSubmitted: _sendReply,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.send_rounded),
                onPressed: _sendingReply ? null : () => _sendReply(_replyCtrl.text),
              ),
            ],
          ),
          _replyStatusLine(),
        ],
      ),
    );
  }
}

/// Bottom Sheet when tapping "Your note": shows text, audience badge, liked/viewed friends with quick DM icons,
/// plus "Leave a new note" & "Delete note".
class OwnNoteSheet extends ConsumerWidget {
  const OwnNoteSheet({
    super.key,
    required this.me,
    required this.note,
    required this.contactMap,
  });

  final LocalAccount me;
  final SocialNoteModel note;
  final Map<String, Contact> contactMap;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    LocalAccount me,
    SocialNoteModel note,
    Map<String, Contact> contactMap,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => OwnNoteSheet(me: me, note: note, contactMap: contactMap),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final audienceText = note.audience == 'close'
        ? 'Shared with Close Friends'
        : 'Shared with mutual friends';

    final interactionUids = {...note.likedBy, ...note.viewedBy}.toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: NoteThoughtBubble(
                avatar: me.avatar,
                labelBelow: audienceText,
                note: note,
                avatarRadius: 36,
              ),
            ),
            const SizedBox(height: 14),
            if (interactionUids.isNotEmpty) ...[
              Text(
                'Activity (${note.likedBy.length} likes · ${note.viewedBy.length} views)',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: interactionUids.length,
                  itemBuilder: (_, i) {
                    final uid = interactionUids[i];
                    final c = contactMap[uid];
                    final liked = note.likedBy.contains(uid);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: UserAvatar(avatar: c?.avatar ?? '🦊', radius: 20),
                      title: Text(c?.privateNickname ?? c?.displayName ?? uid),
                      subtitle: Text(liked ? '❤️ Liked your note' : '👁 Viewed'),
                      trailing: IconButton(
                        tooltip: 'Send message',
                        icon: const Icon(Icons.send_outlined, size: 20),
                        onPressed: () {
                          Navigator.of(context).pop();
                        },
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                NoteComposerSheet.show(context, ref, me, existing: note);
              },
              child: const Text('Leave a new note'),
            ),
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
              onPressed: () async {
                try {
                  await supabaseService.ensureInitialized();
                  await supabaseService.client.from('notes').delete().eq('author_id', me.uid);
                } catch (_) {}
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('Delete note'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Profile Header Avatar wrapper displaying the user's active Thought Bubble hovering above their profile avatar.
class ProfileNoteAvatar extends ConsumerWidget {
  const ProfileNoteAvatar({super.key, required this.me});
  final LocalAccount me;

  @override
  Future<SocialNoteModel?> _loadMyNote() async {
    try {
      await supabaseService.ensureInitialized();
      final row = await supabaseService.client
          .from('notes')
          .select()
          .eq('author_id', me.uid)
          .maybeSingle();
      if (row == null) return null;
      final parsed = SocialNoteModel.fromRow(Map<String, dynamic>.from(row));
      return parsed.isExpired ? null : parsed;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);

    return FutureBuilder<SocialNoteModel?>(
      future: _loadMyNote(),
      builder: (context, snap) {
        final activeNote = snap.data;

        return NoteThoughtBubble(
          avatar: me.avatar,
          labelBelow: '',
          note: activeNote,
          isOwnEmptyPlaceholder: activeNote == null,
          avatarRadius: 42,
          onTap: () async {
            final note = activeNote;
            if (note == null) {
              await NoteComposerSheet.show(context, ref, me);
            } else {
              final contacts = await db.contactsDao.watchContacts(me.uid).first;
              final map = {for (final c in contacts) c.peerUid: c};
              if (context.mounted) {
                await OwnNoteSheet.show(context, ref, me, note, map);
              }
            }
          },
        );
      },
    );
  }
}

/// The note bubble as one continuous silhouette: a rounded rectangle whose tail
/// grows out of the bottom edge, pointing at the avatar below. The path is
/// mirrored for Arabic instead of flipping the widget, so the text stays
/// readable.
class _NoteBubbleClipper extends CustomClipper<Path> {
  const _NoteBubbleClipper({required this.rtl});

  final bool rtl;

  static const double radius = 18;
  static const double tailHeight = 12;
  static const double tailWidth = 18;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height - tailHeight;
    final r = radius;
    final base = rtl ? w - 12 : 12.0;
    final tip = rtl ? w - 22 : 22.0;
    final farBase = rtl ? base - tailWidth : base + tailWidth;

    return Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(farBase, h)
      ..cubicTo(
        rtl ? farBase + tailWidth * 0.25 : farBase - tailWidth * 0.25,
        h + tailHeight * 0.6,
        tip,
        h + tailHeight * 0.5,
        tip,
        h + tailHeight,
      )
      ..cubicTo(tip, h + tailHeight * 0.3, base, h + tailHeight * 0.2, base, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
  }

  @override
  bool shouldReclip(_NoteBubbleClipper old) => old.rtl != rtl;
}

/// Fills, shadows and strokes the single note-bubble path, so the edge and the
/// shadow survive the clip. The tail height is part of the body padding, so no
/// text sits under the tail.
class _NoteBubbleSurfacePainter extends CustomPainter {
  const _NoteBubbleSurfacePainter({
    required this.clipper,
    required this.fill,
    required this.stroke,
    required this.shadowAlpha,
  });

  final _NoteBubbleClipper clipper;
  final Color fill;
  final Color stroke;
  final double shadowAlpha;

  @override
  void paint(Canvas canvas, Size size) {
    final path = clipper.getClip(size);
    canvas.drawShadow(path, Colors.black.withValues(alpha: shadowAlpha), 3, false);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = stroke,
    );
  }

  @override
  bool shouldRepaint(_NoteBubbleSurfacePainter old) =>
      old.fill != fill || old.stroke != stroke || old.shadowAlpha != shadowAlpha;
}
