import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import 'note_services.dart';

/// A Spotify item a user pasted into a note.
///
/// Only the kind and the id are kept. Everything shown on the note is read from
/// Spotify's public preview for that link, so nothing here needs an account,
/// a key or a login.
class SpotifyRef {
  const SpotifyRef({required this.kind, required this.id, required this.match});

  /// track, album, playlist, episode, show or artist.
  final String kind;
  final String id;

  /// The exact text that was found in the note, removed once it is taken.
  final String match;

  String get webUrl => 'https://open.spotify.com/$kind/$id';

  /// Opens the Spotify app directly when it is installed; the https link is
  /// the fallback the app itself registers for.
  String get appUri => 'spotify:$kind:$id';

  /// Only tracks and albums name their artist on the preview line; a playlist
  /// line is a description, so it is not used as an artist.
  bool get hasArtistLine => kind == 'track' || kind == 'album';
}

/// Finds a Spotify link inside note text.
///
/// Accepts the https links the app's Share sheet copies (including the
/// `intl-xx` prefix and `?si=` tracking tail) and `spotify:` URIs.
class SpotifyLink {
  const SpotifyLink._();

  static const _kinds = 'track|album|playlist|episode|show|artist';
  /// Spotify ids are always 22 base-62 characters. Requiring the full length
  /// keeps a link that a text field cut short from resolving to a wrong song.
  static const _id = r'[A-Za-z0-9]{22}(?![A-Za-z0-9])';

  static final RegExp _web = RegExp(
    r'https?://open\.spotify\.com/(?:intl-[A-Za-z-]+/)?(' + _kinds + r')/(' + _id + r')',
    caseSensitive: false,
  );
  static final RegExp _uri = RegExp(
    r'spotify:(' + _kinds + r'):(' + _id + r')',
    caseSensitive: false,
  );

  /// The first Spotify item in [text], or null when there is none.
  static SpotifyRef? parse(String text) {
    if (text.trim().isEmpty) return null;
    final web = _web.firstMatch(text);
    if (web != null) {
      return SpotifyRef(
        kind: web.group(1)!.toLowerCase(),
        id: web.group(2)!,
        match: web.group(0)!,
      );
    }
    final uri = _uri.firstMatch(text);
    if (uri != null) {
      return SpotifyRef(
        kind: uri.group(1)!.toLowerCase(),
        id: uri.group(2)!,
        match: uri.group(0)!,
      );
    }
    return null;
  }
}

/// What Spotify's public preview says about one link.
class SpotifyPreview {
  const SpotifyPreview({
    required this.title,
    this.artist = '',
    this.artworkUrl = '',
  });

  final String title;
  final String artist;
  final String artworkUrl;

  /// Reads the oEmbed payload Spotify serves for every public link. It carries
  /// the title and the cover, and never an artist.
  static SpotifyPreview? fromOembed(Object? body) {
    if (body is! Map) return null;
    final title = (body['title'] as String? ?? '').trim();
    if (title.isEmpty) return null;
    final thumb = (body['thumbnail_url'] as String? ?? '').trim();
    return SpotifyPreview(title: title, artworkUrl: thumb);
  }

  /// The artist line, read from the link's own preview text: a track reads
  /// "Rick Astley · Whenever You Need Somebody · Song · 1987" and an album
  /// reads "Rick Astley · Single · 1987 · 10 songs".
  static String artistFrom(String description, {required bool hasArtistLine}) {
    if (!hasArtistLine) return '';
    final line = description.trim();
    if (line.isEmpty) return '';
    final first = line.split('·').first.trim();
    if (first.isEmpty || first.toLowerCase() == 'spotify') return '';
    return first;
  }

  /// One `<meta property="og:...">` value from a page's head.
  static String ogContent(String html, String property) {
    final tag = RegExp(
      '<meta[^>]+property=["\']og:$property["\'][^>]*>',
      caseSensitive: false,
    ).firstMatch(html);
    if (tag == null) return '';
    final content = RegExp(
      'content=["\']([^"\']*)["\']',
      caseSensitive: false,
    ).firstMatch(tag.group(0)!);
    if (content == null) return '';
    return _unescape(content.group(1) ?? '').trim();
  }

  static String _unescape(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}

/// Turns a pasted Spotify link into the note's song.
///
/// Uses the public preview Spotify serves for the link, so it works for every
/// user with no Spotify account and no key. In-app search is the later layer and
/// needs the app's own developer credentials on the server.
class NoteSpotifyService {
  NoteSpotifyService({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  /// Links already read this session, by id, so editing a note does not fetch
  /// the same link again.
  final Map<String, NoteSong> _seen = {};

  static const _headers = {
    'user-agent': 'Mozilla/5.0 (Linux; Android 13) ChatPro/4.1',
    'accept-language': 'en',
  };

  Future<NoteSong?> resolve(SpotifyRef ref) async {
    final known = _seen[ref.id];
    if (known != null) return known;
    final base = await _oembed(ref);
    if (base == null) return null;
    final artist = ref.hasArtistLine ? await _artist(ref) : '';
    final song = NoteSong(
      id: 'spotify:${ref.id}',
      title: base.title,
      artist: artist,
      artworkUrl: base.artworkUrl,
      linkUrl: ref.webUrl,
    );
    _seen[ref.id] = song;
    return song;
  }

  Future<SpotifyPreview?> _oembed(SpotifyRef ref) async {
    final uri = Uri.https('open.spotify.com', '/oembed', {'url': ref.webUrl});
    try {
      final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        debugPrint('notes spotify: oembed ${res.statusCode}');
        return null;
      }
      return SpotifyPreview.fromOembed(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (e) {
      debugPrint('notes spotify: oembed failed: $e');
      return null;
    }
  }

  /// The artist line is a nicety: if the page cannot be read the note still
  /// keeps its title and cover.
  Future<String> _artist(SpotifyRef ref) async {
    try {
      final res = await _http
          .get(Uri.parse(ref.webUrl), headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return '';
      final html = utf8.decode(res.bodyBytes, allowMalformed: true);
      return SpotifyPreview.artistFrom(
        SpotifyPreview.ogContent(html, 'description'),
        hasArtistLine: ref.hasArtistLine,
      );
    } catch (e) {
      debugPrint('notes spotify: preview failed: $e');
      return '';
    }
  }
}

/// Opens a Spotify link on the device: the app first, the web page if the app
/// is not there. Returns false when neither opened.
Future<bool> openSpotifyLink(SpotifyRef ref, Future<bool> Function(Uri) launch) async {
  for (final target in [Uri.parse(ref.appUri), Uri.parse(ref.webUrl)]) {
    try {
      if (await launch(target)) return true;
    } catch (e) {
      debugPrint('notes spotify: open $target failed: $e');
    }
  }
  return false;
}
