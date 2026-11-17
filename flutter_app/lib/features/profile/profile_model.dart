import 'dart:convert';

class FavoriteSong {
  const FavoriteSong({
    required this.title,
    required this.artist,
    this.spotifyUrl = '',
    this.youtubeUrl = '',
  });

  final String title;
  final String artist;
  final String spotifyUrl;
  final String youtubeUrl;

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        'spotifyUrl': spotifyUrl,
        'youtubeUrl': youtubeUrl,
      };

  factory FavoriteSong.fromJson(Map<String, dynamic> map) => FavoriteSong(
        title: map['title'] as String? ?? '',
        artist: map['artist'] as String? ?? '',
        spotifyUrl: map['spotifyUrl'] as String? ?? '',
        youtubeUrl: map['youtubeUrl'] as String? ?? '',
      );
}

class RichProfileModel {
  const RichProfileModel({
    this.bio = '',
    this.moodEmoji = '✨',
    this.moodText = '',
    this.socialLinks = const {},
    this.favoriteArtists = const [],
    this.favoriteSongs = const [],
    this.favoriteBooks = const [],
    this.favoriteAuthors = const [],
    this.privacyDetails = 'everyone', // 'everyone' | 'contacts' | 'nobody'
    this.privacyLinks = 'everyone',
    this.privacyFavorites = 'everyone',
  });

  final String bio;
  final String moodEmoji;
  final String moodText;
  final Map<String, String> socialLinks;
  final List<String> favoriteArtists;
  final List<FavoriteSong> favoriteSongs;
  final List<String> favoriteBooks;
  final List<String> favoriteAuthors;
  final String privacyDetails;
  final String privacyLinks;
  final String privacyFavorites;

  static const supportedPlatforms = [
    SocialPlatformSpec(
      key: 'instagram',
      label: 'Instagram',
      iconCode: 0xe332,
      placeholder: 'https://instagram.com/username',
      prefixUrl: 'https://instagram.com/',
    ),
    SocialPlatformSpec(
      key: 'facebook',
      label: 'Facebook',
      iconCode: 0xe255,
      placeholder: 'https://facebook.com/username',
      prefixUrl: 'https://facebook.com/',
    ),
    SocialPlatformSpec(
      key: 'whatsapp',
      label: 'WhatsApp',
      iconCode: 0xe153,
      placeholder: 'https://wa.me/1234567890',
      prefixUrl: 'https://wa.me/',
    ),
    SocialPlatformSpec(
      key: 'tiktok',
      label: 'TikTok',
      iconCode: 0xe415,
      placeholder: 'https://tiktok.com/@username',
      prefixUrl: 'https://tiktok.com/@',
    ),
    SocialPlatformSpec(
      key: 'youtube',
      label: 'YouTube',
      iconCode: 0xe4a7,
      placeholder: 'https://youtube.com/@channel',
      prefixUrl: 'https://youtube.com/@',
    ),
    SocialPlatformSpec(
      key: 'youtube_music',
      label: 'YouTube Music',
      iconCode: 0xe3b1,
      placeholder: 'https://music.youtube.com/...',
      prefixUrl: 'https://music.youtube.com/search?q=',
    ),
    SocialPlatformSpec(
      key: 'spotify',
      label: 'Spotify',
      iconCode: 0xe30c,
      placeholder: 'https://open.spotify.com/user/...',
      prefixUrl: 'https://open.spotify.com/search/',
    ),
    SocialPlatformSpec(
      key: 'netflix',
      label: 'Netflix',
      iconCode: 0xe40d,
      placeholder: 'Favorite Netflix title or profile link',
      prefixUrl: 'https://www.netflix.com/search?q=',
    ),
    SocialPlatformSpec(
      key: 'lark_player',
      label: 'Lark Player',
      iconCode: 0xe4f5,
      placeholder: 'Lark Player playlist / handle',
      prefixUrl: 'https://play.google.com/store/search?q=Lark+Player+',
    ),
  ];

  Map<String, dynamic> toJson() => {
        'bio': bio,
        'moodEmoji': moodEmoji,
        'moodText': moodText,
        'socialLinks': socialLinks,
        'favoriteArtists': favoriteArtists,
        'favoriteSongs': favoriteSongs.map((s) => s.toJson()).toList(),
        'favoriteBooks': favoriteBooks,
        'favoriteAuthors': favoriteAuthors,
        'privacy': {
          'details': privacyDetails,
          'links': privacyLinks,
          'favorites': privacyFavorites,
        },
      };

  String toJsonString() => jsonEncode(toJson());

  factory RichProfileModel.fromJson(Map<String, dynamic> map) {
    final privacy = (map['privacy'] as Map<String, dynamic>?) ?? {};
    final rawLinks = (map['socialLinks'] as Map<String, dynamic>?) ?? {};
    final rawSongs = (map['favoriteSongs'] as List<dynamic>?) ?? [];

    return RichProfileModel(
      bio: map['bio'] as String? ?? '',
      moodEmoji: map['moodEmoji'] as String? ?? '✨',
      moodText: map['moodText'] as String? ?? '',
      socialLinks: rawLinks.map((k, v) => MapEntry(k, v.toString())),
      favoriteArtists: List<String>.from(map['favoriteArtists'] as List? ?? const []),
      favoriteSongs: rawSongs
          .whereType<Map<String, dynamic>>()
          .map(FavoriteSong.fromJson)
          .toList(),
      favoriteBooks: List<String>.from(map['favoriteBooks'] as List? ?? const []),
      favoriteAuthors: List<String>.from(map['favoriteAuthors'] as List? ?? const []),
      privacyDetails: privacy['details'] as String? ?? 'everyone',
      privacyLinks: privacy['links'] as String? ?? 'everyone',
      privacyFavorites: privacy['favorites'] as String? ?? 'everyone',
    );
  }

  factory RichProfileModel.fromJsonString(String raw) {
    if (raw.trim().isEmpty) return const RichProfileModel();
    try {
      return RichProfileModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const RichProfileModel();
    }
  }
}

class SocialPlatformSpec {
  const SocialPlatformSpec({
    required this.key,
    required this.label,
    required this.iconCode,
    required this.placeholder,
    required this.prefixUrl,
  });

  final String key;
  final String label;
  final int iconCode;
  final String placeholder;
  final String prefixUrl;
}
