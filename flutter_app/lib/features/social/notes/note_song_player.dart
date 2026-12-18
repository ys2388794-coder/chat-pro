import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/theme/dark_trust.dart';
import '../../settings/settings_ui.dart' show tr;
import 'note_services.dart';

// ── The song itself: a YouTube video, played inside the note ────────────────
// The note stores the video id and the second playback starts at. Search and
// trending come from the `music-search` Edge Function, so the YouTube key stays
// on the server; this file only ever handles the public video id.

/// A YouTube id is 11 characters of [A-Za-z0-9_-]. Anything else is dropped
/// rather than put into a URL the player would load.
String noteSongSafeVideoId(String videoId) {
  final id = videoId.trim();
  return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ? id : '';
}

/// The link kept on the note as its song link: what opens when the in-app
/// player cannot run (no WebView, no connection).
String noteSongWatchUrl(String videoId) {
  final id = noteSongSafeVideoId(videoId);
  return id.isEmpty ? '' : 'https://music.youtube.com/watch?v=$id';
}

/// The page the in-app player loads: the embed for [videoId], starting at
/// [startS]. Autoplay is on because the person already tapped the song.
String noteSongEmbedUrl(String videoId, {int startS = 0}) {
  final id = noteSongSafeVideoId(videoId);
  if (id.isEmpty) return '';
  final start = startS > 0 ? startS : 0;
  return Uri.https('www.youtube-nocookie.com', '/embed/$id', {
    'start': '$start',
    'autoplay': '1',
    'playsinline': '1',
    'rel': '0',
    'modestbranding': '1',
  }).toString();
}

/// Keeps a chosen start inside the song: never negative, never past its end.
int noteSongClampStart(int seconds, int? durationS) {
  if (seconds <= 0) return 0;
  final length = durationS ?? 0;
  if (length > 0 && seconds >= length) return length - 1;
  return seconds;
}

