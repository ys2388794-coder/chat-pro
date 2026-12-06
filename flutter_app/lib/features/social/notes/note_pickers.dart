import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/dark_trust.dart';
import '../../settings/settings_ui.dart' show tr;
import 'note_services.dart';

TextStyle _t(double size, {Color color = DarkTrust.text, FontWeight w = FontWeight.w400}) =>
    TextStyle(fontSize: size, color: color, fontWeight: w, height: 1.25);

Widget _grab() => Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 10, bottom: 14),
        decoration: BoxDecoration(color: DarkTrust.hairline, borderRadius: BorderRadius.circular(2)),
      ),
    );

Widget _searchField(BuildContext context, TextEditingController c, String hint,
    ValueChanged<String> onChanged) {
  return Container(
    height: 48,
    margin: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: DarkTrust.canvas,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: DarkTrust.hairlineSoft),
    ),
    child: Row(children: [
      const SizedBox(width: 16),
      const Icon(Icons.search_rounded, size: 20, color: DarkTrust.textTertiary),
      const SizedBox(width: 10),
      Expanded(
        child: TextField(
          controller: c,
          onChanged: onChanged,
          cursorColor: DarkTrust.accent,
          style: _t(15),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: _t(15, color: DarkTrust.textTertiary),
            border: InputBorder.none,
            isCollapsed: true,
          ),
        ),
      ),
    ]),
  );
}

Widget _stateMessage(String text, {String? action, VoidCallback? onAction}) => Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, textAlign: TextAlign.center, style: _t(14, color: DarkTrust.textSecondary)),
          if (action != null) ...[
            const SizedBox(height: 14),
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: DarkTrust.minTapTarget,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DarkTrust.accentGlow,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Text(action, style: _t(14, color: DarkTrust.accent, w: FontWeight.w500)),
              ),
            ),
          ],
        ]),
      ),
    );

// ── GIF sheet ───────────────────────────────────────────────────────────────

enum _GifTab { recents, favourites, trending, emoji, love, sad, like, celebrate }

const _gifTabIcons = <_GifTab, IconData>{
  _GifTab.recents: Icons.history_rounded,
  _GifTab.favourites: Icons.star_border_rounded,
  _GifTab.trending: Icons.trending_up_rounded,
  _GifTab.emoji: Icons.emoji_emotions_outlined,
  _GifTab.love: Icons.favorite_border_rounded,
  _GifTab.sad: Icons.sentiment_dissatisfied_outlined,
  _GifTab.like: Icons.thumb_up_alt_outlined,
  _GifTab.celebrate: Icons.celebration_outlined,
};

class NoteGifSheet extends ConsumerStatefulWidget {
  const NoteGifSheet({super.key});

  static Future<NoteGif?> show(BuildContext context) => showModalBottomSheet<NoteGif>(
        context: context,
        isScrollControlled: true,
        backgroundColor: DarkTrust.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.88,
          child: const NoteGifSheet(),
        ),
      );

  @override
  ConsumerState<NoteGifSheet> createState() => _NoteGifSheetState();
}

