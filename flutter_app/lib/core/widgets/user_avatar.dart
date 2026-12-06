import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'avatar_ref.dart';

/// True when a stored avatar value is an uploaded photo rather than an emoji.
bool isPhotoAvatar(String? value) {
  final v = value?.trim() ?? '';
  return v.startsWith('https://') || v.startsWith('http://');
}

/// Single place that renders any user's avatar.
///
/// `profiles.avatar_url` holds an emoji (the original picker), a legacy public
/// URL of the media bucket, or a bare object path in it (see avatar_ref.dart).
/// The last two are resolved to a signed URL at render, so they keep working
/// when the bucket is private. While that resolves, and when it fails or an
/// emoji is empty, a neutral silhouette shows; a path is never drawn as text.
/// Any other http(s) URL is drawn as is.
class UserAvatar extends StatefulWidget {
  const UserAvatar({
    super.key,
    required this.avatar,
    this.radius = 20,
    this.backgroundColor,
    this.emojiSize,
    this.resolver,
    this.keepPreviousWhileLoading = false,
  });

  final String? avatar;
  final double radius;
  final Color? backgroundColor;

  /// Emoji font size. Defaults to a size that fits the circle.
  final double? emojiSize;

  /// Test hook; the app uses the shared [defaultAvatarUrlResolver].
  final AvatarUrlResolver? resolver;

  /// While a new bare path is being signed, keep drawing the photo that was
  /// showing instead of flashing the silhouette. Only for a widget that always
  /// shows the same person (own profile, the edit sheet): in a recycled list
  /// row it would show the previous row's face.
  final bool keepPreviousWhileLoading;

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  String? _lastUrl;
  String? _lastKey;

  @override
  Widget build(BuildContext context) {
    final avatar = widget.avatar;
    final radius = widget.radius;
    final backgroundColor = widget.backgroundColor;
    final emojiSize = widget.emojiSize;
    final theme = Theme.of(context);
    final bg = backgroundColor ?? theme.colorScheme.surfaceContainerHigh;
    final value = avatar?.trim() ?? '';

    Widget silhouette() => Icon(
          Icons.person_rounded,
          size: radius * 1.2,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
        );

    Widget photo(String url, String cacheKey) {
      final px = (radius * 2 * MediaQuery.devicePixelRatioOf(context)).round();
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        child: ClipOval(
          child: CachedNetworkImage(
            imageUrl: url,
            // A signed URL changes on every signing; the object path does not.
            cacheKey: cacheKey,
            width: radius * 2,
            height: radius * 2,
            fit: BoxFit.cover,
            memCacheWidth: px,
            fadeInDuration: const Duration(milliseconds: 150),
            placeholder: (_, __) => const SizedBox.shrink(),
            errorWidget: (_, __, ___) => silhouette(),
          ),
        ),
      );
    }

    if (avatarNeedsSigning(value)) {
      final path = avatarObjectPath(value)!;
      return FutureBuilder<String?>(
        key: ValueKey(path),
        future: (widget.resolver ?? defaultAvatarUrlResolver).resolve(value),
        builder: (context, snap) {
          final url = snap.data;
          if (url != null) {
            _lastUrl = url;
            _lastKey = path;
            return photo(url, path);
          }
          final held = _lastUrl;
          if (widget.keepPreviousWhileLoading &&
              snap.connectionState != ConnectionState.done &&
              held != null) {
            return photo(held, _lastKey ?? held);
          }
          return CircleAvatar(radius: radius, backgroundColor: bg, child: silhouette());
        },
      );
    }

    if (isPhotoAvatar(value)) {
      _lastUrl = value;
      _lastKey = value;
      return photo(value, value);
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: value.isEmpty
          ? silhouette()
          : Text(value, style: TextStyle(fontSize: emojiSize ?? radius * 0.95)),
    );
  }
}
