import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:http/http.dart' as http;

import '../../../core/db/app_database.dart';
import '../../../core/config/giphy_key.dart';
import '../../../core/supabase/supabase_service.dart';

// ── On-device lists: GIF recents/favourites, saved songs ────────────────────
// Kept in the local settings table, not on the server: they are personal
// shortcuts, not note content, and nobody else needs to read them.

class NoteLocalLists {
  NoteLocalLists(this._db);
  final AppDatabase _db;

  static const gifRecents = 'note_gif_recents';
  static const gifFavs = 'note_gif_favs';
  static const songsSaved = 'note_songs_saved';
  static const songsRecent = 'note_songs_recent';
  static const spotifyCardDismissed = 'note_spotify_card_dismissed';

  Future<List<Map<String, dynamic>>> read(String key) async {
    try {
      final raw = await _db.settingsDao.getString(key);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> write(String key, List<Map<String, dynamic>> items) =>
      _db.settingsDao.setString(key, jsonEncode(items));

  /// Puts [item] first, drops an earlier copy with the same [idKey], keeps [max].
  Future<void> pushFront(String key, Map<String, dynamic> item,
      {String idKey = 'id', int max = 30}) async {
    final list = await read(key);
    list.removeWhere((e) => e[idKey] == item[idKey]);
    list.insert(0, item);
    await write(key, list.take(max).toList());
  }

  Future<bool> toggle(String key, Map<String, dynamic> item,
      {String idKey = 'id'}) async {
    final list = await read(key);
    final had = list.any((e) => e[idKey] == item[idKey]);
    if (had) {
      list.removeWhere((e) => e[idKey] == item[idKey]);
    } else {
      list.insert(0, item);
    }
    await write(key, list);
    return !had;
  }

  Future<bool> contains(String key, String id, {String idKey = 'id'}) async =>
      (await read(key)).any((e) => e[idKey] == id);
}

// ── GIFs (GIPHY, bring-your-own key) ────────────────────────────────────────

class NoteGif {
  const NoteGif({required this.id, required this.url, required this.width, required this.height});
  final String id;
  final String url;
  final int width;
  final int height;

  Map<String, dynamic> toJson() => {'id': id, 'url': url, 'w': width, 'h': height};
  factory NoteGif.fromJson(Map<String, dynamic> j) => NoteGif(
        id: j['id'] as String? ?? '',
        url: j['url'] as String? ?? '',
        width: (j['w'] as num?)?.toInt() ?? 1,
        height: (j['h'] as num?)?.toInt() ?? 1,
      );
}

class NoGiphyKey implements Exception {
  const NoGiphyKey();
}

/// GIPHY's free tier allows 100 requests an hour. A 429 is a rate limit, not a
/// broken feature: the service retries once quietly and only surfaces this if
/// the second attempt is limited too.
class GiphyRateLimited implements Exception {
  const GiphyRateLimited();
}

/// Uses the key saved in Settings (Settings > Account > "GIPHY free API key")
/// when there is one, otherwise the built-in free-tier key from
/// `core/config/giphy_key.dart`, so a fresh install can search GIFs without
/// pasting anything. [NoGiphyKey] is kept for callers but is no longer thrown.
class NoteGifService {
  NoteGifService(this._db, {http.Client? client}) : _http = client ?? http.Client();
  final AppDatabase _db;
  final http.Client _http;

  Future<String> _key() async =>
      resolveGiphyKey(await _db.settingsDao.getString(kGiphyKeySetting));

  Future<bool> hasKey() async {
    try {
      await _key();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<NoteGif>> trending() => _get('trending', {});
  Future<List<NoteGif>> emoji() => _get('emoji', {}, path: 'v1/emoji');
  Future<List<NoteGif>> search(String q) => _get('search', {'q': q});

  Future<List<NoteGif>> _get(String endpoint, Map<String, String> extra,
      {String? path}) async {
    final key = await _key();
    final uri = Uri.https('api.giphy.com', path ?? 'v1/gifs/$endpoint', {
      'api_key': key,
      'limit': '30',
      'rating': 'pg-13',
      ...extra,
    });
    var res = await _http.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode == 429) {
      // Free tier: one quiet retry, then a rate-limit result the sheet shows
      // as a plain line rather than an error.
      await Future<void>.delayed(const Duration(milliseconds: 900));
      res = await _http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode == 429) throw const GiphyRateLimited();
    }
    if (res.statusCode != 200) {
      throw http.ClientException('GIPHY ${res.statusCode}', uri);
    }
    final data = (jsonDecode(res.body) as Map<String, dynamic>)['data'] as List? ?? [];
    final out = <NoteGif>[];
    for (final item in data) {
      final m = item as Map;
      final img = (m['images'] as Map?)?['fixed_width'] as Map?;
      final url = img?['url'] as String?;
      if (url == null || url.isEmpty) continue;
      out.add(NoteGif(
        id: m['id'] as String? ?? url,
        url: url,
        width: int.tryParse('${img?['width']}') ?? 200,
        height: int.tryParse('${img?['height']}') ?? 200,
      ));
    }
    return out;
  }
}

// ── Songs (YouTube, searched through the app's own server function) ────────
//
// The key that talks to YouTube lives only in the `music-search` Edge Function
// (Supabase secret). The app sends the text, the function answers with public
// video ids, titles, channels and lengths, and the note keeps one of those ids.

class NoteSong {
  const NoteSong({
    required this.id,
    required this.title,
    required this.artist,
    this.durationS,
    this.artworkUrl = '',
    this.previewUrl = '',
    this.linkUrl = '',
    this.videoId = '',
    this.startS = 0,
  });
  final String id;
  final String title;
  final String artist;
  final int? durationS;
  final String artworkUrl;
  final String previewUrl;
  final String linkUrl;

  /// The YouTube video this song is. Empty for songs that came from a pasted
  /// link the server could not match, and those open outside the app instead.
  final String videoId;

  /// The second playback starts at. Chosen in the note's song sheet.
  final int startS;

  bool get playsInApp => videoId.trim().isNotEmpty;

  String get durationLabel {
    final d = durationS;
    if (d == null || d <= 0) return '';
    return '${d ~/ 60}:${(d % 60).toString().padLeft(2, '0')}';
  }

  NoteSong withStart(int seconds) => NoteSong(
        id: id,
        title: title,
        artist: artist,
        durationS: durationS,
        artworkUrl: artworkUrl,
        previewUrl: previewUrl,
        linkUrl: linkUrl,
        videoId: videoId,
        startS: seconds,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'dur': durationS,
        'art': artworkUrl,
        'prev': previewUrl,
        'link': linkUrl,
        'vid': videoId,
        'start': startS,
      };
  factory NoteSong.fromJson(Map<String, dynamic> j) => NoteSong(
        id: '${j['id']}',
        title: j['title'] as String? ?? '',
        artist: j['artist'] as String? ?? '',
        durationS: (j['dur'] as num?)?.toInt(),
        artworkUrl: j['art'] as String? ?? '',
        previewUrl: j['prev'] as String? ?? '',
        linkUrl: j['link'] as String? ?? '',
        videoId: j['vid'] as String? ?? '',
        startS: (j['start'] as num?)?.toInt() ?? 0,
      );

  /// One row of the `music-search` function's answer.
  factory NoteSong.fromSearchResult(Map<String, dynamic> j) {
    final videoId = '${j['videoId'] ?? ''}'.trim();
    return NoteSong(
      id: videoId,
      title: '${j['title'] ?? ''}'.trim(),
      artist: '${j['channel'] ?? ''}'.trim(),
      durationS: (j['durationS'] as num?)?.toInt(),
      artworkUrl: '${j['thumbnail'] ?? ''}'.trim(),
      linkUrl: videoId.isEmpty ? '' : 'https://music.youtube.com/watch?v=$videoId',
      videoId: videoId,
    );
  }
}

/// The song search is not switched on for this build: the server has no
/// YouTube key yet. A different message from "no results" and from "the
/// network failed", because the person can do nothing about it.
class NoteMusicUnavailable implements Exception {
  const NoteMusicUnavailable();
}

class NoteMusicService {
  NoteMusicService(this._supabase);

  final SupabaseService _supabase;

  Future<List<NoteSong>> search(String q) async {
    final query = q.trim();
    if (query.isEmpty) return const [];
    return _ask({'query': query});
  }

  Future<List<NoteSong>> trending() => _ask({'region': _region});

  /// The country whose music chart is shown. Egypt when the device does not
  /// say, which is where most of the app's people are.
  static String get _region {
    final cc = (PlatformDispatcher.instance.locale.countryCode ?? '').toUpperCase();
    return cc.length == 2 ? cc : 'EG';
  }

  /// The best match for a title and artist, used when a song arrived from a
  /// pasted link and has no video id of its own. Best effort: null when the
  /// server cannot answer, and the note keeps its link-only song.
  Future<NoteSong?> findVideo(String title, String artist) async {
    final clean = '$title ${artist.split('·').first}'.trim();
    if (clean.isEmpty) return null;
    try {
      final songs = await search(clean);
      return songs.isEmpty ? null : songs.first;
    } catch (e) {
      debugPrint('notes music: findVideo failed: $e');
      return null;
    }
  }

  Future<List<NoteSong>> _ask(Map<String, dynamic> body) async {
    await _supabase.ensureInitialized();
    try {
      final res = await _supabase.client.functions.invoke('music-search', body: body);
      final data = res.data;
      final rows = (data is Map ? data['songs'] : null) as List? ?? const [];
      return rows
          .map((e) => NoteSong.fromSearchResult(Map<String, dynamic>.from(e as Map)))
          .where((s) => s.videoId.isNotEmpty)
          .toList();
    } on FunctionException catch (e) {
      if (e.status == 503) throw const NoteMusicUnavailable();
      rethrow;
    }
  }
}

// ── Place name ──────────────────────────────────────────────────────────────

enum NotePlaceFailure { denied, deniedForever, serviceOff, lookupFailed }

class NotePlaceException implements Exception {
  const NotePlaceException(this.reason);
  final NotePlaceFailure reason;
}

/// Finds the town name for the note's location chip. Only the name is kept on
/// the note: the coordinates are used for one lookup and thrown away. The lookup
/// goes to OpenStreetMap's public Nominatim service at town-level zoom, so it
/// carries a rounded position, not an exact one.
class NotePlaceService {
  NotePlaceService({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  Future<String> currentPlaceName() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const NotePlaceException(NotePlaceFailure.serviceOff);
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied) {
      throw const NotePlaceException(NotePlaceFailure.denied);
    }
    if (perm == LocationPermission.deniedForever) {
      throw const NotePlaceException(NotePlaceFailure.deniedForever);
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
    ).timeout(const Duration(seconds: 15));
    // Round to ~1 km before it leaves the device.
    final lat = (pos.latitude * 100).round() / 100;
    final lon = (pos.longitude * 100).round() / 100;
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', 'reverse', {
        'format': 'jsonv2',
        'lat': '$lat',
        'lon': '$lon',
        'zoom': '12',
        'accept-language': PlatformDispatcher.instance.locale.languageCode,
      });
      final res = await _http
          .get(uri, headers: {'User-Agent': 'ChatPro/1.0 (notes place chip)'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw const NotePlaceException(NotePlaceFailure.lookupFailed);
      final addr = ((jsonDecode(res.body) as Map)['address'] as Map?) ?? {};
      String pick(List<String> keys) {
        for (final k in keys) {
          final v = addr[k];
          if (v is String && v.isNotEmpty) return v;
        }
        return '';
      }
      final parts = [
        pick(['city', 'town', 'village', 'suburb', 'county']),
        pick(['state']),
        pick(['country']),
      ].where((e) => e.isNotEmpty).toList();
      if (parts.isEmpty) throw const NotePlaceException(NotePlaceFailure.lookupFailed);
      return parts.join(', ');
    } on NotePlaceException {
      rethrow;
    } catch (_) {
      throw const NotePlaceException(NotePlaceFailure.lookupFailed);
    }
  }
}
