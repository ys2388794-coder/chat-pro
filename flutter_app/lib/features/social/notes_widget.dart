import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/net/fetch_timeout.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import 'notes/note_bubble.dart';
import 'notes/note_compose_screen.dart';
import 'notes/note_model.dart';
import 'notes/note_profiles.dart';
import 'notes/note_reactions.dart';
import 'notes/note_style.dart';
import 'notes/note_view_sheet.dart';
import '../settings/settings_ui.dart' show tr;

export 'notes/note_model.dart';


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


/// One tray slot: the avatar with its ring, and the note bubble stacked above it.
///
/// Z-order is the design here. The ring is drawn first and the bubble after it,
/// so the bubble's tail sits over the top of the ring on purpose. The fill is
/// opaque (see [NoteBubbleShell]), so the overlap looks the same for a one-word
/// note and a two-line one.
class NoteThoughtBubble extends StatelessWidget {
  const NoteThoughtBubble({
    super.key,
    required this.avatar,
    required this.labelBelow,
    this.note,
    this.isOwnEmptyPlaceholder = false,
    this.avatarRadius = 32,
    this.onTap,
    this.heartCount = 0,
    this.likedByMe = false,
    this.isOwn = false,
    this.seen = false,
  });

  final String avatar;
  final String labelBelow;
  final SocialNoteModel? note;
  final bool isOwnEmptyPlaceholder;
  final double avatarRadius;
  final VoidCallback? onTap;

  /// Reactions from other people, from [NoteReactionsRepo]. The sheet reads the
  /// same repo.
  final int heartCount;
  final bool likedByMe;
  final bool isOwn;
  final bool seen;

  @override
  Widget build(BuildContext context) {
    final n = note;
    final hasContent = n != null && !n.isExpired;
    final style = hasContent ? n.style : NoteStyles.byId(NoteStyles.defaultId)!;
    final close = hasContent && n.audience == 'close';
    final ringColor = !hasContent
        ? DarkTrust.hairline
        : seen && !isOwn
            ? DarkTrust.hairline
            : DarkTrust.accent;
    final ringWidth = close ? 2.5 : 1.5;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    final avatarCircle = Container(
      width: avatarRadius * 2,
      height: avatarRadius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: DarkTrust.surface,
        border: Border.all(color: ringColor, width: ringWidth),
      ),
      alignment: Alignment.center,
      // Close friends get a second ring, inset from the first.
      child: Container(
        decoration: close
            ? BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: DarkTrust.canvas, width: 2),
              )
            : null,
        // The shared avatar widget. A photo URL is a clipped image, an emoji is
        // text, an empty value is the silhouette. Nothing else is drawn here.
        child: NotePhotoAvatar(
          avatar: avatar,
          radius: avatarRadius - ringWidth - (close ? 2 : 0),
          backgroundColor: Colors.transparent,
          emojiSize: avatarRadius * 0.95,
        ),
      ),
    );

    Widget? prefix;
    if (hasContent) {
      if (n.emoji.isNotEmpty) {
        prefix = Text(n.emoji, style: const TextStyle(fontSize: 12));
      } else if (n.hasMusic) {
        prefix = AnimatedAudioWaveform(color: style.fg);
      } else if (n.hasGif) {
        prefix = Icon(Icons.gif_box_outlined, size: 13, color: style.fg);
      }
    }

    final bubble = hasContent
        ? NoteBubbleShell(
            style: style,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (n.hasMusic)
                Row(children: [
                  AnimatedAudioWaveform(color: style.fg),
                  const SizedBox(width: 5),
                  Expanded(
                    child: AutoScrollMarquee(
                      text: '${n.songTitle} · ${n.songArtist}',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: style.fg),
                    ),
                  ),
                ]),
              if (n.hasMusic && n.text.trim().isNotEmpty) const SizedBox(height: 2),
              if (n.text.trim().isNotEmpty)
                Text.rich(
                  TextSpan(children: [
                    if (!n.hasMusic && prefix != null && n.emoji.isNotEmpty)
                      TextSpan(text: '${n.emoji} '),
                    TextSpan(text: n.text),
                  ]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w500, color: style.fg),
                )
              else if (!n.hasMusic && n.hasGif)
                Icon(Icons.gif_rounded, size: 22, color: style.fg)
              else if (!n.hasMusic && n.emoji.isNotEmpty)
                Text(n.emoji, style: const TextStyle(fontSize: 20)),
            ]),
          )
        : NoteBubbleShell(
            style: NoteStyles.byId(NoteStyles.defaultId)!,
            child: Text(
              tr(context, ar: 'نوت...', en: 'Note...'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: DarkTrust.textTertiary, fontWeight: FontWeight.w500),
            ),
          );

    final showPill = hasContent && ((isOwn && heartCount > 0) || (!isOwn && likedByMe));
    final locationOff = hasContent && isOwn && !n.hasLocation;

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: (avatarRadius * 2) + 28,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: (avatarRadius * 2) + 38,
            child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
              // 1. The ring, at the back.
              avatarCircle,
              // 2. The bubble, in front. Its tail overlaps the ring by design.
              if (hasContent || isOwnEmptyPlaceholder)
                Positioned(top: 0, left: 2, right: 2, child: bubble),
              // 3. Heart pill, above everything else.
              if (showPill)
                PositionedDirectional(
                  end: 0,
                  bottom: avatarRadius * 2 - 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: DarkTrust.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: DarkTrust.hairline),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.favorite_rounded, size: 11, color: DarkTrust.accent),
                      if (isOwn) ...[
                        const SizedBox(width: 3),
                        Text('$heartCount',
                            style: const TextStyle(fontSize: 10.5, color: DarkTrust.text, fontWeight: FontWeight.w500)),
                      ],
                    ]),
                  ),
                ),
              if (locationOff)
                PositionedDirectional(
                  start: rtl ? null : 0,
                  end: rtl ? 0 : null,
                  bottom: 0,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: DarkTrust.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: DarkTrust.hairline),
                    ),
                    child: const Icon(Icons.location_off_outlined, size: 11, color: DarkTrust.textTertiary),
                  ),
                ),
            ]),
          ),
          if (labelBelow.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              labelBelow,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: DarkTrust.text, fontWeight: FontWeight.w500),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Horizontal scrollable Notes Tray placed at the top of `ChatListScreen`.