class _NoteGifSheetState extends ConsumerState<NoteGifSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  _GifTab _tab = _GifTab.trending;
  List<NoteGif> _items = const [];
  bool _loading = true;
  bool _noKey = false;
  bool _failed = false;
  bool _rateLimited = false;
  Set<String> _favIds = {};
  late final NoteGifService _svc;
  late final NoteLocalLists _lists;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    final db = ref.read(appDatabaseProvider);
    _svc = NoteGifService(db);
    _lists = NoteLocalLists(db);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _failed = false;
      _noKey = false;
      _rateLimited = false;
    });
    try {
      final favs = await _lists.read(NoteLocalLists.gifFavs);
      List<NoteGif> items;
      final query = _q.text.trim();
      if (query.isNotEmpty) {
        items = await _svc.search(query);
      } else {
        switch (_tab) {
          case _GifTab.recents:
            items = (await _lists.read(NoteLocalLists.gifRecents)).map(NoteGif.fromJson).toList();
          case _GifTab.favourites:
            items = favs.map(NoteGif.fromJson).toList();
          case _GifTab.trending:
            items = await _svc.trending();
          case _GifTab.emoji:
            items = await _svc.emoji();
          case _GifTab.love:
            items = await _svc.search('love');
          case _GifTab.sad:
            items = await _svc.search('sad');
          case _GifTab.like:
            items = await _svc.search('thumbs up');
          case _GifTab.celebrate:
            items = await _svc.search('celebrate');
        }
      }
      if (!mounted || gen != _gen) return;
      setState(() {
        _items = items;
        _favIds = favs.map((e) => e['id'] as String).toSet();
        _loading = false;
      });
    } on GiphyRateLimited {
      if (!mounted || gen != _gen) return;
      setState(() {
        _rateLimited = true;
        _loading = false;
      });
    } on NoGiphyKey {
      if (!mounted || gen != _gen) return;
      setState(() {
        _noKey = true;
        _loading = false;
      });
    } catch (e) {
      debugPrint('notes gif: load failed: $e');
      if (!mounted || gen != _gen) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _pick(NoteGif g) async {
    await _lists.pushFront(NoteLocalLists.gifRecents, g.toJson());
    if (mounted) Navigator.of(context).pop(g);
  }

  Future<void> _fav(NoteGif g) async {
    await _lists.toggle(NoteLocalLists.gifFavs, g.toJson());
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final searching = _q.text.trim().isNotEmpty;
    return Column(children: [
      _grab(),
      _searchField(
        context,
        _q,
        tr(context, ar: 'ابحث في GIPHY', en: 'Search GIPHY'),
        (_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 350), _load);
          setState(() {});
        },
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 52,
        child: Row(children: [
          for (final tab in _GifTab.values)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _q.clear();
                  setState(() => _tab = tab);
                  _load();
                },
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(_gifTabIcons[tab],
                      size: 22,
                      color: (!searching && _tab == tab) ? DarkTrust.text : DarkTrust.textTertiary),
                  const SizedBox(height: 6),
                  Container(
                    height: 2,
                    width: 22,
                    color: (!searching && _tab == tab) ? DarkTrust.accent : Colors.transparent,
                  ),
                ]),
              ),
            ),
        ]),
      ),
      Expanded(child: _body(context)),
    ]);
  }

  Widget _body(BuildContext context) {
    if (_noKey) {
      return _stateMessage(
        tr(context,
            ar: 'محتاج مفتاح GIPHY مجاني عشان تدور على الصور المتحركة. حطه في الإعدادات > الحساب.',
            en: 'GIF search needs a free GIPHY key. Add it in Settings > Account.'),
      );
    }
    if (_loading) {
      return const Center(
          child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: DarkTrust.accent)));
    }
    if (_rateLimited) {
      // A free-tier limit, said quietly: no error styling, no retry button.
      return _stateMessage(
        tr(context,
            ar: 'جيفي مشغول دلوقتي. جرّب تاني بعد دقيقة.',
            en: 'GIPHY is busy right now. Try again in a minute.'),
      );
    }
    if (_failed) {
      return _stateMessage(
        tr(context, ar: 'مقدرناش نحمل الصور.', en: "Couldn't load GIFs."),
        action: tr(context, ar: 'حاول تاني', en: 'Try again'),
        onAction: _load,
      );
    }
    if (_items.isEmpty) {
      final empty = switch (_tab) {
        _GifTab.recents => tr(context, ar: 'لسه مستخدمتش أي صورة متحركة.', en: 'No recent GIFs yet.'),
        _GifTab.favourites =>
          tr(context, ar: 'اضغط مطولًا على صورة متحركة عشان تحفظها هنا.', en: 'Long-press a GIF to save it here.'),
        _ => tr(context, ar: 'مفيش نتائج.', en: 'No results.'),
      };
      return _stateMessage(empty);
    }
    // Two columns, each filled with the shorter one so the grid stays level.
    final cols = <List<NoteGif>>[[], []];
    final heights = [0.0, 0.0];
    for (final g in _items) {
      final i = heights[0] <= heights[1] ? 0 : 1;
      cols[i].add(g);
      heights[i] += g.height / g.width;
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var c = 0; c < 2; c++) ...[
          if (c == 1) const SizedBox(width: 8),
          Expanded(
            child: Column(children: [
              for (final g in cols[c])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GestureDetector(
                    onTap: () => _pick(g),
                    onLongPress: () => _fav(g),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(children: [
                        AspectRatio(
                          aspectRatio: g.width / g.height,
                          child: CachedNetworkImage(
                            imageUrl: g.url,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => const ColoredBox(color: DarkTrust.canvas),
                            errorWidget: (_, __, ___) => const ColoredBox(color: DarkTrust.canvas),
                          ),
                        ),
                        if (_favIds.contains(g.id))
                          const Positioned(
                            top: 8,
                            right: 8,
                            child: Icon(Icons.star_rounded, size: 18, color: DarkTrust.accent),
                          ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}

// ── Music sheet ─────────────────────────────────────────────────────────────

enum _MusicTab { forYou, trending, saved, original }

class NoteMusicSheet extends ConsumerStatefulWidget {
  const NoteMusicSheet({super.key});

  static Future<NoteSong?> show(BuildContext context) => showModalBottomSheet<NoteSong>(
        context: context,
        isScrollControlled: true,
        backgroundColor: DarkTrust.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.88,
          child: const NoteMusicSheet(),
        ),
      );

  @override
  ConsumerState<NoteMusicSheet> createState() => _NoteMusicSheetState();
}

class _NoteMusicSheetState extends ConsumerState<NoteMusicSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  _MusicTab _tab = _MusicTab.forYou;
  List<NoteSong> _items = const [];
  Set<String> _saved = {};
  bool _loading = true;
  bool _failed = false;
  bool _forYouIsTrending = false;
  bool _spotifyDismissed = true;
  String? _playingId;
  int _gen = 0;
  late final NoteMusicService _svc;
  late final NoteLocalLists _lists;
  final AudioPlayer _player = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _svc = NoteMusicService();
    _lists = NoteLocalLists(ref.read(appDatabaseProvider));
    ref.read(appDatabaseProvider).settingsDao.getString(NoteLocalLists.spotifyCardDismissed).then((v) {
      if (mounted) setState(() => _spotifyDismissed = v == '1');
    });
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<List<NoteSong>> _history() async {
    final saved = (await _lists.read(NoteLocalLists.songsSaved)).map(NoteSong.fromJson);
    final recent = (await _lists.read(NoteLocalLists.songsRecent)).map(NoteSong.fromJson);
    return [...saved, ...recent];
  }

  Future<void> _load() async {
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final savedRows = await _lists.read(NoteLocalLists.songsSaved);
      final query = _q.text.trim();
      List<NoteSong> items;
      var fallback = false;
      if (query.isNotEmpty) {
        items = await _svc.search(query);
      } else {
        switch (_tab) {
          case _MusicTab.forYou:
            items = await _svc.forYou(await _history());
            if (items.isEmpty) {
              items = await _svc.trending();
              fallback = true;
            }
          case _MusicTab.trending:
            items = await _svc.trending();
          case _MusicTab.saved:
            items = savedRows.map(NoteSong.fromJson).toList();
          case _MusicTab.original:
            items = const [];
        }
      }
      if (!mounted || gen != _gen) return;
      setState(() {
        _items = items;
        _saved = savedRows.map((e) => '${e['id']}').toSet();
        _forYouIsTrending = fallback;
        _loading = false;
      });
    } catch (e) {
      debugPrint('notes music: load failed: $e');
      if (!mounted || gen != _gen) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _togglePreview(NoteSong s) async {
    if (s.previewUrl.isEmpty) return;
    try {
      if (_playingId == s.id) {
        await _player.stop();
        setState(() => _playingId = null);
        return;
      }
      setState(() => _playingId = s.id);
      await _player.setUrl(s.previewUrl);
      await _player.play();
      if (mounted && _playingId == s.id) setState(() => _playingId = null);
    } catch (_) {
      if (mounted) setState(() => _playingId = null);
    }
  }

  Future<void> _save(NoteSong s) async {
    await _lists.toggle(NoteLocalLists.songsSaved, s.toJson());
    if (_tab == _MusicTab.saved) {
      await _load();
    } else {
      final rows = await _lists.read(NoteLocalLists.songsSaved);
      if (mounted) setState(() => _saved = rows.map((e) => '${e['id']}').toSet());
    }
  }

  Future<void> _choose(NoteSong s) async {
    await _lists.pushFront(NoteLocalLists.songsRecent, s.toJson(), max: 20);
    await _player.stop();
    if (mounted) Navigator.of(context).pop(s);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _q.text.trim().isNotEmpty;
    final labels = {
      _MusicTab.forYou: tr(context, ar: 'ليك', en: 'For you'),
      _MusicTab.trending: tr(context, ar: 'الرائج', en: 'Trending'),
      _MusicTab.saved: tr(context, ar: 'المحفوظ', en: 'Saved'),
      _MusicTab.original: tr(context, ar: 'صوت أصلي', en: 'Original audio'),
    };
    return Column(children: [
      _grab(),
      _searchField(context, _q, tr(context, ar: 'ابحث عن أغنية', en: 'Search songs'), (_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 350), _load);
        setState(() {});
      }),
      const SizedBox(height: 12),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final tab in _MusicTab.values)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: GestureDetector(
                  onTap: () {
                    _q.clear();
                    setState(() => _tab = tab);
                    _load();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: (!searching && _tab == tab) ? DarkTrust.text : DarkTrust.canvas,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: DarkTrust.hairlineSoft),
                    ),
                    child: Text(labels[tab]!,
                        style: _t(14,
                            color: (!searching && _tab == tab) ? DarkTrust.canvas : DarkTrust.text,
                            w: FontWeight.w500)),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (!_spotifyDismissed) _spotifyCard(context),
      if (_tab == _MusicTab.forYou && _forYouIsTrending && !searching)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              tr(context,
                  ar: 'احفظ أو استخدم أغاني وهنرشحلك أكتر. دلوقتي ده الرائج.',
                  en: 'Save or use songs and this fills with your artists. For now this is trending.'),
              style: _t(12, color: DarkTrust.textTertiary),
            ),
          ),
        ),
      Expanded(child: _body(context)),
    ]);
  }

  Widget _spotifyCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration: BoxDecoration(
        color: DarkTrust.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DarkTrust.hairlineSoft),
      ),
      child: Row(children: [
        const Icon(Icons.headphones_rounded, size: 22, color: DarkTrust.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Spotify', style: _t(14, w: FontWeight.w500)),
            const SizedBox(height: 2),
            Text(
              tr(context,
                  ar: 'الصق لينك أغنية من Spotify في النوت وهتظهر بغلافها واسم الفنان.',
                  en: 'Paste a Spotify song link into your note and it shows with its cover and artist.'),
              style: _t(12.5, color: DarkTrust.textSecondary),
            ),
          ]),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            await ref
                .read(appDatabaseProvider)
                .settingsDao
                .setString(NoteLocalLists.spotifyCardDismissed, '1');
            if (mounted) setState(() => _spotifyDismissed = true);
          },
          child: const SizedBox(
            width: DarkTrust.minTapTarget,
            height: DarkTrust.minTapTarget,
            child: Icon(Icons.close_rounded, size: 18, color: DarkTrust.textTertiary),
          ),
        ),
      ]),
    );
  }

  Widget _body(BuildContext context) {
    if (_tab == _MusicTab.original && _q.text.trim().isEmpty) {
      return _stateMessage(tr(context,
          ar: 'الصوت الأصلي لسه مش متاح. هيجي في نسخة جاية.',
          en: 'Original audio is not available yet. It comes in a later version.'));
    }
    if (_loading) {
      return const Center(
          child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: DarkTrust.accent)));
    }
    if (_failed) {
      return _stateMessage(
        tr(context, ar: 'مقدرناش نحمل الأغاني.', en: "Couldn't load songs."),
        action: tr(context, ar: 'حاول تاني', en: 'Try again'),
        onAction: _load,
      );
    }
    if (_items.isEmpty) {
      return _stateMessage(_tab == _MusicTab.saved && _q.text.trim().isEmpty
          ? tr(context, ar: 'اضغط على علامة الحفظ جنب أي أغنية.', en: 'Tap the bookmark next to a song to keep it here.')
          : tr(context, ar: 'مفيش نتائج.', en: 'No results.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 24),
      itemCount: _items.length,
      itemBuilder: (_, i) {
        final s = _items[i];
        final saved = _saved.contains(s.id);
        final playing = _playingId == s.id;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _choose(s),
          child: SizedBox(
            height: 68,
            child: Row(children: [
              GestureDetector(
                onTap: () => _togglePreview(s),
                child: Stack(alignment: Alignment.center, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: s.artworkUrl.isEmpty
                          ? const ColoredBox(color: DarkTrust.canvas)
                          : CachedNetworkImage(
                              imageUrl: s.artworkUrl,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => const ColoredBox(color: DarkTrust.canvas),
                            ),
                    ),
                  ),
                  if (s.previewUrl.isNotEmpty)
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: DarkTrust.canvas.withValues(alpha: playing ? 0.7 : 0.35),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 24,
                        color: playing ? DarkTrust.accent : DarkTrust.text,
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(15, w: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(
                    s.durationLabel.isEmpty ? s.artist : '${s.artist} • ${s.durationLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(13, color: DarkTrust.textSecondary),
                  ),
                ]),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _save(s),
                child: SizedBox(
                  width: DarkTrust.minTapTarget,
                  height: DarkTrust.minTapTarget,
                  child: Icon(
                    saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    size: 24,
                    color: saved ? DarkTrust.accent : DarkTrust.textSecondary,
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
