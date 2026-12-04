import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

/// True when a stored avatar value is an uploaded photo rather than an emoji.
bool isPhotoAvatar(String? value) {
  final v = value?.trim() ?? '';
  return v.startsWith('https://') || v.startsWith('http://');
}

/// Single place that renders any user's avatar.
///
/// `profiles.avatar_url` holds either a public photo URL (uploaded avatar) or
/// an emoji (the original picker). A photo that fails to load, and an empty
/// value, fall back to a neutral silhouette; an emoji renders as text.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.avatar,
    this.radius = 20,
    this.backgroundColor,
    this.emojiSize,
  });

  final String? avatar;
  final double radius;
  final Color? backgroundColor;

  /// Emoji font size. Defaults to a size that fits the circle.
  final double? emojiSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = backgroundColor ?? theme.colorScheme.surfaceContainerHigh;
    final value = avatar?.trim() ?? '';

    Widget silhouette() => Icon(
          Icons.person_rounded,
          size: radius * 1.2,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
        );

    if (isPhotoAvatar(value)) {
      final px = (radius * 2 * MediaQuery.devicePixelRatioOf(context)).round();
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        child: ClipOval(
          child: CachedNetworkImage(
            imageUrl: value,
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

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: value.isEmpty
          ? silhouette()
          : Text(value, style: TextStyle(fontSize: emojiSize ?? radius * 0.95)),
    );
  }
}
