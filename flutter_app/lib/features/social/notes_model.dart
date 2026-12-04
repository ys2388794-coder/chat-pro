import 'package:flutter/foundation.dart';

/// Who can view a 24-hour Note.
enum NoteAudience {
  mutuals('mutuals', 'Mutuals', 'Shared with mutuals'),
  closeFriends('close_friends', 'Close Friends', 'Shared with Close Friends');

  const NoteAudience(this.dbValue, this.label, this.sharedLabel);

  final String dbValue;
  final String label;
  final String sharedLabel;

  /// Parses canonical (`mutuals`, `close_friends`) and legacy (`mutual`, `close`) values.
  static NoteAudience parse(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized == 'close_friends' || normalized == 'close') {
      return NoteAudience.closeFriends;
    }
    return NoteAudience.mutuals;
  }
}

/// Optional song metadata attached to a Note.
@immutable
class NoteSong {
  const NoteSong({
    required this.title,
    this.artist = '',
    this.url = '',
  });

  final String title;
  final String artist;
  final String url;

  bool get isEmpty => title.trim().isEmpty;
  bool get isNotEmpty => !isEmpty;

  String get displayLabel {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanArtist.isEmpty) return cleanTitle;
    return '$cleanTitle · $cleanArtist';
  }
}

/// A single user's like on a Note (`public.note_likes`, keyed by `clerk_user_id`).
@immutable
class NoteLike {
  const NoteLike({
    required this.id,
    required this.noteId,
    required this.clerkUserId,
    required this.createdAt,
    this.displayName = '',
    this.username = '',
    this.avatar = '🦊',
  });

  final String id;
  final String noteId;
  final String clerkUserId;
  final DateTime createdAt;
  final String displayName;
  final String username;
  final String avatar;

  factory NoteLike.fromRow(Map<String, dynamic> row) {
    final profile = row['profiles'] is Map
        ? Map<String, dynamic>.from(row['profiles'] as Map)
        : const <String, dynamic>{};
    final clerkId = (row['clerk_user_id'] as String?) ??
        (row['user_id'] as String?) ??
        '';
    return NoteLike(
      id: (row['id'] as String?) ?? '${row['note_id']}_$clerkId',
      noteId: (row['note_id'] as String?) ?? '',
      clerkUserId: clerkId,
      createdAt:
          DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now().toUtc(),
      displayName: (row['display_name'] as String?) ??
          (profile['display_name'] as String?) ??
          '',
      username: (row['username'] as String?) ??
          (profile['username'] as String?) ??
          '',
      avatar: (row['avatar_url'] as String?) ??
          (profile['avatar_url'] as String?) ??
          '🦊',
    );
  }
}

/// A reply left on a Note (`public.note_replies`), also delivered to the 1:1 chat with the author.
@immutable
class NoteReply {
  const NoteReply({
    required this.id,
    required this.noteId,
    required this.clerkUserId,
    required this.noteAuthorClerkUserId,
    required this.body,
    required this.createdAt,
    this.displayName = '',
    this.username = '',
    this.avatar = '🦊',
    this.conversationId,
    this.messageId,
  });

  final String id;
  final String noteId;
  final String clerkUserId;
  final String noteAuthorClerkUserId;
  final String body;
  final DateTime createdAt;
  final String displayName;
  final String username;
  final String avatar;
  final String? conversationId;
  final String? messageId;

  factory NoteReply.fromRow(Map<String, dynamic> row) {
    final profile = row['profiles'] is Map
        ? Map<String, dynamic>.from(row['profiles'] as Map)
        : const <String, dynamic>{};
    final clerkId = (row['clerk_user_id'] as String?) ?? '';
    return NoteReply(
      id: (row['id'] as String?) ?? '',
      noteId: (row['note_id'] as String?) ?? '',
      clerkUserId: clerkId,
      noteAuthorClerkUserId: (row['note_author_clerk_user_id'] as String?) ?? '',
      body: (row['body'] as String?) ?? '',
      createdAt:
          DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now().toUtc(),
      displayName: (row['display_name'] as String?) ??
          (profile['display_name'] as String?) ??
          '',
      username: (row['username'] as String?) ??
          (profile['username'] as String?) ??
          '',
      avatar: (row['avatar_url'] as String?) ??
          (profile['avatar_url'] as String?) ??
          '🦊',
      conversationId: row['conversation_id'] as String?,
      messageId: row['message_id'] as String?,
    );
  }
}

/// Bubble style preset (background + foreground hex colors).
@immutable
class NoteColorPreset {
  const NoteColorPreset({
    required this.label,
    required this.bgHex,
    required this.textHex,
  });

