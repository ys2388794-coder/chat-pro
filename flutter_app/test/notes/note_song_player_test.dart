import 'package:chat_pro/features/social/notes/note_model.dart';
import 'package:chat_pro/features/social/notes/note_services.dart';
import 'package:chat_pro/features/social/notes/note_song_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('noteSongEmbedUrl', () {
    test('starts the video at the chosen second, playing straight away', () {
      final url = noteSongEmbedUrl('dQw4w9WgXcQ', startS: 32);
      expect(url, contains('/embed/dQw4w9WgXcQ'));
      expect(url, contains('start=32'));
      expect(url, contains('autoplay=1'));
      expect(url, contains('playsinline=1'));
    });

    test('never starts before zero', () {
      expect(noteSongEmbedUrl('dQw4w9WgXcQ', startS: -5), contains('start=0'));
    });

    test('refuses anything that is not a video id', () {
      expect(noteSongEmbedUrl(''), isEmpty);
      expect(noteSongEmbedUrl('https://youtu.be/dQw4w9WgXcQ'), isEmpty);
      expect(noteSongEmbedUrl('dQw4w9WgXc'), isEmpty);
      expect(noteSongWatchUrl('nope'), isEmpty);
    });
  });

  group('noteSongClampStart', () {
    test('keeps the start inside the song', () {
      expect(noteSongClampStart(0, 200), 0);
      expect(noteSongClampStart(-3, 200), 0);
      expect(noteSongClampStart(42, 200), 42);
      expect(noteSongClampStart(200, 200), 199);
      expect(noteSongClampStart(5000, 200), 199);
    });

    test('a song of unknown length keeps the chosen second', () {
      expect(noteSongClampStart(90, null), 90);
    });
  });

  group('noteSongStartLabel', () {
    test('reads like a player clock', () {
      expect(noteSongStartLabel(0), '0:00');
      expect(noteSongStartLabel(7), '0:07');
      expect(noteSongStartLabel(62), '1:02');
      expect(noteSongStartLabel(3725), '1:02:05');
      expect(noteSongStartLabel(-4), '0:00');
    });
  });

  group('NoteSong.fromSearchResult', () {
    test('keeps the video, the length and the cover', () {
      final song = NoteSong.fromSearchResult({
        'videoId': 'abc123def45',
        'title': 'Ya Msafer',
        'channel': 'Amr Diab',
        'durationS': 222,
        'thumbnail': 'https://i.ytimg.com/vi/abc123def45/hq.jpg',
      });
      expect(song.videoId, 'abc123def45');
      expect(song.playsInApp, isTrue);
      expect(song.title, 'Ya Msafer');
      expect(song.artist, 'Amr Diab');
      expect(song.durationLabel, '3:42');
      expect(song.linkUrl, 'https://music.youtube.com/watch?v=abc123def45');
    });

    test('a row with no video is not playable in the app', () {
      final song = NoteSong.fromSearchResult({'title': 'x'});
      expect(song.playsInApp, isFalse);
      expect(song.linkUrl, isEmpty);
    });
  });

  group('NoteSong round trip', () {
    test('the start second survives a save and a read', () {
      const song = NoteSong(id: 'abc123def45', videoId: 'abc123def45', title: 't', artist: 'a');
      final restored = NoteSong.fromJson(song.withStart(74).toJson());
      expect(restored.startS, 74);
      expect(restored.videoId, 'abc123def45');
    });
  });

  group('SocialNoteModel', () {
    test('reads the video and the start second from the row', () {
      final note = SocialNoteModel.fromRow({
        'author_id': 'u1',
        'song_title': 'Ya Msafer',
        'song_artist': 'Amr Diab',
        'music_url': 'https://music.youtube.com/watch?v=abc123def45',
        'song_video_id': 'abc123def45',
        'song_start_s': 32,
      });
      expect(note.songVideoId, 'abc123def45');
      expect(note.songStartS, 32);
      expect(note.hasMusic, isTrue);
    });

    test('an older row with no song columns is a note with no song', () {
      final note = SocialNoteModel.fromRow({'author_id': 'u1'});
      expect(note.songVideoId, isEmpty);
      expect(note.songStartS, 0);
      expect(note.hasMusic, isFalse);
    });
  });
}
