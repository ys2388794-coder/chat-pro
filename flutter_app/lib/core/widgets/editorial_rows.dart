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
    this.size = 52,
    this.radius = 16,
  });

  final String? value;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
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
  });

  final String? avatar;
  final String title;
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
      padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 0),
      child: Column(
        children: [
          Row(
            children: [
              EditorialAvatarTile(value: avatar, size: avatarSize),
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
                      const SizedBox(height: 4),
                      subtitle!,
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ],
          ),
          const SizedBox(height: 10),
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
        24,
        EditorialTokens.rowPaddingH,
        10,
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