  final String label;
  final String bgHex;
  final String textHex;

  static const List<NoteColorPreset> presets = [
    NoteColorPreset(label: 'Classic', bgHex: '#FFFFFF', textHex: '#111827'),
    NoteColorPreset(label: 'Midnight', bgHex: '#1E2433', textHex: '#F9FAFB'),
    NoteColorPreset(label: 'Indigo', bgHex: '#5B4BDB', textHex: '#FFFFFF'),
    NoteColorPreset(label: 'Emerald', bgHex: '#00A884', textHex: '#FFFFFF'),
    NoteColorPreset(label: 'Amber', bgHex: '#FDE68A', textHex: '#78350F'),
    NoteColorPreset(label: 'Rose', bgHex: '#FCE7F3', textHex: '#831843'),
    NoteColorPreset(label: 'Ocean', bgHex: '#0284C7', textHex: '#FFFFFF'),
    NoteColorPreset(label: 'Coral', bgHex: '#FF6B5E', textHex: '#FFFFFF'),
  ];

  /// Additional background hex swatches for custom color picking.
  static const List<String> customBgSwatches = [
    '#FFFFFF',
    '#1E2433',
    '#5B4BDB',
    '#00A884',
    '#0284C7',
    '#FF6B5E',
    '#FDE68A',
    '#FCE7F3',
    '#DDD6FE',
    '#D1FAE5',
    '#FED7AA',
    '#0F172A',
  ];

  /// Foreground text color swatches for custom contrast selection.
  static const List<String> customTextSwatches = [
    '#111827',
    '#FFFFFF',
    '#F9FAFB',
    '#78350F',
    '#831843',
    '#312E81',
    '#064E3B',
  ];
}

/// Validation & constraints for P1 Notes.
class NoteValidation {
  NoteValidation._();

  /// Strict 60-character limit (mirrors PostgreSQL `char_length(text) <= 60`).
  static const int maxTextLength = 60;

  /// Every note expires 24 hours after creation.
  static const Duration noteTtl = Duration(hours: 24);

  static final RegExp _hexPattern = RegExp(r'^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$');

  /// Counts Unicode code points (matches PostgreSQL `char_length`).
  static int charCount(String text) => text.runes.length;

  /// Returns true when [text] is at most [maxTextLength] characters.
  static bool isWithinCharLimit(String text) => charCount(text) <= maxTextLength;

  /// Truncates [text] cleanly on Unicode rune boundaries to [maxTextLength].
  static String truncateToLimit(String text) {
    final runes = text.runes;
    if (runes.length <= maxTextLength) return text;
    return String.fromCharCodes(runes.take(maxTextLength));
  }

  /// Validates a note submission. Returns an error message, or `null` when valid.
  static String? validateNoteInput({
    required String text,
    NoteSong? song,
  }) {
    final trimmed = text.trim();
    final hasSong = song != null && song.isNotEmpty;
    if (trimmed.isEmpty && !hasSong) {
      return 'Add a short thought or attach a song.';
    }
    if (charCount(trimmed) > maxTextLength) {
      return 'Notes must be $maxTextLength characters or fewer.';
    }
    return null;
  }

  /// Validates a reply message before routing to the 1:1 chat.
  static String? validateReply(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return 'Write a reply first.';
    }
    if (charCount(trimmed) > 1000) {
      return 'Reply is too long.';
    }
    return null;
  }

  static bool isValidHexColor(String hex) => _hexPattern.hasMatch(hex.trim());

  static String normalizeHexColor(String hex, {String fallback = '#FFFFFF'}) {
    final clean = hex.trim().toUpperCase();
    final withHash = clean.startsWith('#') ? clean : '#$clean';
    return _hexPattern.hasMatch(withHash) ? withHash : fallback;
  }
}

/// Data model representing a 24-hour Note stored in Supabase `public.notes`
/// (keyed by Clerk user id `clerk_user_id`).
@immutable
class SocialNoteModel {
  const SocialNoteModel({
    required this.id,
    required this.clerkUserId,
    required this.username,
    required this.displayName,
    required this.avatar,
    required this.text,
    required this.bgColorHex,
    required this.textColorHex,
    required this.audience,
    required this.createdAt,
    required this.expiresAt,
    this.closeFriendUids = const [],
    this.likes = const [],
    this.replies = const [],
    this.songTitle = '',
    this.songArtist = '',
    this.songUrl = '',
  });

  final String id;
  final String clerkUserId;
  final String username;
  final String displayName;
  final String avatar;
  final String text;
  final String bgColorHex;
  final String textColorHex;
  final NoteAudience audience;
  final List<String> closeFriendUids;
  final List<NoteLike> likes;
  final List<NoteReply> replies;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String songTitle;
  final String songArtist;
  final String songUrl;

