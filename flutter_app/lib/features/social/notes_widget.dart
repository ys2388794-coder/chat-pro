import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';
import 'notes_model.dart';
import 'notes_repository.dart';

export 'notes_model.dart';
export 'notes_repository.dart';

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

String _formatRelativeTime(DateTime dt, {DateTime? now}) {
  final clock = (now ?? DateTime.now()).toUtc();
  final diff = clock.difference(dt.toUtc());
  if (diff.inMinutes < 1) return 'now';
  if (diff.inHours < 1) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  return '1d';
}

String _formatExpiryRemaining(SocialNoteModel note, {DateTime? now}) {
  final remaining = note.timeRemainingAt(now ?? DateTime.now());
  if (remaining == Duration.zero) return 'Expired';
  if (remaining.inHours >= 1) return '${remaining.inHours}h left';
  if (remaining.inMinutes >= 1) return '${remaining.inMinutes}m left';
  return '<1m left';
}

/// Animated 3-bar audio waveform (`|||`) shown when a Note has a music track attached.
class AnimatedAudioWaveform extends StatefulWidget {
  const AnimatedAudioWaveform({
    super.key,
    required this.color,
    this.animate = true,
  });

  final Color color;
  final bool animate;

  @override
  State<AnimatedAudioWaveform> createState() => _AnimatedAudioWaveformState();
}

