import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/dark_trust.dart';
import '../../core/widgets/user_avatar.dart';
import '../../core/widgets/avatar_ref.dart';

/// Cover shape taken from the reference composition: the cover photo area is
/// 311 wide by 260 tall (width / height).
const double kProfileCoverAspect = 311 / 260;

/// Avatar tile edge and corner radius, from the reference (a squircle tile).
const double kProfileAvatarSize = 84;
const double kProfileAvatarRadius = 24;

/// How far the avatar tile rises over the bottom edge of the cover.
const double kProfileAvatarOverlap = 48;

/// Drawn size of the story plus. The tap area around it is 48dp.
const double kProfileStoryPlusSize = 24;

/// Cover, avatar tile and identity line for the profile screen.
///
/// The reference cover is a photograph. This draws the same shape from the
/// Dark Trust values only (surface fading into canvas with an accent glow), so
/// no stock image ships and no other hue enters the app.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.displayName,
    required this.username,
    required this.avatar,
    this.onStoryTap,
    this.actions = const [],
    this.storyTooltip = 'Add to story',
    this.resolveAvatarUrl,
  });

  /// Turns a stored avatar value (legacy public URL or bare object path) into a
  /// drawable signed URL. Null draws a stored http(s) URL as is.
  final Future<String?> Function(String stored)? resolveAvatarUrl;

  final String displayName;
  final String username;
  final String? avatar;

  /// Non-null shows the small story plus on the avatar (own profile only).
  final VoidCallback? onStoryTap;

  /// Buttons on the right of the name row. Each must keep a 48dp target.
  final List<Widget> actions;
  final String storyTooltip;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final coverHeight = width / kProfileCoverAspect;
        const plusBox = DarkTrust.minTapTarget;
        // Avatar tile plus room for the 48dp story target at its corner.
        const tileBox = kProfileAvatarSize + 18;
        final avatarTop = coverHeight - kProfileAvatarOverlap;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              key: const Key('profile_header_stack'),
              height: avatarTop + tileBox,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: coverHeight,
                    child: const _Cover(key: Key('profile_cover')),
                  ),
                  PositionedDirectional(
                    start: 20,
                    top: avatarTop,
                    width: tileBox,
                    height: tileBox,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        PositionedDirectional(
                          start: 0,
                          top: 0,
                          child: ProfileAvatarTile(
                            key: const Key('profile_avatar'),
                            avatar: avatar,
                            resolveUrl: resolveAvatarUrl,
                          ),
                        ),
                        if (onStoryTap != null)
                          PositionedDirectional(
                            // Centre of the 48dp box sits on the tile corner.
                            start: kProfileAvatarSize - 30,
                            top: kProfileAvatarSize - 30,
                            width: plusBox,
                            height: plusBox,
                            child: _StoryPlus(
                              onTap: onStoryTap!,
                              tooltip: storyTooltip,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          key: const Key('profile_name'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: DarkTrust.text,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '@$username',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: DarkTrust.textTertiary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DarkTrust.surface, DarkTrust.canvas],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.6, -0.9),
            radius: 1.1,
            colors: [DarkTrust.accentGlow, Color(0x0000D1A9)],
          ),
        ),
        child: SizedBox.expand(),
      ),
    );
  }
}

/// Squircle avatar. An unset avatar is a neutral grey tile with a silhouette,
/// never a coloured one. Photos and emoji fill the same tile.
class ProfileAvatarTile extends StatefulWidget {
  const ProfileAvatarTile({super.key, required this.avatar, this.resolveUrl});

  final String? avatar;
  final Future<String?> Function(String stored)? resolveUrl;

  @override
  State<ProfileAvatarTile> createState() => _ProfileAvatarTileState();
}

class _ProfileAvatarTileState extends State<ProfileAvatarTile> {
  // The photo drawn last. A new bare path takes one signing round trip, and
  // this tile always shows the same person, so keep the old photo up instead
  // of flashing the silhouette in between.
  String? _lastUrl;
  String? _lastKey;

  Widget _photo(String url, String cacheKey) => CachedNetworkImage(
        imageUrl: url,
        // A signed URL changes on every signing; the object path does not.
        cacheKey: cacheKey,
        width: kProfileAvatarSize,
        height: kProfileAvatarSize,
        fit: BoxFit.cover,
        placeholder: (_, __) => const SizedBox.shrink(),
        errorWidget: (_, __, ___) => const _Silhouette(),
      );

  @override
  Widget build(BuildContext context) {
    final value = widget.avatar?.trim() ?? '';
    final resolveUrl = widget.resolveUrl;
    final Widget content;
    if (value.isEmpty) {
      content = const _Silhouette();
    } else if (avatarNeedsSigning(value)) {
      final resolve = resolveUrl;
      if (resolve == null) {
        // Never draw a bare path as text; without a resolver it is unset.
        content = isPhotoAvatar(value) ? _photo(value, value) : const _Silhouette();
      } else {
        content = FutureBuilder<String?>(
          key: ValueKey(avatarObjectPath(value)),
          future: resolve(value),
          builder: (context, snap) {
            final url = snap.data;
            if (url != null) {
              _lastUrl = url;
              _lastKey = avatarObjectPath(value);
              return _photo(url, _lastKey!);
            }
            final held = _lastUrl;
            if (snap.connectionState != ConnectionState.done && held != null) {
              return _photo(held, _lastKey ?? held);
            }
            return const _Silhouette();
          },
        );
      }
    } else if (isPhotoAvatar(value)) {
      content = _photo(value, value);
    } else {
      content = Center(
        child: Text(value, style: const TextStyle(fontSize: 40)),
      );
    }
    return Container(
      width: kProfileAvatarSize,
      height: kProfileAvatarSize,
      decoration: BoxDecoration(
        // Neutral grey: the text value at low alpha over the canvas.
        color: Color.alphaBlend(
          DarkTrust.text.withValues(alpha: 0.16),
          DarkTrust.canvas,
        ),
        borderRadius: BorderRadius.circular(kProfileAvatarRadius),
        border: Border.all(color: DarkTrust.text, width: 3),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class _Silhouette extends StatelessWidget {
  const _Silhouette();

  @override
  Widget build(BuildContext context) => const Center(
        child: Icon(Icons.person_rounded, size: 44, color: DarkTrust.textTertiary),
      );
}

class _StoryPlus extends StatelessWidget {
  const _StoryPlus({required this.onTap, required this.tooltip});

  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Container(
              key: const Key('profile_story_plus'),
              width: kProfileStoryPlusSize,
              height: kProfileStoryPlusSize,
              decoration: BoxDecoration(
                color: DarkTrust.accent,
                shape: BoxShape.circle,
                border: Border.all(color: DarkTrust.canvas, width: 2),
              ),
              child: const Icon(Icons.add, size: 16, color: DarkTrust.canvas),
            ),
          ),
        ),
      ),
    );
  }
}