  /// Alias for the author's Clerk user id.
  String get uid => clerkUserId;

  bool get hasMusic => songTitle.trim().isNotEmpty;

  NoteSong? get song => hasMusic
      ? NoteSong(title: songTitle, artist: songArtist, url: songUrl)
      : null;

  /// Returns true when the note has reached or passed its 24-hour [expiresAt] instant.
  bool isExpiredAt(DateTime now) => !now.toUtc().isBefore(expiresAt.toUtc());

  bool get isExpired => isExpiredAt(DateTime.now());

  Duration timeRemainingAt(DateTime now) {
    final diff = expiresAt.toUtc().difference(now.toUtc());
    return diff.isNegative ? Duration.zero : diff;
  }

  bool isLikedBy(String viewerClerkUserId) =>
      likes.any((l) => l.clerkUserId == viewerClerkUserId);

  int get likeCount => likes.length;
  int get replyCount => replies.length;

  List<String> get likedBy => likes.map((l) => l.clerkUserId).toList(growable: false);

  factory SocialNoteModel.fromRow(
    Map<String, dynamic> row, {
    List<NoteLike>? likes,
    List<NoteReply>? replies,
  }) {
    final profile = row['profiles'] is Map
        ? Map<String, dynamic>.from(row['profiles'] as Map)
        : const <String, dynamic>{};

    final clerkId = (row['clerk_user_id'] as String?) ??
        (row['author_id'] as String?) ??
        '';
    final noteId = (row['id'] as String?) ?? clerkId;
    final created =
        DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now().toUtc();
    final expires = DateTime.tryParse(row['expires_at'] as String? ?? '') ??
        created.add(NoteValidation.noteTtl);

    final parsedLikes = likes ??
        (row['note_likes'] is List
            ? (row['note_likes'] as List)
                .map((e) => NoteLike.fromRow(Map<String, dynamic>.from(e as Map)))
                .toList()
            : (row['liked_by'] is List
                ? (row['liked_by'] as List)
                    .map(
                      (uid) => NoteLike(
                        id: '${noteId}_$uid',
                        noteId: noteId,
                        clerkUserId: uid.toString(),
                        createdAt: created,
                      ),
                    )
                    .toList()
                : const <NoteLike>[]));

    final parsedReplies = replies ??
        (row['note_replies'] is List
            ? (row['note_replies'] as List)
                .map((e) => NoteReply.fromRow(Map<String, dynamic>.from(e as Map)))
                .toList()
            : const <NoteReply>[]);

    final rawAvatar = (row['avatar_url'] as String?) ??
        (profile['avatar_url'] as String?) ??
        '';

    return SocialNoteModel(
      id: noteId,
      clerkUserId: clerkId,
      username: (row['username'] as String?) ??
          (profile['username'] as String?) ??
          'user',
      displayName: (row['display_name'] as String?) ??
          (profile['display_name'] as String?) ??
          'User',
      avatar: rawAvatar.isNotEmpty ? rawAvatar : '🦊',
      text: (row['text'] as String?) ?? '',
      bgColorHex: NoteValidation.normalizeHexColor(
        (row['bg_color_hex'] as String?) ??
            (row['bg_hex'] as String?) ??
            '#FFFFFF',
      ),
      textColorHex: NoteValidation.normalizeHexColor(
        (row['text_color_hex'] as String?) ??
            (row['text_hex'] as String?) ??
            '#111827',
        fallback: '#111827',
      ),
      audience: NoteAudience.parse(row['audience'] as String?),
      closeFriendUids:
          List<String>.from(row['close_friend_uids'] as List? ?? const []),
      likes: parsedLikes,
      replies: parsedReplies,
      createdAt: created,
      expiresAt: expires,
      songTitle: (row['song_title'] as String?) ?? '',
      songArtist: (row['song_artist'] as String?) ?? '',
      songUrl: (row['song_url'] as String?) ??
          (row['music_url'] as String?) ??
          '',
    );
  }

  Map<String, dynamic> toUpsertPayload() => {
        'clerk_user_id': clerkUserId,
        'text': text.trim(),
        'bg_color_hex': NoteValidation.normalizeHexColor(bgColorHex),
        'text_color_hex':
            NoteValidation.normalizeHexColor(textColorHex, fallback: '#111827'),
        'song_title': songTitle.trim(),
        'song_artist': songArtist.trim(),
        'song_url': songUrl.trim(),
        'audience': audience.dbValue,
        'created_at': createdAt.toUtc().toIso8601String(),
        'expires_at': expiresAt.toUtc().toIso8601String(),
      };