/// 0:07, 3:42, 1:02:05.
String noteSongStartLabel(int seconds) {
  final total = seconds < 0 ? 0 : seconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Lets the sheet move the player to the second the slider landed on.
class NoteSongPlayerHandle {
  _NoteSongPlayerState? _state;

  Future<void> seekTo(int seconds) async {
    await _state?.seekTo(seconds);
  }
}

/// The video, embedded in the note. The YouTube controls stay on it, so play,
/// pause and the scrub bar are the ones people already know.
class NoteSongPlayer extends StatefulWidget {
  const NoteSongPlayer({
    super.key,
    required this.videoId,
    this.startS = 0,
    this.handle,
  });

  final String videoId;
  final int startS;
  final NoteSongPlayerHandle? handle;

  @override
  State<NoteSongPlayer> createState() => _NoteSongPlayerState();
}

class _NoteSongPlayerState extends State<NoteSongPlayer> {
  WebViewController? _controller;

  @override
  void initState() {
    super.initState();
    widget.handle?._state = this;
    _open(widget.startS);
  }

  @override
  void dispose() {
    if (widget.handle?._state == this) widget.handle?._state = null;
    super.dispose();
  }

  void _open(int startS) {
    final url = noteSongEmbedUrl(widget.videoId, startS: startS);
    if (url.isEmpty) return;
    var controller = _controller;
    if (controller == null) {
      controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(DarkTrust.canvas);
      _controller = controller;
      setState(() {});
    }
    controller.loadRequest(Uri.parse(url));
  }

  /// The player is cross-origin, so the page is reloaded at the new second
  /// instead of reaching into the iframe from script.
  Future<void> seekTo(int seconds) async {
    final controller = _controller;
    final url = noteSongEmbedUrl(widget.videoId, startS: seconds);
    if (controller == null || url.isEmpty) return;
    try {
      await controller.loadRequest(Uri.parse(url));
    } catch (e) {
      debugPrint('notes song: seek failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: controller == null
            ? const ColoredBox(color: DarkTrust.canvas)
            : WebViewWidget(controller: controller),
      ),
    );
  }
}

/// Opens the song inside the app.
///
/// With [pickStart] the slider chooses the second the note will start at and
/// the sheet returns it (null when it was dismissed). Without it the song just
/// plays from [initialStart], which is what opening someone else's note does.
Future<int?> showNoteSongSheet(
  BuildContext context, {
  required NoteSong song,
  int initialStart = 0,
  bool pickStart = false,
  Widget Function(String videoId, int startS)? playerBuilder,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DarkTrust.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => NoteSongSheet(
      song: song,
      initialStart: initialStart,
      pickStart: pickStart,
      playerBuilder: playerBuilder,
    ),
  );
}

TextStyle _t(double size, {Color color = DarkTrust.text, FontWeight w = FontWeight.w400}) =>
    TextStyle(fontSize: size, color: color, fontWeight: w, height: 1.25);

class NoteSongSheet extends StatefulWidget {
  const NoteSongSheet({
    super.key,
    required this.song,
    this.initialStart = 0,
    this.pickStart = false,
    this.playerBuilder,
  });

  final NoteSong song;
  final int initialStart;
  final bool pickStart;

  /// Replaces the embedded video. Only a test uses this: the platform view
  /// cannot be built outside a real app, and everything else in the sheet is
  /// worth testing.
  final Widget Function(String videoId, int startS)? playerBuilder;

  @override
  State<NoteSongSheet> createState() => _NoteSongSheetState();
}

class _NoteSongSheetState extends State<NoteSongSheet> {
  final NoteSongPlayerHandle _player = NoteSongPlayerHandle();
  late int _start;

  /// A song whose length the server could not read still gets a usable slider;
  /// 10 minutes covers every track and music video worth attaching.
  double get _max => (widget.song.durationS ?? 0) > 0
      ? (widget.song.durationS!).toDouble()
      : 600;

  @override
  void initState() {
    super.initState();
    _start = noteSongClampStart(widget.initialStart, widget.song.durationS);
  }

  void _seek(double value) {
    final s = noteSongClampStart(value.round(), widget.song.durationS);
    setState(() => _start = s);
    _player.seekTo(s);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: DarkTrust.hairline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          Row(children: [
            if (song.artworkUrl.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CachedNetworkImage(
                  imageUrl: song.artworkUrl,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) =>
                      const SizedBox(width: 44, height: 44, child: ColoredBox(color: DarkTrust.canvas)),
                ),
              )
            else
              const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.music_note_rounded, color: DarkTrust.accent),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(15, w: FontWeight.w500)),
                  if (song.artist.isNotEmpty)
                    Text(song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(12.5, color: DarkTrust.textSecondary)),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 14),
          widget.playerBuilder?.call(song.videoId, _start) ??
              NoteSongPlayer(
                videoId: song.videoId,
                startS: _start,
                handle: _player,
              ),
          if (widget.pickStart) ...[
            const SizedBox(height: 8),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: DarkTrust.accent,
                inactiveTrackColor: DarkTrust.hairline,
                thumbColor: DarkTrust.accent,
                overlayColor: DarkTrust.accentGlow,
              ),
              child: Slider(
                value: _start.toDouble().clamp(0, _max),
                max: _max,
                onChanged: (v) => setState(
                    () => _start = noteSongClampStart(v.round(), song.durationS)),
                onChangeEnd: _seek,
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(noteSongStartLabel(_start), style: _t(12.5, color: DarkTrust.accent, w: FontWeight.w500)),
                Text(noteSongStartLabel(_max.round()), style: _t(12.5, color: DarkTrust.textMuted)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(context,
                  ar: 'الأغنية هتشتغل من التانية ${noteSongStartLabel(_start)} لما حد يفتح النوت.',
                  en: 'The song will start at ${noteSongStartLabel(_start)} when someone opens the note.'),
              textAlign: TextAlign.center,
              style: _t(12.5, color: DarkTrust.textSecondary),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DarkTrust.accent,
                  foregroundColor: DarkTrust.canvas,
                  minimumSize: const Size.fromHeight(DarkTrust.minTapTarget),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(context).pop(_start),
                child: Text(tr(context, ar: 'تم', en: 'Done')),
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              tr(context,
                  ar: 'بتشتغل من ${noteSongStartLabel(_start)}.',
                  en: 'Playing from ${noteSongStartLabel(_start)}.'),
              style: _t(12.5, color: DarkTrust.textSecondary),
            ),
          ],
        ]),
      ),
    );
  }
}
