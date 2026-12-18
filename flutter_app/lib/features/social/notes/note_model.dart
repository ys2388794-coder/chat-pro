import 'note_style.dart';

/// A 24-hour note, one row per author in Supabase `notes`.
///
/// The row holds no profile data. The author's name and photo are read from
/// `profiles` at display time (see note_profiles.dart), so a new profile photo
/// shows on a note that is already posted. [avatar] and [displayName] are only
/// whatever the row itself carried; an empty [avatar] means "use the app's
/// standard avatar fallback", not a default of this feature.
class SocialNoteModel {
  SocialNoteModel({
    required this.uid,
    required this.username,
    required this.displayName,
    required this.avatar,
    required this.text,
    required this.bgColorHex,
    required this.textColorHex,
    required this.audience,
    required this.closeFriendUids,
    required this.likedBy,
    required this.viewedBy,
    required this.createdAt,
    required this.expiresAt,
    this.songTitle = '',
    this.songArtist = '',
    this.songUrl = '',
    this.songArtworkUrl = '',
    this.songPreviewUrl = '',
    this.songDurationS,
    this.songVideoId = '',
    this.songStartS = 0,
    this.gifUrl = '',
    this.gifId = '',
    this.emoji = '',
    this.bubbleStyle = '',
    this.locationName = '',
  });

  final String uid;
  final String username;
  final String displayName;
  final String avatar;
  final String text;
  final String bgColorHex;
  final String textColorHex;
  final String audience; // 'mutual' | 'close'
  final List<String> closeFriendUids;
  final List<String> likedBy;
  final List<String> viewedBy;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String songTitle;
  final String songArtist;
  final String songUrl;
  final String songArtworkUrl;
  final String songPreviewUrl;
  final int? songDurationS;

  /// The YouTube video the note's song is, and the second it starts at. Empty
  /// video means the song only has a link, and it opens outside the app.
  final String songVideoId;
  final int songStartS;
  final String gifUrl;
  final String gifId;
  final String emoji;
  final String bubbleStyle;
  final String locationName;

  bool get hasMusic => songTitle.trim().isNotEmpty;
  bool get hasGif => gifUrl.trim().isNotEmpty;
  bool get hasLocation => locationName.trim().isNotEmpty;
  bool get isExpired => DateTime.now().isAfter(expiresAt);

  NoteBubbleStyle get style => NoteStyles.resolve(
        styleId: bubbleStyle,
        bgHex: bgColorHex,
        textHex: textColorHex,
      );

  factory SocialNoteModel.fromRow(Map<String, dynamic> row) {
    final created = DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now();
    final expires = DateTime.tryParse(row['expires_at'] as String? ?? '') ??
        created.add(const Duration(hours: 24));

    return SocialNoteModel(
      uid: row['author_id'] as String? ?? '',
      username: row['username'] as String? ?? 'user',
      displayName: row['display_name'] as String? ?? 'User',
      avatar: row['avatar_url'] as String? ?? '',
      text: row['text'] as String? ?? '',
      bgColorHex: row['bg_hex'] as String? ?? '#FFFFFF',
      textColorHex: row['text_hex'] as String? ?? '#111827',
      audience: row['audience'] as String? ?? 'mutual',
      closeFriendUids: List<String>.from(row['close_friend_uids'] as List? ?? const []),
      likedBy: List<String>.from(row['liked_by'] as List? ?? const []),
      viewedBy: List<String>.from(row['viewed_by'] as List? ?? const []),
      createdAt: created,
      expiresAt: expires,
      songTitle: row['song_title'] as String? ?? '',
      songArtist: row['song_artist'] as String? ?? '',
      songUrl: row['music_url'] as String? ?? '',
      songArtworkUrl: row['song_artwork_url'] as String? ?? '',
      songPreviewUrl: row['song_preview_url'] as String? ?? '',
      songDurationS: (row['song_duration_s'] as num?)?.toInt(),
      songVideoId: row['song_video_id'] as String? ?? '',
      songStartS: (row['song_start_s'] as num?)?.toInt() ?? 0,
      gifUrl: row['gif_url'] as String? ?? '',
      gifId: row['gif_id'] as String? ?? '',
      emoji: row['emoji'] as String? ?? '',
      bubbleStyle: row['bubble_style'] as String? ?? '',
      locationName: row['location_name'] as String? ?? '',
    );
  }
}
