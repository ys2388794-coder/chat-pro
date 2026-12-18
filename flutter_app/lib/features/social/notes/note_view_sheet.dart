import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/db/app_database.dart';
import '../../../core/supabase/supabase_service.dart';
import '../../../core/theme/dark_trust.dart';
import '../../settings/settings_ui.dart' show tr;
import 'note_bubble.dart';
import 'note_compose_screen.dart';
import 'note_model.dart';
import 'note_profiles.dart';
import 'note_reactions.dart';
import 'note_replies.dart';
import 'note_reply.dart';
import 'note_services.dart';
import 'note_song_player.dart';
import 'note_spotify.dart';

/// Opens a note's song outside the app, for the songs that have no video: a
/// Spotify link goes to the Spotify app first and to the web page if the app is
/// not installed; anything else opens as before.
Future<void> _openSong(String url) async {
  final ref = SpotifyLink.parse(url);
  if (ref != null) {
    await openSpotifyLink(
        ref, (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));
    return;
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

TextStyle _t(double size, {Color color = DarkTrust.text, FontWeight w = FontWeight.w400}) =>
    TextStyle(fontSize: size, color: color, fontWeight: w, height: 1.25);

String noteAge(DateTime dt) {
  final d = DateTime.now().difference(dt);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  return '1d';
}

/// The sheet behind a tap on a note. On a friend's note: the note, a heart, and
/// a reply. On his own: the note, who reacted with a reply control per person,
/// Leave a new note, and Delete note.
///
/// Reaction rows and the heart state come from [NoteReactionsRepo], the same
/// source the tray pill reads, so they cannot disagree.
class NoteViewSheet extends ConsumerStatefulWidget {
  const NoteViewSheet({
    super.key,
    required this.me,
    required this.note,
    required this.displayName,
    required this.avatar,
    required this.contactMap,
  });

  final LocalAccount me;
  final SocialNoteModel note;
  final String displayName;
  final String avatar;
  final Map<String, Contact> contactMap;

  static Future<void> show(
    BuildContext context, {
    required LocalAccount me,
    required SocialNoteModel note,
    required String displayName,
    required String avatar,
    required Map<String, Contact> contactMap,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => NoteViewSheet(
        me: me,
        note: note,
        displayName: displayName,
        avatar: avatar,
        contactMap: contactMap,
      ),
    );
  }

  @override
  ConsumerState<NoteViewSheet> createState() => _NoteViewSheetState();
}

class _NoteViewSheetState extends ConsumerState<NoteViewSheet> {
  final _replyCtrl = TextEditingController();
  bool _sending = false;
  String? _status; // sent | sent_unsynced | failed | blocked
  Map<String, NoteProfile> _profiles = const {};

  bool get _own => widget.note.uid == widget.me.uid;

  @override
  void initState() {
    super.initState();
    final repo = NoteReactionsRepo.instance;
    repo.load([widget.note.uid], legacyLikedBy: {widget.note.uid: widget.note.likedBy}).then((_) async {
      final ids = repo.reactors(widget.note.uid).map((r) => r.userId);
      final p = await fetchNoteProfiles(ids);
      if (mounted) setState(() => _profiles = p);
    });
    if (!_own) _recordView();
    if (_own) _loadReplies();
  }

  /// Replies on my own note, with the repliers' current names and photos.
  Future<void> _loadReplies() async {
    final repo = NoteRepliesRepo.instance;
    await repo.load([widget.note.uid]);
    final ids = repo.repliesOf(widget.note.uid).map((r) => r.userId).toSet();
    if (ids.isEmpty) return;
    final p = await fetchNoteProfiles(ids);
    if (mounted) setState(() => _profiles = {..._profiles, ...p});
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  /// Best effort, as before. Under the auth migration only note_set_flag can
  /// write viewed_by, so go through it.
  /// Plays the note's song here, from the second the author chose. A song with
  /// no video (a pasted link the server could not match) opens outside instead.
  Future<void> _playNoteSong(SocialNoteModel n) async {
    if (n.songVideoId.isNotEmpty) {
      await showNoteSongSheet(
        context,
        song: NoteSong(
          id: n.songVideoId,
          videoId: n.songVideoId,
          title: n.songTitle,
          artist: n.songArtist,
          durationS: n.songDurationS,
          artworkUrl: n.songArtworkUrl,
          linkUrl: n.songUrl,
        ),
        initialStart: n.songStartS,
      );
      return;
    }
    if (n.songUrl.isEmpty) return;
    await _openSong(n.songUrl);
  }

  Future<void> _recordView() async {
    try {
      await supabaseService.ensureInitialized();
      await supabaseService.client.rpc('note_set_flag', params: {
        'p_author': widget.note.uid,
        'p_column': 'viewed_by',
        'p_add': true,
      });
    } catch (_) {}
  }

  String _snippet() => widget.note.text.isNotEmpty ? '"${widget.note.text}"' : '🎵 ${widget.note.songTitle}';

  Future<void> _reply({
    required String peerUid,
    required String peerName,
    required String body,
    String? noteReplyBody,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _status = null;
    });
    final r = await sendNoteReply(
      ref: ref,
      me: widget.me,
      peerUid: peerUid,
      peerFallbackName: peerName,
      body: body,
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _status = switch (r) {
        NoteReplyResult.sent => 'sent',
        NoteReplyResult.sentUnsynced => 'sent_unsynced',
        NoteReplyResult.blocked => 'blocked',
        NoteReplyResult.notFriends => 'not_friends',
        NoteReplyResult.failed => 'failed',
      };
      if (r == NoteReplyResult.sent || r == NoteReplyResult.sentUnsynced) _replyCtrl.clear();
    });
    // The chat message is the delivery; this is the copy that sits on the note
    // so its author can read replies there. If it fails, the reply was still
    // sent, so nothing is rolled back and the person is not told otherwise.
    final onNote = noteReplyBody?.trim() ?? '';
    if (onNote.isNotEmpty &&
        (r == NoteReplyResult.sent || r == NoteReplyResult.sentUnsynced)) {
      try {
        await NoteRepliesRepo.instance
            .add(noteAuthorId: widget.note.uid, userId: widget.me.uid, body: onNote);
      } catch (e) {
        debugPrint('note reply sent to chat but not saved on the note: $e');
      }
    }
  }

  Future<void> _toggleHeart() async {
    try {
      await NoteReactionsRepo.instance.toggle(widget.note.uid, widget.me.uid);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(context, ar: 'التفاعل متسجلش. حاول تاني.', en: 'Reaction not saved. Try again.'))));
      }
    }
  }

  Future<void> _replyToReactor(String uid, String name) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: DarkTrust.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, ar: 'رد على $name', en: 'Reply to $name'), style: _t(16, w: FontWeight.w500)),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              cursorColor: DarkTrust.accent,
              style: _t(15),
              decoration: InputDecoration(
                hintText: tr(context, ar: 'اكتب رسالة', en: 'Write a message'),
                hintStyle: _t(15, color: DarkTrust.textTertiary),
                filled: true,
                fillColor: DarkTrust.canvas,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
              ),
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
            const SizedBox(height: 14),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: GestureDetector(
                onTap: () => Navigator.of(ctx).pop(ctrl.text),
                child: Container(
                  height: DarkTrust.minTapTarget,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: DarkTrust.accent, borderRadius: BorderRadius.circular(24)),
                  child: Text(tr(context, ar: 'إرسال', en: 'Send'),
                      style: _t(15, color: DarkTrust.canvas, w: FontWeight.w500)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    ctrl.dispose();
    final clean = text?.trim() ?? '';
    if (clean.isEmpty || !mounted) return;
    await _reply(
      peerUid: uid,
      peerName: name,
      body: 'About my note (${_snippet()}):\n$clean',
    );
  }

  Future<void> _delete() async {
    try {
      await supabaseService.ensureInitialized();
      await supabaseService.client.from('notes').delete().eq('author_id', widget.me.uid);
      NoteReactionsRepo.instance.forget(widget.me.uid);
      NoteRepliesRepo.instance.forget(widget.me.uid);
    } catch (e) {
      debugPrint('notes delete failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(context, ar: 'النوت متحذفتش. حاول تاني.', en: 'Note was not deleted. Try again.'))));
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  String _nameFor(String uid) {
    final c = widget.contactMap[uid];
    return c?.privateNickname ?? c?.displayName ?? _profiles[uid]?.displayName ?? '';
  }

  String _avatarFor(String uid) {
    final live = _profiles[uid]?.avatar ?? '';
    if (live.isNotEmpty) return live;
    return widget.contactMap[uid]?.avatar ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final style = n.style;
    final audience = n.audience == 'close'
        ? tr(context, ar: 'الأصدقاء المقربين', en: 'Close friends')
        : tr(context, ar: 'الأصدقاء', en: 'Friends');
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 10, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: DarkTrust.hairline, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: SizedBox(
              width: 240,
              child: Stack(clipBehavior: Clip.none, children: [
                NoteBubbleShell(
                  style: style,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (n.hasMusic)
                      GestureDetector(
                        onTap: () => _playNoteSong(n),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (n.songArtworkUrl.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: CachedNetworkImage(
                                  imageUrl: n.songArtworkUrl, width: 32, height: 32, fit: BoxFit.cover),
                            )
                          else
                            Icon(Icons.music_note_rounded, size: 18, color: style.fg),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text('${n.songTitle} · ${n.songArtist}',
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(13, color: style.fg)),
                          ),
                          if (n.songVideoId.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.play_circle_fill_rounded,
                                size: 18, color: style.fg.withValues(alpha: 0.8)),
                          ],
                        ]),
                      ),
                    if (n.hasMusic && (n.text.isNotEmpty || n.hasGif)) const SizedBox(height: 8),
                    if (n.text.isNotEmpty)
                      Text(n.text,
                          textAlign: TextAlign.center, style: _t(20, color: style.fg, w: FontWeight.w500)),
                    if (n.hasGif) ...[
                      if (n.text.isNotEmpty) const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CachedNetworkImage(imageUrl: n.gifUrl, height: 120, fit: BoxFit.cover),
                      ),
                    ],
                  ]),
                ),
                if (n.emoji.isNotEmpty)
                  PositionedDirectional(
                    top: -10,
                    start: -8,
                    child: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: DarkTrust.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: DarkTrust.hairline),
                      ),
                      child: Text(n.emoji, style: const TextStyle(fontSize: 19)),
                    ),
                  ),
              ]),
            ),
          ),
          Center(child: NotePhotoAvatar(avatar: widget.avatar, radius: 36, emojiSize: 36)),
          const SizedBox(height: 12),
          Center(
            child: Text(_own ? tr(context, ar: 'نوتك', en: 'Your note') : widget.displayName,
                style: _t(16, w: FontWeight.w500)),
          ),
          const SizedBox(height: 4),
          Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(n.audience == 'close' ? Icons.star_rounded : Icons.group_outlined,
                  size: 15, color: DarkTrust.textTertiary),
              const SizedBox(width: 6),
              Text('$audience · ${noteAge(n.createdAt)}', style: _t(12.5, color: DarkTrust.textTertiary)),
            ]),
          ),
          if (n.hasLocation) ...[
            const SizedBox(height: 8),
            Center(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.place_rounded, size: 15, color: DarkTrust.accent),
                const SizedBox(width: 6),
                Flexible(child: Text(n.locationName, style: _t(13, color: DarkTrust.accent))),
              ]),
            ),
          ],
          const SizedBox(height: 18),
          if (_own) ..._ownBody(context) else ..._friendBody(context),
        ]),
      ),
    );
  }

  List<Widget> _friendBody(BuildContext context) {
    final n = widget.note;
    return [
      AnimatedBuilder(
        animation: NoteReactionsRepo.instance,
        builder: (_, __) {
          final liked = NoteReactionsRepo.instance.reactedBy(n.uid, widget.me.uid);
          return GestureDetector(
            onTap: _toggleHeart,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              height: DarkTrust.minTapTarget,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: 24, color: liked ? DarkTrust.accent : DarkTrust.textSecondary),
                const SizedBox(width: 8),
                Text(liked ? tr(context, ar: 'عجبك', en: 'Liked') : tr(context, ar: 'إعجاب', en: 'Like'),
                    style: _t(14, w: FontWeight.w500, color: liked ? DarkTrust.accent : DarkTrust.text)),
              ]),
            ),
          );
        },
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _replyCtrl,
            cursorColor: DarkTrust.accent,
            style: _t(15),
            onSubmitted: (v) => _sendFriend(v),
            decoration: InputDecoration(
              hintText: tr(context, ar: 'رد على ${widget.displayName}', en: 'Reply to ${widget.displayName}'),
              hintStyle: _t(15, color: DarkTrust.textTertiary),
              filled: true,
              fillColor: DarkTrust.canvas,
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _sending ? null : () => _sendFriend(_replyCtrl.text),
          child: const SizedBox(
            width: DarkTrust.minTapTarget,
            height: DarkTrust.minTapTarget,
            child: Icon(Icons.send_rounded, size: 22, color: DarkTrust.accent),
          ),
        ),
      ]),
      _statusLine(context, widget.note.uid, widget.displayName),
    ];
  }

  void _sendFriend(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    _reply(
      peerUid: widget.note.uid,
      peerName: widget.displayName,
      body: 'Replied to your note (${_snippet()}):\n$clean',
      noteReplyBody: clean,
    );
  }

  Widget _statusLine(BuildContext context, String peerUid, String name) {
    final s = _status;
    if (s == null) return const SizedBox.shrink();
    final bad = s != 'sent';
    final label = switch (s) {
      'sent' => tr(context, ar: 'اتبعتت', en: 'Sent'),
      'blocked' => tr(context, ar: 'متبعتتش. شيل الحظر الأول.', en: 'Not sent. Unblock this person first.'),
      'not_friends' => tr(context, ar: 'متبعتتش. ضيفه كصديق الأول عشان ترد.', en: 'Not sent. Add them as a friend to reply.'),
      'sent_unsynced' => tr(context, ar: 'اتبعتت. افتح الشات عشان تظهر عندك.', en: 'Sent. Open the chat to see it on your side.'),
      _ => tr(context, ar: 'متبعتتش.', en: 'Not sent.'),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(label, style: _t(12.5, color: bad ? DarkTrust.danger : DarkTrust.textSecondary)),
    );
  }

  List<Widget> _ownBody(BuildContext context) {
    return [
      AnimatedBuilder(
        animation: NoteRepliesRepo.instance,
        builder: (_, __) => NoteRepliesSection(
          replies: NoteRepliesRepo.instance.repliesOf(widget.note.uid),
          nameFor: _nameFor,
          avatarFor: _avatarFor,
          onOpen: (r) => _replyToReactor(r.userId, _nameFor(r.userId)),
        ),
      ),
      AnimatedBuilder(
        animation: NoteReactionsRepo.instance,
        builder: (_, __) {
          final rows = NoteReactionsRepo.instance.reactors(widget.note.uid);
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: Text(tr(context, ar: 'لسه حد مفاعلش على نوتك.', en: 'No reactions yet.'),
                    style: _t(13, color: DarkTrust.textTertiary)),
              ),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${tr(context, ar: 'التفاعلات', en: 'Reactions')} · ${rows.length}',
                style: _t(12, color: DarkTrust.textTertiary, w: FontWeight.w500)),
            const SizedBox(height: 4),
            for (final r in rows)
              Container(
                height: 62,
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: DarkTrust.hairlineSoft))),
                child: Row(children: [
                  Stack(clipBehavior: Clip.none, children: [
                    NotePhotoAvatar(avatar: _avatarFor(r.userId), radius: 22, emojiSize: 22),
                    PositionedDirectional(
                      end: -3,
                      bottom: -3,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: DarkTrust.accent,
                          shape: BoxShape.circle,
                          border: Border.all(color: DarkTrust.surface, width: 2),
                        ),
                        child: const Icon(Icons.favorite_rounded, size: 9, color: DarkTrust.canvas),
                      ),
                    ),
                  ]),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      _nameFor(r.userId).isEmpty ? tr(context, ar: 'مستخدم', en: 'User') : _nameFor(r.userId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(15, w: FontWeight.w500),
                    ),
                  ),
                  if (r.createdAt.millisecondsSinceEpoch > 0)
                    Text(noteAge(r.createdAt), style: _t(11.5, color: DarkTrust.textTertiary)),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _sending ? null : () => _replyToReactor(r.userId, _nameFor(r.userId)),
                    child: const SizedBox(
                      width: DarkTrust.minTapTarget,
                      height: DarkTrust.minTapTarget,
                      child: Icon(Icons.send_outlined, size: 22, color: DarkTrust.textSecondary),
                    ),
                  ),
                ]),
              ),
          ]);
        },
      ),
      _statusLine(context, '', ''),
      const SizedBox(height: 16),
      GestureDetector(
        onTap: () {
          final nav = Navigator.of(context);
          nav.pop();
          NoteComposeScreen.open(nav.context, widget.me);
        },
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: DarkTrust.accent, borderRadius: BorderRadius.circular(26)),
          child: Text(tr(context, ar: 'اكتب نوت جديدة', en: 'Leave a new note'),
              style: _t(15, color: DarkTrust.canvas, w: FontWeight.w500)),
        ),
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _delete,
        child: SizedBox(
          height: DarkTrust.minTapTarget + 8,
          child: Center(
            child: Text(tr(context, ar: 'احذف النوت', en: 'Delete note'),
                style: _t(15, color: DarkTrust.danger, w: FontWeight.w500)),
          ),
        ),
      ),
    ];
  }
}
