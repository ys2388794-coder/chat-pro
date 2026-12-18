import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/supabase/supabase_service.dart';
import '../../../core/theme/dark_trust.dart';
import 'note_profiles.dart';
import '../../settings/settings_ui.dart' show tr;
import 'note_bubble.dart';
import 'note_pickers.dart';
import 'note_reactions.dart';
import 'note_services.dart';
import 'note_song_player.dart';
import 'note_spotify.dart';
import 'note_style.dart';

const int kNoteMaxChars = 60;

TextStyle _t(double size, {Color color = DarkTrust.text, FontWeight w = FontWeight.w400}) =>
    TextStyle(fontSize: size, color: color, fontWeight: w, height: 1.25);

/// Full-screen note composer: bubble above the avatar, tool chips for music,
/// place, GIF and emoji, the bubble style editor, audience and Share.
class NoteComposeScreen extends ConsumerStatefulWidget {
  const NoteComposeScreen({super.key, required this.me});
  final LocalAccount me;

  static Future<void> open(BuildContext context, LocalAccount me) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => NoteComposeScreen(me: me),
      ));

  @override
  ConsumerState<NoteComposeScreen> createState() => _NoteComposeScreenState();
}

class _NoteComposeScreenState extends ConsumerState<NoteComposeScreen> {
  final _text = TextEditingController();
  String _styleId = NoteStyles.defaultId;
  String _audience = 'mutual';
  int _closeCount = 0;
  NoteSong? _song;
  int _songStart = 0;
  NoteGif? _gif;
  String _emoji = '';
  String? _place;
  bool _placeBusy = false;
  bool _saving = false;
  bool _linkBusy = false;
  Timer? _linkDebounce;
  final _placeSvc = NotePlaceService();
  final _spotify = NoteSpotifyService();

