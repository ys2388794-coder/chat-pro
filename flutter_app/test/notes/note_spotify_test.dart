import 'package:chat_pro/features/social/notes/note_spotify.dart';
import 'package:flutter_test/flutter_test.dart';

const _track = 'https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT';

void main() {
  group('SpotifyLink.parse', () {
    test('reads a shared track link and drops its tracking tail', () {
      final ref = SpotifyLink.parse('$_track?si=AbC123&utm_source=copy-link');
      expect(ref, isNotNull);
      expect(ref!.kind, 'track');
      expect(ref.id, '4cOdK2wGLETKBW3PvgPWqT');
      expect(ref.webUrl, _track);
      expect(ref.appUri, 'spotify:track:4cOdK2wGLETKBW3PvgPWqT');
      expect(ref.hasArtistLine, isTrue);
      expect(ref.match, '$_track');
    });

    test('reads the intl-prefixed link the web share sheet copies', () {
      final ref = SpotifyLink.parse('https://open.spotify.com/intl-ar/track/4cOdK2wGLETKBW3PvgPWqT');
      expect(ref?.id, '4cOdK2wGLETKBW3PvgPWqT');
      expect(ref?.webUrl, _track);
    });

    test('reads an album, a playlist and a spotify: uri', () {
      expect(SpotifyLink.parse('https://open.spotify.com/album/6eUW0wxWtzkFdaEFsTJto6')?.kind, 'album');
      expect(SpotifyLink.parse('spotify:album:6eUW0wxWtzkFdaEFsTJto6')?.kind, 'album');
      final list = SpotifyLink.parse('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M');
      expect(list?.kind, 'playlist');
      expect(list?.hasArtistLine, isFalse);
    });

    test('takes only the link out of the note text', () {
      final ref = SpotifyLink.parse('اسمع دي $_track و قولي رأيك');
      expect(ref?.match, _track);
      expect('اسمع دي $_track و قولي رأيك'.replaceFirst(ref!.match, '').trim(),
          'اسمع دي  و قولي رأيك');
    });

    test('ignores other links, empty text and an id cut short', () {
      expect(SpotifyLink.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), isNull);
      expect(SpotifyLink.parse('https://open.spotify.com/track/4cOdK2wGLET'), isNull);
      expect(SpotifyLink.parse('   '), isNull);
      expect(SpotifyLink.parse('أغنية حلوة'), isNull);
    });
  });

  group('SpotifyPreview', () {
    test('reads og tags and unescapes the text', () {
      const html = '<head><meta property="og:title" content="Never Gonna Give You Up">'
          '<meta property="og:description" content="Rick Astley &amp; Friends · Song · 1987">'
          '<meta property="og:image" content="https://i.scdn.co/image/abc"></head>';
      expect(SpotifyPreview.ogContent(html, 'title'), 'Never Gonna Give You Up');
      expect(SpotifyPreview.ogContent(html, 'description'), 'Rick Astley & Friends · Song · 1987');
      expect(SpotifyPreview.ogContent(html, 'audio'), '');
    });

    test('takes the artist off a track line and never off a playlist', () {
      expect(
          SpotifyPreview.artistFrom('Rick Astley · Whenever You Need Somebody · Song · 1987',
              hasArtistLine: true),
          'Rick Astley');
      expect(
          SpotifyPreview.artistFrom('The hottest 50. Cover: Bad Bunny', hasArtistLine: false), '');
      expect(SpotifyPreview.artistFrom('Spotify · Song', hasArtistLine: true), '');
      expect(SpotifyPreview.artistFrom('', hasArtistLine: true), '');
    });

    test('reads the oEmbed payload', () {
      final p = SpotifyPreview.fromOembed({
        'title': 'Never Gonna Give You Up',
        'thumbnail_url': 'https://image-cdn.spotifycdn.com/image/ab67616d00001e02baf89eb11ec7c657805d2da0',
      });
      expect(p?.title, 'Never Gonna Give You Up');
      expect(p?.artworkUrl, startsWith('https://image-cdn.spotifycdn.com/image/'));
      expect(SpotifyPreview.fromOembed({'title': '  '}), isNull);
      expect(SpotifyPreview.fromOembed('not a map'), isNull);
    });
  });

  group('openSpotifyLink', () {
    const ref = SpotifyRef(kind: 'track', id: '4cOdK2wGLETKBW3PvgPWqT', match: _track);

    test('opens the app when it is there', () async {
      final tried = <String>[];
      final ok = await openSpotifyLink(ref, (uri) async {
        tried.add(uri.toString());
        return true;
      });
      expect(ok, isTrue);
      expect(tried, ['spotify:track:4cOdK2wGLETKBW3PvgPWqT']);
    });

    test('falls back to the web page without the app', () async {
      final tried = <String>[];
      final ok = await openSpotifyLink(ref, (uri) async {
        tried.add(uri.toString());
        return uri.scheme == 'https';
      });
      expect(ok, isTrue);
      expect(tried, ['spotify:track:4cOdK2wGLETKBW3PvgPWqT', _track]);
    });

    test('reports nothing opened when both fail', () async {
      final ok = await openSpotifyLink(ref, (uri) async => false);
      expect(ok, isFalse);
    });
  });
}
