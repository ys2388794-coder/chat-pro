import 'dart:convert';

/// Where one attachment object lives and how to open it.
///
/// The message row stores this as a single opaque string in `media_key` (and
/// mirrors it in `metadata.mediaUrl`, the field the thread already reads), so
/// no schema change is needed. Nothing in the string is a credential: the
/// bucket is private and the only way to read the object is a short-lived
/// signed URL minted for the signed-in user.
///
/// Encoded form:
///
/// ```
/// cpatt:v1:<bucket>:<wrappedKey, base64url>:<objectPath>
/// ```
///
/// `wrappedKey` is the attachment's content key sealed for the conversation by
/// `ConversationCrypto` (see `attachment_keys.dart`). It is empty for objects
/// uploaded without a peer key (group chats today) and for legacy public URLs,
/// which are still readable while the old bucket stays public.
class MediaRef {
  const MediaRef({
    required this.bucket,
    required this.path,
    this.wrappedKey = '',
    this.encrypted = false,
    this.legacyUrl,
  });

  /// Storage bucket holding the object.
  final String bucket;

  /// Object path inside the bucket, e.g. `chats/<uid>/1712_ab.jpg.cpat`.
  final String path;

  /// Content key sealed for the conversation, or empty when the bytes are not
  /// encrypted.
  final String wrappedKey;

  /// True when the object bytes are in [AttachmentCrypto] format.
  final bool encrypted;

  /// Set when this ref was read from an old row that stored a plain URL.
  final String? legacyUrl;

  static const String scheme = 'cpatt';
  static const int version = 1;

  /// Bucket that older rows and profile media still point at.
  static const String legacyBucket = 'chat-pro-media';

  bool get isLegacy => legacyUrl != null;

  bool get isReadable => bucket.isNotEmpty && path.isNotEmpty;

  /// The string to store in `messages.media_key`.
  String encode() {
    final key = wrappedKey.isEmpty
        ? ''
        : base64Url.encode(utf8.encode(wrappedKey)).replaceAll('=', '');
    return '$scheme:v$version:$bucket:$key:$path';
  }

  /// Reads a stored media value. Returns null only when [stored] is empty.
  ///
  /// Three shapes are accepted, because a thread holds all of them at once:
  ///  * this format (`cpatt:v1:...`),
  ///  * a bare object path (`chats/<uid>/...`), which is what the R2 path
  ///    writes today,
  ///  * a plain `https://` URL from before the buckets were private.
  static MediaRef? tryParse(String? stored) {
    final raw = stored?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (raw.startsWith('$scheme:')) {
      final parts = raw.split(':');
      // cpatt : v1 : bucket : key : path (path may contain ':' itself, so the
      // path is everything after the fourth separator).
      if (parts.length < 5) return null;
      if (parts[1] != 'v$version') return null;
      final bucket = parts[2];
      final keyPart = parts[3];
      final path = parts.sublist(4).join(':');
      if (bucket.isEmpty || path.isEmpty) return null;
      String wrapped = '';
      if (keyPart.isNotEmpty) {
        try {
          wrapped = utf8.decode(base64Url.decode(_pad(keyPart)));
        } catch (_) {
          return null;
        }
      }
      return MediaRef(
        bucket: bucket,
        path: path,
        wrappedKey: wrapped,
        encrypted: wrapped.isNotEmpty,
      );
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return _fromUrl(raw);
    }
    if (raw.contains('/')) {
      return MediaRef(bucket: legacyBucket, path: raw);
    }
    return null;
  }

  /// Pulls bucket and object path out of a Supabase Storage URL, whether it is
  /// a public URL, a signed URL or an authenticated object URL.
  static MediaRef? _fromUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    final bucketIndex = segments.indexOf(legacyBucket);
    final bucket = bucketIndex >= 0
        ? segments[bucketIndex]
        : (segments.length >= 2 ? segments[segments.length - 2] : '');
    if (bucket.isEmpty) return null;
    final start = bucketIndex >= 0 ? bucketIndex + 1 : segments.length - 1;
    final path = segments.sublist(start).join('/');
    if (path.isEmpty) return null;
    return MediaRef(bucket: bucket, path: path, legacyUrl: raw);
  }

  static String _pad(String value) {
    final remainder = value.length % 4;
    return remainder == 0 ? value : value + '=' * (4 - remainder);
  }

  /// A copy pointing at another bucket, used when a legacy object is rehomed.
  MediaRef withBucket(String newBucket) => MediaRef(
        bucket: newBucket,
        path: path,
        wrappedKey: wrappedKey,
        encrypted: encrypted,
        legacyUrl: legacyUrl,
      );

  @override
  String toString() => encode();
}