  NoteBubbleStyle get _style => NoteStyles.byId(_styleId) ?? NoteStyles.defaultStyle;
  bool get _canShare =>
      !_saving &&
      (_text.text.trim().isNotEmpty || _song != null || _gif != null || _emoji.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextChanged);
    ref
        .read(appDatabaseProvider)
        .contactsDao
        .getCloseFriendUids(widget.me.uid)
        .then((v) {
      if (mounted) setState(() => _closeCount = v.length);
    });
  }

  @override
  void dispose() {
    _linkDebounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    setState(() {});
    _linkDebounce?.cancel();
    _linkDebounce = Timer(const Duration(milliseconds: 450), _takeSpotifyLink);
  }

  /// A Spotify link pasted into the note becomes the note's song: the link is
  /// taken out of the text and the song row shows its cover, title and artist.
  /// It reads Spotify's public preview for the link, so it needs no account.
  Future<void> _takeSpotifyLink() async {
    if (_linkBusy || _saving) return;
    final link = SpotifyLink.parse(_text.text);
    if (link == null) return;
    _linkBusy = true;
    try {
      final song = await _spotify.resolve(link);
      if (!mounted) return;
      if (song == null) {
        _toast(tr(context,
            ar: 'مقدرناش نقرا لينك Spotify ده. جرّب لينك أغنية تاني.',
            en: "Couldn't read that Spotify link. Try another song link."));
        return;
      }
      final rest = _text.text.replaceFirst(link.match, '').trim();
      // The pasted link carries the title and cover but no video, and a note
      // plays a video. One search for the same title fills it; if that fails
      // the song keeps its link and opens outside the app.
      final matched = await NoteMusicService(ref.read(supabaseServiceProvider))
          .findVideo(song.title, song.artist);
      if (!mounted) return;
      setState(() {
        _song = matched ?? song;
        _songStart = 0;
      });
      _text.value = TextEditingValue(
        text: rest,
        selection: TextSelection.collapsed(offset: rest.length),
      );
    } finally {
      _linkBusy = false;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Picking a song is two steps: the song, then the second it starts at. The
  /// second sheet plays the video, so the choice is made by ear.
  Future<void> _pickSong() async {
    FocusScope.of(context).unfocus();
    final s = await NoteMusicSheet.show(context);
    if (s == null || !mounted) return;
    final start = await showNoteSongSheet(context, song: s, pickStart: true);
    if (!mounted) return;
    setState(() {
      _song = s;
      _songStart = start ?? 0;
    });
  }

  Future<void> _editStart() async {
    final s = _song;
    if (s == null) return;
    FocusScope.of(context).unfocus();
    final start = await showNoteSongSheet(
      context,
      song: s,
      initialStart: _songStart,
      pickStart: true,
    );
    if (start != null && mounted) setState(() => _songStart = start);
  }

  Future<void> _pickGif() async {
    FocusScope.of(context).unfocus();
    final g = await NoteGifSheet.show(context);
    if (g != null && mounted) setState(() => _gif = g);
  }

  Future<void> _pickPlace() async {
    if (_placeBusy) return;
    setState(() => _placeBusy = true);
    try {
      final name = await _placeSvc.currentPlaceName();
      if (mounted) setState(() => _place = name);
    } on NotePlaceException catch (e) {
      _toast(switch (e.reason) {
        NotePlaceFailure.denied => tr(context,
            ar: 'محتاجين إذن اللوكيشن عشان نضيف مكانك.', en: 'Location permission is needed to add your place.'),
        NotePlaceFailure.deniedForever => tr(context,
            ar: 'إذن اللوكيشن مقفول. فعّله من إعدادات الجهاز.', en: 'Location permission is off. Turn it on in device settings.'),
        NotePlaceFailure.serviceOff => tr(context,
            ar: 'شغّل اللوكيشن في الجهاز الأول.', en: 'Turn on location on your device first.'),
        NotePlaceFailure.lookupFailed => tr(context,
            ar: 'مقدرناش نعرف اسم المكان. حاول تاني.', en: "Couldn't find your place name. Try again."),
      });
    } catch (e) {
      debugPrint('notes place: $e');
      _toast(tr(context, ar: 'مقدرناش نجيب مكانك.', en: "Couldn't get your location."));
    } finally {
      if (mounted) setState(() => _placeBusy = false);
    }
  }

  Future<void> _pickEmoji() async {
    FocusScope.of(context).unfocus();
    final e = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _EmojiSheet(current: _emoji),
    );
    if (e != null && mounted) setState(() => _emoji = e);
  }

  Future<void> _editStyle() async {
    FocusScope.of(context).unfocus();
    final picked = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => NoteStyleEditor(
        me: widget.me,
        text: _text.text,
        initialId: _styleId,
        emoji: _emoji,
      ),
    ));
    if (picked != null && mounted) setState(() => _styleId = picked);
  }

  Future<void> _pickAudience() async {
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _AudienceSheet(current: _audience, closeCount: _closeCount),
    );
    if (a != null && mounted) setState(() => _audience = a);
  }

  Future<void> _share() async {
    if (!_canShare) return;
    setState(() => _saving = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final close = _audience == 'close'
          ? await db.contactsDao.getCloseFriendUids(widget.me.uid)
          : <String>[];
      final now = DateTime.now().toUtc();
      final style = _style;
      final base = <String, dynamic>{
        'author_id': widget.me.uid,
        'text': _text.text.trim(),
        // Older builds read these two, so they stay filled.
        'bg_hex': NoteStyles.hexOf(style.fill),
        'text_hex': NoteStyles.hexOf(style.fg),
        'audience': _audience,
        'close_friend_uids': close,
        'song_title': _song?.title ?? '',
        'song_artist': _song?.artist ?? '',
        'music_url': _song == null
            ? ''
            : (_song!.playsInApp ? noteSongWatchUrl(_song!.videoId) : _song!.linkUrl),
        'liked_by': <String>[],
        'viewed_by': <String>[],
        'created_at': now.toIso8601String(),
        'expires_at': now.add(const Duration(hours: 24)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      };
      final extra = <String, dynamic>{
        'gif_url': _gif?.url,
        'gif_id': _gif?.id,
        'emoji': _emoji,
        'bubble_style': _styleId,
        'location_name': _place,
        'song_artwork_url': _song?.artworkUrl,
        'song_preview_url': _song?.previewUrl,
        'song_duration_s': _song?.durationS,
        'song_video_id': _song?.videoId ?? '',
        'song_start_s': _songStart,
      };
      await supabaseService.ensureInitialized();
      var degraded = false;
      try {
        await supabaseService.client.from('notes').upsert({...base, ...extra});
      } catch (e) {
        // The new columns are not on the server yet. Publish what the old shape
        // can hold, and say plainly what was left out.
        debugPrint('notes publish: full upsert failed, retrying old shape: $e');
        await supabaseService.client.from('notes').upsert(base);
        degraded = true;
      }
      // A new note starts with no reactions. The row is replaced, not deleted,
      // so the old note's reactions are cleared by hand.
      try {
        await supabaseService.client
            .from('note_reactions')
            .delete()
            .eq('note_author_id', widget.me.uid);
      } catch (_) {}
      NoteReactionsRepo.instance.forget(widget.me.uid);
      if (!mounted) return;
      if (degraded && (_gif != null || _place != null || _emoji.isNotEmpty || _styleId != NoteStyles.defaultId)) {
        _toast(tr(context,
            ar: 'النوت اتنشرت بالنص والأغنية بس. الـ GIF والمكان والإيموجي والستايل محتاجين تحديث في السيرفر.',
            en: 'Note posted with text and song only. GIF, place, emoji and style need a server update.'));
      }
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('notes publish failed: $e');
      if (mounted) {
        setState(() => _saving = false);
        _toast(tr(context, ar: 'النوت متنشرتش. حاول تاني.', en: 'Note was not posted. Try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final audienceLabel = _audience == 'close'
        ? tr(context, ar: 'الأصدقاء المقربين', en: 'Close friends')
        : tr(context, ar: 'شارك مع الأصدقاء', en: 'Share with friends');
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: const SizedBox(
                width: DarkTrust.minTapTarget,
                height: DarkTrust.minTapTarget,
                child: Icon(Icons.close_rounded, color: DarkTrust.text),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(children: [
                const SizedBox(height: 28),
                _bubbleAndAvatar(style),
                const SizedBox(height: 22),
                Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
                  _chip(Icons.music_note_rounded, tr(context, ar: 'أغنية', en: 'Music'), _pickSong),
                  _chip(Icons.place_outlined, _placeBusy ? '…' : tr(context, ar: 'مكان', en: 'Place'), _pickPlace),
                  _chip(Icons.gif_box_outlined, 'GIF', _pickGif),
                  _chip(Icons.emoji_emotions_outlined, tr(context, ar: 'إيموجي', en: 'Emoji'), _pickEmoji),
                ]),
                if (_place != null) ...[
                  const SizedBox(height: 16),
                  _placeChip(_place!),
                ],
                if (_text.text.length >= kNoteMaxChars - 10) ...[
                  const SizedBox(height: 14),
                  Text('${_text.text.length} / $kNoteMaxChars',
                      style: _t(12, color: DarkTrust.textTertiary)),
                ],
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(children: [
              Text(
                _place != null
                    ? tr(context,
                        ar: 'النوت هتظهر في المكان ده وفوق الإنبوكس لمدة 24 ساعة.',
                        en: 'Your note will be visible at this location and at the top of Inbox for 24 hours.')
                    : tr(context,
                        ar: 'النوت هتظهر فوق الإنبوكس لمدة 24 ساعة.',
                        en: 'Your note will be visible at the top of Inbox for 24 hours.'),
                textAlign: TextAlign.center,
                style: _t(12, color: DarkTrust.textTertiary).copyWith(height: 1.5),
              ),
              const SizedBox(height: 14),
              Row(children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _pickAudience,
                  child: SizedBox(
                    height: DarkTrust.minTapTarget,
                    child: Row(children: [
                      Icon(_audience == 'close' ? Icons.star_rounded : Icons.group_outlined,
                          size: 20,
                          color: _audience == 'close' ? DarkTrust.accent : DarkTrust.textSecondary),
                      const SizedBox(width: 8),
                      Text(audienceLabel, style: _t(14, w: FontWeight.w500)),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: DarkTrust.textSecondary),
                    ]),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _canShare ? _share : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: DarkTrust.minTapTarget,
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _canShare ? DarkTrust.accent : DarkTrust.accentGlow,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: DarkTrust.canvas))
                        : Text(tr(context, ar: 'مشاركة', en: 'Share'),
                            style: _t(15,
                                color: _canShare ? DarkTrust.canvas : DarkTrust.textMuted,
                                w: FontWeight.w500)),
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bubbleAndAvatar(NoteBubbleStyle style) {
    return Column(children: [
      // Here the bubble sits directly above the avatar and its tail points at it;
      // they do not overlap. (The tray overlaps them on purpose, in a Stack.)
      SizedBox(
        width: 240,
        child: Stack(clipBehavior: Clip.none, children: [
          NoteBubbleShell(
            style: style,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_song != null) _songRow(style),
              if (_song != null && _song!.playsInApp) ...[
                const SizedBox(height: 6),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _editStart,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.play_circle_outline_rounded,
                        size: 14, color: style.fg.withValues(alpha: 0.85)),
                    const SizedBox(width: 4),
                    Text(
                      tr(context,
                          ar: 'من ${noteSongStartLabel(_songStart)}',
                          en: 'From ${noteSongStartLabel(_songStart)}'),
                      style: _t(11.5, color: style.fg.withValues(alpha: 0.85)),
                    ),
                  ]),
                ),
              ],
              if (_song != null) const SizedBox(height: 8),
              TextField(
                controller: _text,
                autofocus: true,
                maxLines: null,
                textAlign: TextAlign.center,
                textInputAction: TextInputAction.done,
                inputFormatters: [LengthLimitingTextInputFormatter(kNoteMaxChars)],
                cursorColor: style.fg,
                style: _t(20, color: style.fg, w: FontWeight.w500),
                decoration: InputDecoration(
                  hintText: tr(context, ar: 'اكتب نوت…', en: 'Note…'),
                  hintStyle: _t(20, color: style.fg.withValues(alpha: 0.5), w: FontWeight.w500),
                  border: InputBorder.none,
                  isCollapsed: true,
                ),
              ),
              if (_gif != null) ...[
                const SizedBox(height: 10),
                _gifThumb(),
              ],
            ]),
          ),
          if (_emoji.isNotEmpty)
            PositionedDirectional(
              top: -10,
              start: -8,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DarkTrust.canvas,
                  shape: BoxShape.circle,
                  border: Border.all(color: DarkTrust.hairline),
                ),
                child: Text(_emoji, style: const TextStyle(fontSize: 19)),
              ),
            ),
        ]),
      ),
      Stack(clipBehavior: Clip.none, children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: DarkTrust.hairline, width: 1),
            ),
            child: NotePhotoAvatar(avatar: widget.me.avatar, radius: 52, emojiSize: 50),
          ),
          PositionedDirectional(
            end: -4,
            bottom: -4,
            child: GestureDetector(
              onTap: _editStyle,
              child: Container(
                width: DarkTrust.minTapTarget - 8,
                height: DarkTrust.minTapTarget - 8,
                decoration: BoxDecoration(
                  color: DarkTrust.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: DarkTrust.canvas, width: 2),
                ),
                child: const Icon(Icons.palette_outlined, size: 20, color: DarkTrust.accent),
              ),
            ),
          ),
        ]),
    ]);
  }

  Widget _songRow(NoteBubbleStyle style) {
    final s = _song!;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (s.artworkUrl.isNotEmpty)
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: CachedNetworkImage(imageUrl: s.artworkUrl, width: 28, height: 28, fit: BoxFit.cover),
        )
      else
        Icon(Icons.music_note_rounded, size: 18, color: style.fg),
      const SizedBox(width: 8),
      Flexible(
        child: Text('${s.title} · ${s.artist}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12.5, color: style.fg)),
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          _song = null;
          _songStart = 0;
        }),
        child: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Icon(Icons.close_rounded, size: 16, color: style.fg.withValues(alpha: 0.7)),
        ),
      ),
    ]);
  }

  Widget _gifThumb() {
    final g = _gif!;
    return Stack(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 110,
          child: AspectRatio(
            aspectRatio: g.width / g.height,
            child: CachedNetworkImage(imageUrl: g.url, fit: BoxFit.cover),
          ),
        ),
      ),
      Positioned(
        top: 4,
        right: 4,
        child: GestureDetector(
          onTap: () => setState(() => _gif = null),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: DarkTrust.canvas.withValues(alpha: 0.7), shape: BoxShape.circle),
            child: const Icon(Icons.close_rounded, size: 16, color: DarkTrust.text),
          ),
        ),
      ),
    ]);
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: DarkTrust.minTapTarget - 4,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: DarkTrust.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: DarkTrust.hairline),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 19, color: DarkTrust.accent),
          const SizedBox(width: 8),
          Text(label, style: _t(14, w: FontWeight.w500)),
        ]),
      ),
    );
  }

  Widget _placeChip(String name) {
    return Container(
      height: 40,
      padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
      decoration: BoxDecoration(color: DarkTrust.accentGlow, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.place_rounded, size: 17, color: DarkTrust.accent),
        const SizedBox(width: 8),
        Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14, color: DarkTrust.accent, w: FontWeight.w500))),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _place = null),
          child: const SizedBox(
            width: 36,
            height: 40,
            child: Icon(Icons.close_rounded, size: 16, color: DarkTrust.textSecondary),
          ),
        ),
      ]),
    );
  }
}