class _AnimatedAudioWaveformState extends State<AnimatedAudioWaveform>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 650),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = !widget.animate || MediaQuery.disableAnimationsOf(context);
    final ctrl = _ctrl;
    if (disabled || ctrl == null) {
      return SizedBox(
        width: 14,
        height: 14,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [_bar(7), _bar(11), _bar(6)],
        ),
      );
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, __) {
        final t = ctrl.value;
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
class _AutoScrollMarquee extends StatefulWidget {
  const _AutoScrollMarquee({
    required this.text,
    required this.style,
    this.animate = true,
  });

  final String text;
  final TextStyle style;
  final bool animate;

  @override
  State<_AutoScrollMarquee> createState() => _AutoScrollMarqueeState();
}

class _AutoScrollMarqueeState extends State<_AutoScrollMarquee> {
  final _scrollCtrl = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !MediaQuery.disableAnimationsOf(context)) {
          _startScroll();
        }
      });
    }
  }

  void _startScroll() {
    _timer = Timer.periodic(const Duration(milliseconds: 45), (_) {
      if (!_scrollCtrl.hasClients) return;
      final max = _scrollCtrl.position.maxScrollExtent;
      if (max <= 0) return;
      final next = _scrollCtrl.offset + 1.2;
      if (next >= max) {
        _scrollCtrl.jumpTo(0);
      } else {
        _scrollCtrl.jumpTo(next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return SingleChildScrollView(
      controller: _scrollCtrl,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        '${widget.text}    •    ${widget.text}',
        style: widget.style,
        maxLines: 1,
      ),
    );
  }
}

/// Flat Material 3 Thought Bubble floating above a circular Avatar,
/// complete with two descending circular tail dots connecting to the avatar.
class NoteThoughtBubble extends StatelessWidget {
  const NoteThoughtBubble({
    super.key,
    required this.avatar,
    required this.labelBelow,
    this.note,
    this.isOwnEmptyPlaceholder = false,
    this.avatarRadius = 32,
    this.now,
    this.animate = true,
    this.onTap,
  });

  final String avatar;
  final String labelBelow;
  final SocialNoteModel? note;
  final bool isOwnEmptyPlaceholder;
  final double avatarRadius;
  final DateTime? now;
  final bool animate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final clock = now ?? DateTime.now();

    final defaultBg = isDark ? const Color(0xFF242B3B) : Colors.white;
    final defaultFg = theme.colorScheme.onSurface;

    final hasContent = note != null && !note!.isExpiredAt(clock);
    final isCloseFriends =
        hasContent && note!.audience == NoteAudience.closeFriends;

    final bgColor = hasContent
        ? _parseHexColor(note!.bgColorHex, defaultBg)
        : defaultBg;
    final fgColor = hasContent
        ? _parseHexColor(note!.textColorHex, defaultFg)
        : defaultFg;
    final borderColor =
        isDark ? const Color(0xFF333D52) : const Color(0xFFE0E4EB);

    final ringColor = isCloseFriends
        ? AppTheme.accentGreen
        : theme.colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: (avatarRadius * 2) + 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: (avatarRadius * 2) + 42,
              child: Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [
                  // Circular Avatar with flat Material 3 ring when active.
                  Container(
                    padding: EdgeInsets.all(hasContent ? 2.5 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: hasContent
                          ? Border.all(color: ringColor, width: 2.5)
                          : null,
                    ),
                    child: Container(
                      width: avatarRadius * 2,
                      height: avatarRadius * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.surfaceContainerHigh,
                        border: Border.all(color: borderColor, width: 1),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        avatar,
                        style: TextStyle(fontSize: avatarRadius * 0.92),
                      ),
                    ),
                  ),

                  // Close-friends star indicator badge on the avatar.
                  if (isCloseFriends)
                    Positioned(
                      right: 10,
                      bottom: 2,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: AppTheme.accentGreen,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.scaffoldBackgroundColor,
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(
                          Icons.star_rounded,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),

                  // Floating Thought Bubble + Descending Tail Dots.
                  if (hasContent || isOwnEmptyPlaceholder)
                    Positioned(
                      top: 0,
                      left: 2,
                      right: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: borderColor, width: 1),
                            ),
                            child: hasContent
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (note!.hasMusic) ...[
                                        Row(
                                          children: [
                                            AnimatedAudioWaveform(
                                              color: fgColor,
                                              animate: animate,
                                            ),
                                            const SizedBox(width: 5),
                                            Expanded(
                                              child: _AutoScrollMarquee(
                                                text: note!.song!.displayLabel,
                                                animate: animate,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: fgColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (note!.text.trim().isNotEmpty)
                                          const SizedBox(height: 2),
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
                          // Two descending circular tail dots connecting bubble to avatar.
                          Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: bgColor,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: borderColor, width: 1),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 22, top: 1),
                            child: Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: BoxDecoration(
                                color: bgColor,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: borderColor, width: 1),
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
  const NotesTray({
    super.key,
    required this.me,
    this.contactsOverride,
    this.now,
    this.animate = true,
  });

  final LocalAccount me;

  /// Optional override for widget tests (skips SQLite contact stream when set).
  final List<Contact>? contactsOverride;

  /// Optional clock override for deterministic expiry testing.
  final DateTime? now;

  /// Controls waveform/marquee animation (set false in deterministic widget tests).
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final override = contactsOverride;
    if (override != null) {
      return _buildWithContacts(context, ref, override);
    }
    final db = ref.watch(appDatabaseProvider);
    return StreamBuilder<List<Contact>>(
      stream: db.contactsDao.watchContacts(me.uid),
      builder: (context, contactSnap) {
        return _buildWithContacts(context, ref, contactSnap.data ?? const []);
      },
    );
  }

  Widget _buildWithContacts(
    BuildContext context,
    WidgetRef ref,
    List<Contact> contacts,
  ) {
    // Watching the refresh trigger reloads notes whenever one is posted, liked, replied to, or deleted.
    final refreshTick = ref.watch(notesRefreshTriggerProvider);
    final repo = ref.watch(notesRepositoryProvider);
    final clock = now ?? DateTime.now();

    final contactMap = {for (final c in contacts) c.peerUid: c};
    final localContactIds = contactMap.keys.toSet();

    return FutureBuilder<List<SocialNoteModel>>(
      key: ValueKey('notes-tray-$refreshTick-${me.uid}'),
      future: repo.fetchActiveNotes(
        viewerClerkUserId: me.uid,
        localContactClerkUserIds: localContactIds,
        now: clock,
      ),
      builder: (context, notesSnap) {
        final activeNotes = (notesSnap.data ?? const <SocialNoteModel>[])
            .where((n) => !n.isExpiredAt(clock))
            .toList();

        final myNote =
            activeNotes.where((n) => n.clerkUserId == me.uid).firstOrNull;
        final friendNotes =
            activeNotes.where((n) => n.clerkUserId != me.uid).toList();

        return SizedBox(
          key: const Key('notes_tray'),
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            itemCount: friendNotes.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                return NoteThoughtBubble(
                  key: const Key('note_bubble_own'),
                  avatar: me.avatar,
                  labelBelow: 'Your note',
                  note: myNote,
                  isOwnEmptyPlaceholder: myNote == null,
                  now: clock,
                  animate: animate,
                  onTap: () {
                    if (myNote == null) {
                      NoteComposerSheet.show(
                        context,
                        ref,
                        me,
                        now: now,
                        animate: animate,
                      );
                    } else {
                      OwnNoteSheet.show(
                        context,
                        ref,
                        me,
                        myNote,
                        contactMap,
                        now: now,
                        animate: animate,
                      );
                    }
                  },
                );
              }

              final fNote = friendNotes[index - 1];
              final c = contactMap[fNote.clerkUserId];
              final label =
                  c?.privateNickname ?? c?.displayName ?? fNote.displayName;

              return NoteThoughtBubble(
                key: Key('note_bubble_${fNote.clerkUserId}'),
                avatar: c?.avatar ?? fNote.avatar,
                labelBelow: label,
                note: fNote,
                now: clock,
                animate: animate,
                onTap: () => FriendNoteSheet.show(
                  context,
                  ref,
                  me,
                  fNote,
                  label,
                  now: now,
                  animate: animate,
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Interactive Flat Material 3 Note Composer Bottom Sheet:
///  - Strict 60-character limit with live counter
///  - Custom bubble background & text colors (presets + custom swatches)
///  - Optional song attachment (free iTunes search + manual entry)
///  - Audience selector: Mutuals vs Close Friends
class NoteComposerSheet extends ConsumerStatefulWidget {
  const NoteComposerSheet({
    super.key,
    required this.me,
    this.existing,
    this.now,
    this.animate = true,
  });

  final LocalAccount me;
  final SocialNoteModel? existing;
  final DateTime? now;
  final bool animate;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    LocalAccount me, {
    SocialNoteModel? existing,
    DateTime? now,
    bool animate = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => NoteComposerSheet(
        me: me,
        existing: existing,
        now: now,
        animate: animate,
      ),
    );
  }

  @override
  ConsumerState<NoteComposerSheet> createState() => _NoteComposerSheetState();
}

class _NoteComposerSheetState extends ConsumerState<NoteComposerSheet> {
  late final TextEditingController _textCtrl;
  final _musicQueryCtrl = TextEditingController();
  final _manualTitleCtrl = TextEditingController();
  final _manualArtistCtrl = TextEditingController();

  String _bgColorHex = '#FFFFFF';
  String _textColorHex = '#111827';
  NoteAudience _audience = NoteAudience.mutuals;
  String _songTitle = '';
  String _songArtist = '';
  String _songUrl = '';
  bool _searchingMusic = false;
  bool _showManualSong = false;
  bool _showCustomColors = false;
  List<Map<String, String>> _musicResults = [];
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _textCtrl = TextEditingController(
      text: existing != null
          ? NoteValidation.truncateToLimit(existing.text)
          : '',
    );
    if (existing != null) {
      _bgColorHex = existing.bgColorHex;
      _textColorHex = existing.textColorHex;
      _audience = existing.audience;
      _songTitle = existing.songTitle;
      _songArtist = existing.songArtist;
      _songUrl = existing.songUrl;
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _musicQueryCtrl.dispose();
    _manualTitleCtrl.dispose();
    _manualArtistCtrl.dispose();
    super.dispose();
  }

  /// Free iTunes Search API (no API key required, $0) to attach real song metadata.
  Future<void> _searchSongs(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _searchingMusic = true);
    try {
      final uri = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeComponent(query.trim())}&media=music&limit=6',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final items = (body['results'] as List<dynamic>? ?? []);
        if (mounted) {
          setState(() {
            _musicResults = items.map((e) {
              final map = e as Map<String, dynamic>;
              final track = map['trackName'] as String? ?? 'Unknown Track';
              final artist = map['artistName'] as String? ?? 'Artist';
              final ytSearch = Uri.encodeComponent('$track $artist');
              return {
                'title': track,
                'artist': artist,
                'url': 'https://music.youtube.com/search?q=$ytSearch',
              };
            }).toList();
          });
        }
      }
    } catch (_) {
      // Network unavailable — manual entry remains available.
    } finally {
      if (mounted) setState(() => _searchingMusic = false);
    }
  }

  void _attachManualSong() {
    final title = _manualTitleCtrl.text.trim();
    final artist = _manualArtistCtrl.text.trim();
    if (title.isEmpty) return;
    final query = Uri.encodeComponent(
      artist.isEmpty ? title : '$title $artist',
    );
    setState(() {
      _songTitle = title;
      _songArtist = artist;
      _songUrl = 'https://music.youtube.com/search?q=$query';
      _showManualSong = false;
      _errorText = null;
      _manualTitleCtrl.clear();
      _manualArtistCtrl.clear();
    });
  }

  Future<void> _publishNote() async {
    final song = _songTitle.trim().isNotEmpty
        ? NoteSong(title: _songTitle, artist: _songArtist, url: _songUrl)
        : null;
    final validationError = NoteValidation.validateNoteInput(
      text: _textCtrl.text,
      song: song,
    );
    if (validationError != null) {
      setState(() => _errorText = validationError);
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      await ref.read(notesRepositoryProvider).upsertNote(
            clerkUserId: widget.me.uid,
            username: widget.me.username,
            displayName: widget.me.displayName,
            avatar: widget.me.avatar,
            text: _textCtrl.text.trim(),
            bgColorHex: _bgColorHex,
            textColorHex: _textColorHex,
            audience: _audience,
            song: song,
            now: widget.now,
          );
      ref.read(notesRefreshTriggerProvider.notifier).state++;
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = e.toString());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clock = widget.now ?? DateTime.now();
    final charCount = NoteValidation.charCount(_textCtrl.text);
    final overLimit = charCount > NoteValidation.maxTextLength;

    final previewNote = SocialNoteModel(
      id: widget.existing?.id ?? 'preview',
      clerkUserId: widget.me.uid,
      username: widget.me.username,
      displayName: widget.me.displayName,
      avatar: widget.me.avatar,
      text: _textCtrl.text,
      bgColorHex: _bgColorHex,
      textColorHex: _textColorHex,
      audience: _audience,
      createdAt: clock,
      expiresAt: clock.add(NoteValidation.noteTtl),
      songTitle: _songTitle,
      songArtist: _songArtist,
      songUrl: _songUrl,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'New Note (24h)',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                FilledButton(
                  key: const Key('note_composer_share_btn'),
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
                now: clock,
                animate: widget.animate,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('note_composer_text_field'),
              controller: _textCtrl,
              maxLength: NoteValidation.maxTextLength,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              inputFormatters: [
                LengthLimitingTextInputFormatter(NoteValidation.maxTextLength),
              ],
              onChanged: (_) => setState(() => _errorText = null),
              decoration: InputDecoration(
                hintText: 'Share a thought (up to 60 chars)...',
                errorText: _errorText,
                counterText: '',
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: Text(
                '$charCount/${NoteValidation.maxTextLength}',
                key: const Key('note_composer_char_count'),
                textAlign: TextAlign.end,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: overLimit
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Bubble Style Presets + Custom Colour toggle
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: NoteColorPreset.presets.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final preset = NoteColorPreset.presets[i];
                        final selected = preset.bgHex == _bgColorHex &&
                            preset.textHex == _textColorHex;
                        return ChoiceChip(
                          label: Text(preset.label),
                          selected: selected,
                          onSelected: (_) => setState(() {
                            _bgColorHex = preset.bgHex;
                            _textColorHex = preset.textHex;
                          }),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: const Key('note_composer_custom_color_toggle'),
                  tooltip: 'Custom colors',
                  icon: Icon(
                    _showCustomColors
                        ? Icons.palette_rounded
                        : Icons.palette_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _showCustomColors = !_showCustomColors),
                ),
              ],
            ),
            if (_showCustomColors) ...[
              const SizedBox(height: 8),
              FlatSurfaceCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bubble color',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hex in NoteColorPreset.customBgSwatches)
                          _ColorSwatchDot(
                            key: Key('note_bg_swatch_$hex'),
                            hex: hex,
                            selected: _bgColorHex.toUpperCase() == hex,
                            onTap: () => setState(() => _bgColorHex = hex),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Text color',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hex in NoteColorPreset.customTextSwatches)
                          _ColorSwatchDot(
                            key: Key('note_fg_swatch_$hex'),
                            hex: hex,
                            selected: _textColorHex.toUpperCase() == hex,
                            onTap: () => setState(() => _textColorHex = hex),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            // Optional Song Attachment Section
            if (_songTitle.isNotEmpty)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                tileColor: theme.colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(Icons.music_note_rounded),
                title: Text(
                  _songTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: _songArtist.isNotEmpty
                    ? Text(
                        _songArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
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
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('note_composer_manual_song_toggle'),
                  onPressed: () =>
                      setState(() => _showManualSong = !_showManualSong),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: Text(
                    _showManualSong ? 'Hide manual song' : 'Type song manually',
                  ),
                ),
              ),
              if (_showManualSong)
                FlatSurfaceCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('note_composer_song_title_field'),
                        controller: _manualTitleCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Song title',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('note_composer_song_artist_field'),
                        controller: _manualArtistCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Artist (optional)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        key: const Key('note_composer_attach_song_btn'),
                        onPressed: _attachManualSong,
                        child: const Text('Attach song'),
                      ),
                    ],
                  ),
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
                    _errorText = null;
                  }),
                ),
            ],
            const SizedBox(height: 12),
            // Audience Selector: Mutuals vs Close Friends
            SegmentedButton<NoteAudience>(
              segments: const [
                ButtonSegment<NoteAudience>(
                  value: NoteAudience.mutuals,
                  icon: Icon(Icons.people_alt_outlined),
                  label: Text('Mutuals'),
                ),
                ButtonSegment<NoteAudience>(
                  value: NoteAudience.closeFriends,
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

class _ColorSwatchDot extends StatelessWidget {
  const _ColorSwatchDot({
    super.key,
    required this.hex,
    required this.selected,
    required this.onTap,
  });

  final String hex;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _parseHexColor(hex, Colors.white);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 3 : 1.2,
          ),
        ),
      ),
    );
  }
}

/// Bottom Sheet when tapping a Friend's Note:
/// shows note bubble, optional song link, likes (count + likers + heart toggle),
/// replies list, quick emoji reactions, and direct 1:1 reply routing to the author's chat.
class FriendNoteSheet extends ConsumerStatefulWidget {
  const FriendNoteSheet({
    super.key,
    required this.me,
    required this.note,
    required this.displayName,
    this.now,
    this.animate = true,
  });

  final LocalAccount me;
  final SocialNoteModel note;
  final String displayName;
  final DateTime? now;
  final bool animate;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    LocalAccount me,
    SocialNoteModel note,
    String displayName, {
    DateTime? now,
    bool animate = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FriendNoteSheet(
        me: me,
        note: note,
        displayName: displayName,
        now: now,
        animate: animate,
      ),
    );
  }

  @override
  ConsumerState<FriendNoteSheet> createState() => _FriendNoteSheetState();
}

class _FriendNoteSheetState extends ConsumerState<FriendNoteSheet> {
  final _replyCtrl = TextEditingController();
  late List<NoteLike> _likes;
  late List<NoteReply> _replies;
  late bool _liked;
  bool _sendingReply = false;

  static const _quickEmojis = ['❤️', '😂', '🔥', '😮', '👏', '🥹'];

  @override
  void initState() {
    super.initState();
    _likes = List<NoteLike>.from(widget.note.likes);
    _replies = List<NoteReply>.from(widget.note.replies);
    _liked = widget.note.isLikedBy(widget.me.uid);
    unawaited(_refreshActivity());
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshActivity() async {
    try {
      final repo = ref.read(notesRepositoryProvider);
      final freshLikes = await repo.fetchLikes(widget.note.id);
      final freshReplies = await repo.fetchReplies(widget.note.id);
      if (!mounted) return;
      setState(() {
        if (freshLikes.isNotEmpty || _likes.isEmpty) {
          _likes = freshLikes;
          _liked = _likes.any((l) => l.clerkUserId == widget.me.uid);
        }
        if (freshReplies.isNotEmpty || _replies.isEmpty) {
          _replies = freshReplies;
        }
      });
    } catch (_) {}
  }

  Future<void> _toggleLike() async {
    final repo = ref.read(notesRepositoryProvider);
    final currentSnapshot = widget.note.copyWith(likes: _likes);
    final nowLiked = await repo.toggleLike(
      note: currentSnapshot,
      likerClerkUserId: widget.me.uid,
      likerDisplayName: widget.me.displayName,
      likerUsername: widget.me.username,
      likerAvatar: widget.me.avatar,
    );
    if (!mounted) return;
    setState(() {
      _liked = nowLiked;
      if (nowLiked) {
        if (!_likes.any((l) => l.clerkUserId == widget.me.uid)) {
          _likes = [
            NoteLike(
              id: '${widget.note.id}_${widget.me.uid}',
              noteId: widget.note.id,
              clerkUserId: widget.me.uid,
              displayName: widget.me.displayName,
              username: widget.me.username,
              avatar: widget.me.avatar,
              createdAt: (widget.now ?? DateTime.now()).toUtc(),
            ),
            ..._likes,
          ];
        }
      } else {
        _likes = _likes.where((l) => l.clerkUserId != widget.me.uid).toList();
      }
    });
    ref.read(notesRefreshTriggerProvider.notifier).state++;
  }

  Future<void> _sendReply(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || _sendingReply) return;

    setState(() => _sendingReply = true);
    try {
      final result = await ref.read(notesRepositoryProvider).replyToNote(
            note: widget.note,
            replierClerkUserId: widget.me.uid,
            replierDisplayName: widget.me.displayName,
            replierUsername: widget.me.username,
            replierAvatar: widget.me.avatar,
            replyText: clean,
            now: widget.now,
          );
      _replyCtrl.clear();
      ref.read(notesRefreshTriggerProvider.notifier).state++;

      if (!mounted) return;
      final openChat = ref.read(openDirectChatProvider);
      final navigator = Navigator.of(context);
      final parentContext = navigator.context;
      navigator.pop();
      await openChat(
        parentContext,
        peerClerkUserId: result.targetPeerClerkUserId,
        title: widget.displayName,
        avatar: widget.note.avatar,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send reply: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingReply = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = widget.note;
    final clock = widget.now ?? DateTime.now();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  child: Text(n.avatar, style: const TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (n.audience == NoteAudience.closeFriends) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.accentGreen
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Close Friends',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentGreen,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        '@${n.username} · ${_formatRelativeTime(n.createdAt, now: clock)} · ${_formatExpiryRemaining(n, now: clock)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('note_like_button'),
                  tooltip: _liked ? 'Unlike note' : 'Like note',
                  icon: Icon(
                    _liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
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
                color: _parseHexColor(
                  n.bgColorHex,
                  theme.colorScheme.surfaceContainerLow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (n.hasMusic)
                      InkWell(
                        onTap: () {
                          if (n.songUrl.isNotEmpty) {
                            launchUrl(
                              Uri.parse(n.songUrl),
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedAudioWaveform(
                              color: _parseHexColor(
                                n.textColorHex,
                                theme.colorScheme.onSurface,
                              ),
                              animate: widget.animate,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                n.song!.displayLabel,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _parseHexColor(
                                    n.textColorHex,
                                    theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 14,
                              color: _parseHexColor(
                                n.textColorHex,
                                theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (n.hasMusic && n.text.isNotEmpty)
                      const SizedBox(height: 8),
                    if (n.text.isNotEmpty)
                      Text(
                        n.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: _parseHexColor(
                            n.textColorHex,
                            theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Likes summary & list
            Container(
              key: const Key('note_likes_section'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.favorite_rounded,
                          size: 16, color: Colors.red),
                      const SizedBox(width: 6),
                      Text(
                        _likes.length == 1
                            ? '1 like'
                            : '${_likes.length} likes',
                        key: const Key('note_like_count'),
                        style: theme.textTheme.labelLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  if (_likes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final like in _likes.take(8))
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: Text(
                              like.avatar.isNotEmpty ? like.avatar : '🦊',
                            ),
                            label: Text(
                              like.displayName.isNotEmpty
                                  ? like.displayName
                                  : (like.username.isNotEmpty
                                      ? '@${like.username}'
                                      : like.clerkUserId),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Replies section
            Container(
              key: const Key('note_replies_section'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _replies.length == 1
                        ? '1 reply'
                        : '${_replies.length} replies',
                    style: theme.textTheme.labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  if (_replies.isEmpty)
                    Text(
                      'No replies yet — reply below to message @${n.username} in 1:1 chat.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 150),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _replies.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final r = _replies[i];
                          final name = r.displayName.isNotEmpty
                              ? r.displayName
                              : (r.username.isNotEmpty
                                  ? '@${r.username}'
                                  : r.clerkUserId);
                          return FlatSurfaceCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            radius: 12,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.avatar.isNotEmpty ? r.avatar : '🦊',
                                  style: const TextStyle(fontSize: 18),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$name · ${_formatRelativeTime(r.createdAt, now: clock)}',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(r.body),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _quickEmojis
                  .map(
                    (emoji) => InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _sendingReply ? null : () => _sendReply(emoji),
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
                    key: const Key('note_reply_field'),
                    controller: _replyCtrl,
                    decoration: InputDecoration(
                      hintText: 'Reply to @${n.username}...',
                    ),
                    onSubmitted: _sendReply,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const Key('note_reply_send_btn'),
                  icon: const Icon(Icons.send_rounded),
                  onPressed:
                      _sendingReply ? null : () => _sendReply(_replyCtrl.text),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom Sheet when tapping "Your note": shows note preview, audience badge,
/// expiry countdown, likes list, replies list (tap to jump to 1:1 chat),
/// plus "Leave a new note" & "Delete note".
class OwnNoteSheet extends ConsumerStatefulWidget {
  const OwnNoteSheet({
    super.key,
    required this.me,
    required this.note,
    required this.contactMap,
    this.now,
    this.animate = true,
  });

  final LocalAccount me;
  final SocialNoteModel note;
  final Map<String, Contact> contactMap;
  final DateTime? now;
  final bool animate;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    LocalAccount me,
    SocialNoteModel note,
    Map<String, Contact> contactMap, {
    DateTime? now,
    bool animate = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => OwnNoteSheet(
        me: me,
        note: note,
        contactMap: contactMap,
        now: now,
        animate: animate,
      ),
    );
  }

  @override
  ConsumerState<OwnNoteSheet> createState() => _OwnNoteSheetState();
}

class _OwnNoteSheetState extends ConsumerState<OwnNoteSheet> {
  late List<NoteLike> _likes;
  late List<NoteReply> _replies;

  @override
  void initState() {
    super.initState();
    _likes = List<NoteLike>.from(widget.note.likes);
    _replies = List<NoteReply>.from(widget.note.replies);
    unawaited(_refreshActivity());
  }

  Future<void> _refreshActivity() async {
    try {
      final repo = ref.read(notesRepositoryProvider);
      final freshLikes = await repo.fetchLikes(widget.note.id);
      final freshReplies = await repo.fetchReplies(widget.note.id);
      if (!mounted) return;
      setState(() {
        if (freshLikes.isNotEmpty || _likes.isEmpty) _likes = freshLikes;
        if (freshReplies.isNotEmpty || _replies.isEmpty) {
          _replies = freshReplies;
        }
      });
    } catch (_) {}
  }

  Future<void> _openChatWith(String peerClerkUserId, String name, String avatar) async {
    final openChat = ref.read(openDirectChatProvider);
    final navigator = Navigator.of(context);
    final parentContext = navigator.context;
    navigator.pop();
    await openChat(
      parentContext,
      peerClerkUserId: peerClerkUserId,
      title: name,
      avatar: avatar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clock = widget.now ?? DateTime.now();
    final audienceText =
        '${widget.note.audience.sharedLabel} · ${_formatExpiryRemaining(widget.note, now: clock)}';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: NoteThoughtBubble(
                  avatar: widget.me.avatar,
                  labelBelow: '',
                  note: widget.note,
                  avatarRadius: 36,
                  now: clock,
                  animate: widget.animate,
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  audienceText,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: widget.note.audience == NoteAudience.closeFriends
                        ? AppTheme.accentGreen
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Likes section
              Container(
                key: const Key('note_likes_section'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Likes (${_likes.length})',
                      key: const Key('note_like_count'),
                      style: theme.textTheme.labelLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    if (_likes.isEmpty)
                      Text(
                        'No likes yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _likes.length,
                          itemBuilder: (_, i) {
                            final like = _likes[i];
                            final c = widget.contactMap[like.clerkUserId];
                            final name = c?.privateNickname ??
                                c?.displayName ??
                                (like.displayName.isNotEmpty
                                    ? like.displayName
                                    : like.clerkUserId);
                            final avatar = c?.avatar ??
                                (like.avatar.isNotEmpty ? like.avatar : '🦊');
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(child: Text(avatar)),
                              title: Text(name),
                              subtitle: const Text('❤️ Liked your note'),
                              trailing: IconButton(
                                tooltip: 'Open 1:1 chat',
                                icon:
                                    const Icon(Icons.send_outlined, size: 20),
                                onPressed: () =>
                                    _openChatWith(like.clerkUserId, name, avatar),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Replies section
              Container(
                key: const Key('note_replies_section'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Replies (${_replies.length})',
                      style: theme.textTheme.labelLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    if (_replies.isEmpty)
                      Text(
                        'No replies yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _replies.length,
                          itemBuilder: (_, i) {
                            final reply = _replies[i];
                            final c = widget.contactMap[reply.clerkUserId];
                            final name = c?.privateNickname ??
                                c?.displayName ??
                                (reply.displayName.isNotEmpty
                                    ? reply.displayName
                                    : reply.clerkUserId);
                            final avatar = c?.avatar ??
                                (reply.avatar.isNotEmpty ? reply.avatar : '🦊');
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(child: Text(avatar)),
                              title: Text(name),
                              subtitle: Text(reply.body),
                              trailing: IconButton(
                                tooltip: 'Reply in 1:1 chat',
                                icon:
                                    const Icon(Icons.chat_bubble_outline, size: 20),
                                onPressed: () => _openChatWith(
                                  reply.clerkUserId,
                                  name,
                                  avatar,
                                ),
                              ),
                              onTap: () => _openChatWith(
                                reply.clerkUserId,
                                name,
                                avatar,
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('own_note_edit_btn'),
                onPressed: () {
                  Navigator.of(context).pop();
                  NoteComposerSheet.show(
                    context,
                    ref,
                    widget.me,
                    existing: widget.note,
                    now: widget.now,
                    animate: widget.animate,
                  );
                },
                child: const Text('Leave a new note'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('own_note_delete_btn'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () async {
                  await ref.read(notesRepositoryProvider).deleteNote(
                        clerkUserId: widget.me.uid,
                        noteId: widget.note.id,
                      );
                  ref.read(notesRefreshTriggerProvider.notifier).state++;
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Delete note'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profile Header Avatar wrapper displaying the user's active Thought Bubble
/// hovering above their profile avatar.
class ProfileNoteAvatar extends ConsumerWidget {
  const ProfileNoteAvatar({
    super.key,
    required this.me,
    this.now,
    this.animate = true,
  });

  final LocalAccount me;
  final DateTime? now;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final refreshTick = ref.watch(notesRefreshTriggerProvider);
    final repo = ref.watch(notesRepositoryProvider);
    final db = ref.watch(appDatabaseProvider);
    final clock = now ?? DateTime.now();

    return FutureBuilder<SocialNoteModel?>(
      key: ValueKey('profile-note-$refreshTick-${me.uid}'),
      future: repo.fetchUserNote(clerkUserId: me.uid, now: clock),
      builder: (context, snap) {
        final activeNote =
            snap.data != null && !snap.data!.isExpiredAt(clock) ? snap.data : null;

        return NoteThoughtBubble(
          avatar: me.avatar,
          labelBelow: '',
          note: activeNote,
          isOwnEmptyPlaceholder: activeNote == null,
          avatarRadius: 42,
          now: clock,
          animate: animate,
          onTap: () async {
            if (activeNote == null) {
              await NoteComposerSheet.show(
                context,
                ref,
                me,
                now: now,
                animate: animate,
              );
            } else {
              final contacts = await db.contactsDao.watchContacts(me.uid).first;
              final map = {for (final c in contacts) c.peerUid: c};
              if (context.mounted) {
                await OwnNoteSheet.show(
                  context,
                  ref,
                  me,
                  activeNote,
                  map,
                  now: now,
                  animate: animate,
                );
              }
            }
          },
        );
      },
    );
  }
}