  SocialNoteModel copyWith({
    String? id,
    String? clerkUserId,
    String? username,
    String? displayName,
    String? avatar,
    String? text,
    String? bgColorHex,
    String? textColorHex,
    NoteAudience? audience,
    List<String>? closeFriendUids,
    List<NoteLike>? likes,
    List<NoteReply>? replies,
    DateTime? createdAt,
    DateTime? expiresAt,
    String? songTitle,
    String? songArtist,
    String? songUrl,
  }) {
    return SocialNoteModel(
      id: id ?? this.id,
      clerkUserId: clerkUserId ?? this.clerkUserId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatar: avatar ?? this.avatar,
      text: text ?? this.text,
      bgColorHex: bgColorHex ?? this.bgColorHex,
      textColorHex: textColorHex ?? this.textColorHex,
      audience: audience ?? this.audience,
      closeFriendUids: closeFriendUids ?? this.closeFriendUids,
      likes: likes ?? this.likes,
      replies: replies ?? this.replies,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      songTitle: songTitle ?? this.songTitle,
      songArtist: songArtist ?? this.songArtist,
      songUrl: songUrl ?? this.songUrl,
    );
  }
}

/// Relationship context for client-side audience filtering (mirrors server RLS).
@immutable
class NoteAudienceContext {
  const NoteAudienceContext({
    required this.viewerClerkUserId,
    this.mutualClerkUserIds = const {},
    this.closeFriendAuthorClerkUserIds = const {},
    this.blockedClerkUserIds = const {},
  });

  /// Signed-in viewer's Clerk user id (e.g. `user_abc`).
  final String viewerClerkUserId;

  /// Clerk user ids that have a mutual friendship with [viewerClerkUserId].
  final Set<String> mutualClerkUserIds;

  /// Authors who have included [viewerClerkUserId] in their Close Friends list.
  final Set<String> closeFriendAuthorClerkUserIds;

  /// Clerk user ids blocked in either direction.
  final Set<String> blockedClerkUserIds;
}

/// Client-side expiry & audience filtering (defense-in-depth alongside Supabase RLS).
class NoteFilter {
  NoteFilter._();

  /// Returns true iff [note] is unexpired at [now] and visible to [context].
  static bool isVisibleTo(
    SocialNoteModel note,
    NoteAudienceContext context, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    if (note.isExpiredAt(clock)) return false;

    if (note.clerkUserId == context.viewerClerkUserId) return true;
    if (context.blockedClerkUserIds.contains(note.clerkUserId)) return false;

    switch (note.audience) {
      case NoteAudience.mutuals:
        return context.mutualClerkUserIds.contains(note.clerkUserId);
      case NoteAudience.closeFriends:
        return context.closeFriendAuthorClerkUserIds.contains(note.clerkUserId) ||
            note.closeFriendUids.contains(context.viewerClerkUserId);
    }
  }

  /// Filters out expired and unauthorized notes, sorted newest first.
  static List<SocialNoteModel> filterVisible(
    Iterable<SocialNoteModel> notes,
    NoteAudienceContext context, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final visible = notes
        .where((n) => isVisibleTo(n, context, now: clock))
        .toList();
    visible.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return visible;
  }
}

/// Formatting helpers for routing Note replies into the 1:1 chat with the author.
class NoteReplyFormatter {
  NoteReplyFormatter._();

  static String formatReplyMessage(SocialNoteModel note, String replyText) {
    final cleanReply = replyText.trim();
    final cleanNoteText = note.text.trim();
    if (cleanNoteText.isNotEmpty) {
      return 'Replied to your note ("$cleanNoteText"):\n$cleanReply';
    }
    if (note.hasMusic) {
      return 'Replied to your note (🎵 ${note.songTitle.trim()}):\n$cleanReply';
    }
    return cleanReply;
  }

  static Map<String, dynamic> buildReplyMetadata(
    SocialNoteModel note, {
    String? noteReplyId,
  }) {
    return {
      'kind': 'note_reply',
      'note_id': note.id,
      'note_author_clerk_user_id': note.clerkUserId,
      if (note.text.trim().isNotEmpty) 'note_text': note.text.trim(),
      if (note.hasMusic) 'note_song_title': note.songTitle.trim(),
      if (note.songArtist.trim().isNotEmpty)
        'note_song_artist': note.songArtist.trim(),
      if (noteReplyId != null && noteReplyId.isNotEmpty)
        'note_reply_id': noteReplyId,
    };
  }
}
