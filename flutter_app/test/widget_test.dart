import 'package:chat_pro/features/profile/profile_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('favorite song JSON round-trips its fields', () {
    const song = FavoriteSong(
      title: 'Example song',
      artist: 'Example artist',
      spotifyUrl: 'https://open.spotify.com/track/example',
      youtubeUrl: 'https://youtube.com/watch?v=example',
    );

    expect(FavoriteSong.fromJson(song.toJson()).title, song.title);
    expect(FavoriteSong.fromJson(song.toJson()).artist, song.artist);
    expect(FavoriteSong.fromJson(song.toJson()).spotifyUrl, song.spotifyUrl);
    expect(FavoriteSong.fromJson(song.toJson()).youtubeUrl, song.youtubeUrl);
  });
}