/// Bumped by a screen that wants the notes tray to re-fetch (the chat list's
/// pull-to-refresh). The tray owns its fetch, so a counter is all it needs.
final notesRefreshProvider = StateProvider<int>((_) => 0);

class NotesTray extends ConsumerStatefulWidget {
  const NotesTray({super.key, required this.me});

  /// Height of one tray slot. A bubble needs its fixed avatar block (2r + 38),
  /// a 4pt gap and one label line; the tray adds 4pt of padding above and below.
  static const double itemHeight = 132;

  final LocalAccount me;

  @override
  ConsumerState<NotesTray> createState() => _NotesTrayState();
}

class _TrayData {
  const _TrayData(this.notes, this.profiles);
  final List<SocialNoteModel> notes;
  final Map<String, NoteProfile> profiles;
}

class _NotesTrayState extends ConsumerState<NotesTray> {
  late Future<_TrayData> _future = _load();

  Future<_TrayData> _load() async {
    List<SocialNoteModel> notes = const [];
    try {
      await withFetchTimeout(supabaseService.ensureInitialized(), label: 'notes');
      final rows = await withFetchTimeout(
        supabaseService.client
            .from('notes')
            .select()
            .gt('expires_at', DateTime.now().toUtc().toIso8601String())
            .limit(40),
        label: 'notes',
      );
      notes = (rows as List)
          .map((r) => SocialNoteModel.fromRow(Map<String, dynamic>.from(r as Map)))
          .where((n) => !n.isExpired)
          .toList();
    } catch (_) {}
    // Live name and photo for every author. A note row has neither.
    final profiles = await withFetchTimeout(
      fetchNoteProfiles(notes.map((n) => n.uid)),
      label: 'notes',
    );
    await withFetchTimeout(
      NoteReactionsRepo.instance.load(
        notes.map((n) => n.uid),
        legacyLikedBy: {for (final n in notes) n.uid: n.likedBy},
      ),
      label: 'notes',
    );
    return _TrayData(notes, profiles);
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    // A pull on the chat list refreshes the tray too: the tray is part of that
    // list's content, and a stale note is the same failure as a stale chat.
    ref.listen<int>(notesRefreshProvider, (_, __) => _reload());
    final me = widget.me;
    final db = ref.watch(appDatabaseProvider);

    return StreamBuilder<List<Contact>>(
      stream: db.contactsDao.watchContacts(me.uid),
      builder: (context, contactSnap) {
        final contacts = contactSnap.data ?? [];
        final contactMap = {for (final c in contacts) c.peerUid: c};

        return FutureBuilder<_TrayData>(
          future: _future,
          builder: (context, snap) {
            final data = snap.data ?? const _TrayData([], {});
            final myNote = data.notes.where((n) => n.uid == me.uid).firstOrNull;
            final friendNotes = data.notes.where((n) {
              if (n.uid == me.uid) return false;
              if (!contactMap.containsKey(n.uid)) return false;
              if (n.audience == 'close' && !n.closeFriendUids.contains(me.uid)) return false;
              return true;
            }).toList();

            String avatarOf(String uid) {
              final live = data.profiles[uid]?.avatar ?? '';
              return live.isNotEmpty ? live : (contactMap[uid]?.avatar ?? '');
            }

            String nameOf(String uid) {
              final c = contactMap[uid];
              return c?.privateNickname ?? c?.displayName ?? data.profiles[uid]?.displayName ?? '';
            }

            return AnimatedBuilder(
              animation: NoteReactionsRepo.instance,
              builder: (context, _) {
                final repo = NoteReactionsRepo.instance;
                return SizedBox(
                  height: NotesTray.itemHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    itemCount: friendNotes.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return NoteThoughtBubble(
                          avatar: (data.profiles[me.uid]?.avatar ?? '').isNotEmpty
                              ? data.profiles[me.uid]!.avatar
                              : me.avatar,
                          labelBelow: tr(context, ar: 'نوتك', en: 'Your note'),
                          note: myNote,
                          isOwn: true,
                          heartCount: repo.count(me.uid),
                          isOwnEmptyPlaceholder: myNote == null,
                          onTap: () async {
                            if (myNote == null) {
                              await NoteComposeScreen.open(context, me);
                            } else {
                              await NoteViewSheet.show(context,
                                  me: me,
                                  note: myNote,
                                  displayName: nameOf(me.uid),
                                  avatar: avatarOf(me.uid).isNotEmpty ? avatarOf(me.uid) : me.avatar,
                                  contactMap: contactMap);
                            }
                            if (mounted) _reload();
                          },
                        );
                      }

                      final fNote = friendNotes[index - 1];
                      final label = nameOf(fNote.uid);
                      return NoteThoughtBubble(
                        avatar: avatarOf(fNote.uid),
                        labelBelow: label,
                        note: fNote,
                        likedByMe: repo.reactedBy(fNote.uid, me.uid),
                        seen: fNote.viewedBy.contains(me.uid),
                        onTap: () => NoteViewSheet.show(context,
                            me: me,
                            note: fNote,
                            displayName: label,
                            avatar: avatarOf(fNote.uid),
                            contactMap: contactMap),
                      );
                    },
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Kept so existing callers (the profile screen's "add note" button) keep
/// compiling. It opens the new compose screen; `existing` no longer applies,
/// because composing a note always replaces the current one.
class NoteComposerSheet {
  const NoteComposerSheet._();
  static Future<void> show(BuildContext context, WidgetRef ref, LocalAccount me, {SocialNoteModel? existing}) =>
      NoteComposeScreen.open(context, me);
}

/// The avatar with the user's own note on top, used on the profile screen.
class ProfileNoteAvatar extends ConsumerWidget {
  const ProfileNoteAvatar({super.key, required this.me});
  final LocalAccount me;

  Future<SocialNoteModel?> _loadMyNote() async {
    try {
      await supabaseService.ensureInitialized();
      final row = await supabaseService.client.from('notes').select().eq('author_id', me.uid).maybeSingle();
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
          isOwn: true,
          isOwnEmptyPlaceholder: activeNote == null,
          avatarRadius: 42,
          onTap: () async {
            final note = activeNote;
            if (note == null) {
              await NoteComposeScreen.open(context, me);
            } else {
              final contacts = await db.contactsDao.watchContacts(me.uid).first;
              final map = {for (final c in contacts) c.peerUid: c};
              if (context.mounted) {
                await NoteViewSheet.show(context,
                    me: me, note: note, displayName: '', avatar: me.avatar, contactMap: map);
              }
            }
          },
        );
      },
    );
  }
}
