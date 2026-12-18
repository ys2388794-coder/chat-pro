import 'package:material_ui/material_ui.dart';

import '../theme/editorial_tokens.dart';
import 'user_avatar.dart';

/// The row shapes of the Editorial language, in one place.
///
/// The chat list set them: a 52pt rounded-square avatar, the name at 17/w500,
/// one faint line under it, an optional trailing slot, and a hairline between
/// rows. Calls and Search reuse the same shapes so the tabs read as one app
/// instead of one screen per design era. Colours and spacing come from
/// [EditorialTokens]; nothing here introduces a value of its own.

/// Name line: 17/w500, the chat list's own size and tracking.
TextStyle editorialNameStyle(EditorialTokens t, {Color? color}) => TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w500,
  height: 1.2,
  letterSpacing: -0.2,
  color: color ?? t.ink,
);

/// Second line: 14.5 at 55% ink, the chat list's preview.
TextStyle editorialPreviewStyle(EditorialTokens t) => TextStyle(
  fontSize: 14.5,
  height: 1.25,
  color: t.inkAt(EditorialTokens.previewOpacity),
);

/// Time, counts and other small print: 12.5 at 38% ink.
TextStyle editorialMetaStyle(EditorialTokens t) =>
    TextStyle(fontSize: 12.5, height: 1.2, color: t.inkFaint);

/// The hairline under a row, at the list's 20% rule ink and half a point.
class EditorialHairline extends StatelessWidget {
  const EditorialHairline({super.key, this.inset = 0});
  final double inset;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Container(
      height: EditorialTokens.dividerThickness,
      margin: EdgeInsetsDirectional.symmetric(horizontal: inset),
      color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
    );
  }
}

/// Rounded-square contact tile, as in the design.
///
/// The picture itself comes from [UserAvatar], the one widget that knows all
/// three shapes a stored avatar comes in: an emoji, a legacy public URL, and the
/// bare object path written since avatars moved to signed links. Drawing the
/// value here directly put that path on screen as text. The square is only the
/// frame: surface fill, 16pt radius, the avatar clipped into it.
class EditorialAvatarTile extends StatelessWidget {
  const EditorialAvatarTile({
    super.key,
    this.value,
    this.name,
    this.seed,
    this.size = 52,
    this.radius = 16,
  });

  final String? value;

  /// Whose avatar this is, for the initial drawn when there is no picture.
  final String? name;

  /// Stable identity for the tint. The same person keeps the same circle for
  /// as long as their id does, on every device.
  final String? seed;

  final double size;
  final double radius;

  /// Five steps of the one accent over the raised surface. No sixth colour: a
  /// person's circle is the teal at a fixed alpha their id picks.
  static const List<double> _tintSteps = [0.10, 0.15, 0.20, 0.26, 0.32];

  static int _hash(String value) {
    var h = 0;
    for (final c in value.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  /// The circle's fill for [seed]: accent over surface at one of five steps.
  static Color tintFor(EditorialTokens t, String seed) => Color.alphaBlend(
    t.accent.withValues(alpha: _tintSteps[_hash(seed) % _tintSteps.length]),
    t.surface,
  );

  /// First letter of the name, or a neutral mark when there is no name yet.
  static String initialFor(String? name) {
    final v = (name ?? '').trim();
    if (v.isEmpty) return '?';
    return v.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final v = value?.trim() ?? '';
    final hasPhoto = v.startsWith('http://') || v.startsWith('https://');
    final hasEmoji = v.isNotEmpty && !hasPhoto;

    // A chosen emoji or an uploaded photo keeps the square frame it has today.
    if (hasPhoto || hasEmoji) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        child: UserAvatar(
          avatar: value,
          radius: size / 2,
          backgroundColor: t.surface,
          emojiSize: size * 0.5,
        ),
      );
    }

    // No picture: the person's initial on their own tinted circle.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tintFor(t, seed ?? name ?? ''),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        initialFor(name),
        style: TextStyle(
          fontSize: size * 0.38,
          fontWeight: FontWeight.w500,
          color: t.ink,
        ),
      ),
    );
  }
}

/// One row: avatar, name, one line of detail, an optional trailing control and
/// a hairline underneath. A row with no [onTap] is not tappable at all, so a
/// screen never shows a press state for something that does nothing.
class EditorialRow extends StatelessWidget {
  const EditorialRow({
    super.key,
    this.avatar,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.showDivider = true,
    this.titleColor,
    this.avatarSize = 52,
    this.seed,
  });

  final String? avatar;
  final String title;

  /// Stable identity for the avatar's tint when the person has no picture.
  final String? seed;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool showDivider;
  final Color? titleColor;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final content = Padding(
      // Tightened rhythm: 6 above and below the avatar instead of 10, so more
      // rows fit on the screen and a short list does not leave half a page
      // empty underneath.
      padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 20, 0),
      child: Column(
        children: [
          Row(
            children: [
              EditorialAvatarTile(
                value: avatar,
                name: title,
                seed: seed ?? title,
                size: avatarSize,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: editorialNameStyle(t, color: titleColor),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      subtitle!,
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ],
          ),
          const SizedBox(height: 6),
          if (showDivider) const EditorialHairline(),
        ],
      ),
    );
    if (onTap == null && onLongPress == null) return content;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashColor: t.accent.withValues(alpha: 0.06),
        highlightColor: t.accent.withValues(alpha: 0.04),
        child: content,
      ),
    );
  }
}

/// A small-caps section label, the same one the Groups screen uses.
class EditorialSectionLabel extends StatelessWidget {
  const EditorialSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        EditorialTokens.rowPaddingH,
        16,
        EditorialTokens.rowPaddingH,
        6,
      ),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: EditorialTokens.datelineSize,
          fontWeight: FontWeight.w500,
          letterSpacing: EditorialTokens.datelineTracking,
          color: t.inkFaint,
        ),
      ),
    );
  }
}

/// The one action a row or a header offers: small caps, 12pt at w600, in a box
/// that is at least 48x48 of real tap area. Tracking is dropped in Arabic,
/// where it pulls the cursive joins apart.
class EditorialTextAction extends StatelessWidget {
  const EditorialTextAction({
    super.key,
    required this.label,
    required this.onTap,
    this.accent = true,
  });

  final String label;
  final VoidCallback? onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
            child: Center(
              widthFactor: 1,
              child: Text(
                label.toUpperCase(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  letterSpacing: rtl ? 0 : 1.6,
                  fontWeight: FontWeight.w600,
                  color: accent ? t.accent : t.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small rounded button, so an action reads as tappable without a full
/// Material button. Teal label on a teal-tinted fill: the same two values, in
/// a pill instead of caps.
class EditorialPillAction extends StatelessWidget {
  const EditorialPillAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: t.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: t.accent.withValues(alpha: 0.38)),
              ),
              child: Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round action with its label underneath, the shape the Calls tab took from
/// the WhatsApp screen the owner supplied. Flat surface and hairline instead of
/// glass: the dock and the composer are the only glass in the app.
class EditorialActionTile extends StatelessWidget {
  const EditorialActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: t.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.ruleInk.withValues(alpha: 0.08)),
                ),
                child: Icon(icon, size: 26, color: t.ink),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: t.inkFaint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