// ── Bubble style editor ─────────────────────────────────────────────────────

class NoteStyleEditor extends ConsumerStatefulWidget {
  const NoteStyleEditor({
    super.key,
    required this.me,
    required this.text,
    required this.initialId,
    required this.emoji,
  });
  final LocalAccount me;
  final String text;
  final String initialId;
  final String emoji;

  @override
  ConsumerState<NoteStyleEditor> createState() => _NoteStyleEditorState();
}

class _NoteStyleEditorState extends ConsumerState<NoteStyleEditor> {
  late String _id = widget.initialId;
  final _pages = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    final idx = NoteStyles.pages.indexWhere((p) => p.any((s) => s.id == widget.initialId));
    if (idx > 0) {
      _page = idx;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pages.hasClients) _pages.jumpToPage(idx);
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  NoteBubbleStyle get _style => NoteStyles.byId(_id) ?? NoteStyles.defaultStyle;

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final changed = _id != widget.initialId;
    final shown = widget.text.trim().isEmpty ? tr(context, ar: 'اكتب نوت…', en: 'Note…') : widget.text.trim();
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      appBar: AppBar(
        backgroundColor: DarkTrust.canvas,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: DarkTrust.text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(tr(context, ar: 'ستايل الفقاعة', en: 'Bubble style'), style: _t(16, w: FontWeight.w500)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 240,
                  child: Stack(clipBehavior: Clip.none, children: [
                    NoteBubbleShell(
                      style: style,
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
                      child: Text(shown,
                          textAlign: TextAlign.center,
                          style: _t(20, color: style.fg, w: FontWeight.w500)),
                    ),
                    if (widget.emoji.isNotEmpty)
                      PositionedDirectional(
                        top: -10,
                        start: -8,
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: DarkTrust.canvas,
                            shape: BoxShape.circle,
                            border: Border.all(color: DarkTrust.hairline),
                          ),
                          child: Text(widget.emoji, style: const TextStyle(fontSize: 19)),
                        ),
                      ),
                  ]),
                ),
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: DarkTrust.hairline),
                  ),
                  child: NotePhotoAvatar(avatar: widget.me.avatar, radius: 52, emojiSize: 50),
                ),
              ]),
            ),
          ),
          SizedBox(
            height: 56,
            child: PageView.builder(
              controller: _pages,
              itemCount: NoteStyles.pages.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, p) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final s in NoteStyles.pages[p])
                  GestureDetector(
                    onTap: () => setState(() => _id = s.id),
                    child: Container(
                      width: 48,
                      height: 48,
                      margin: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: s.gradient == null ? s.fill : null,
                        gradient: s.gradient,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: DarkTrust.hairline),
                      ),
                      foregroundDecoration: _id == s.id
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: DarkTrust.text, width: 2),
                            )
                          : null,
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < NoteStyles.pages.length; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _page ? DarkTrust.text : DarkTrust.hairline,
                ),
              ),
          ]),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GestureDetector(
              onTap: changed ? () => Navigator.of(context).pop(_id) : null,
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: changed ? DarkTrust.accent : DarkTrust.accentGlow,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Text(tr(context, ar: 'تطبيق', en: 'Apply'),
                    style: _t(15,
                        color: changed ? DarkTrust.canvas : DarkTrust.textMuted, w: FontWeight.w500)),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(NoteStyles.defaultId),
            child: SizedBox(
              height: DarkTrust.minTapTarget + 8,
              child: Center(
                child: Text(tr(context, ar: 'مسح', en: 'Clear'),
                    style: _t(15, color: DarkTrust.textSecondary, w: FontWeight.w500)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ── Small sheets ────────────────────────────────────────────────────────────

class _EmojiSheet extends StatelessWidget {
  const _EmojiSheet({required this.current});
  final String current;

  static const _emojis = [
    '😀', '😂', '🥹', '😍', '😎', '🥳', '😴', '🤔', '😤', '😭', '🙃', '😇',
    '🔥', '✨', '💯', '❤️', '💔', '🎉', '🎧', '🎶', '☕', '🍕', '🌙', '☀️',
    '🌧️', '❄️', '⚽', '🎮', '📚', '✈️', '🏠', '💸', '👑', '🙏', '👀', '💪',
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(color: DarkTrust.hairline, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final e in _emojis)
              GestureDetector(
                onTap: () => Navigator.of(context).pop(e),
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: e == current ? DarkTrust.accentGlow : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(e, style: const TextStyle(fontSize: 26)),
                ),
              ),
          ]),
          if (current.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(''),
              child: SizedBox(
                height: DarkTrust.minTapTarget,
                child: Center(
                  child: Text(tr(context, ar: 'شيل الإيموجي', en: 'Remove emoji'),
                      style: _t(14, color: DarkTrust.textSecondary, w: FontWeight.w500)),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _AudienceSheet extends StatelessWidget {
  const _AudienceSheet({required this.current, required this.closeCount});
  final String current;
  final int closeCount;

  @override
  Widget build(BuildContext context) {
    Widget row(String value, IconData icon, String title, String sub) {
      final on = current == value;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Icon(icon, size: 24, color: on ? DarkTrust.accent : DarkTrust.textSecondary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: _t(16, w: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(sub, style: _t(13, color: DarkTrust.textSecondary)),
              ]),
            ),
            Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                size: 22, color: on ? DarkTrust.accent : DarkTrust.textTertiary),
          ]),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(color: DarkTrust.hairline, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 14),
          row('mutual', Icons.group_outlined, tr(context, ar: 'الأصدقاء', en: 'Friends'),
              tr(context, ar: 'أصحابك المتبادلين', en: 'People you are friends with')),
          row(
            'close',
            Icons.star_rounded,
            tr(context, ar: 'الأصدقاء المقربين', en: 'Close friends'),
            closeCount == 0
                ? tr(context, ar: 'مفيش حد في القائمة لسه', en: 'Nobody on your list yet')
                : tr(context, ar: '$closeCount في القائمة', en: '$closeCount on your list'),
          ),
        ]),
      ),
    );
  }
}
