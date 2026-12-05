import 'package:material_ui/material_ui.dart';

import '../../core/theme/dark_trust.dart';
import '../../core/theme/dark_trust_type.dart';

/// Dark Trust building blocks for the Settings pages.
///
/// Everything here reads [DarkTrust] and [DarkTrustType] and nothing else: the
/// five colour values, alpha steps of them, and the shared type scale. Rows are
/// 18-radius surface tiles with a 12% hairline, a 36/12 squircle icon tile and a
/// 48dp-minimum target. Every interactive piece has a pressed state (a 0.98
/// scale and a hairline wash), a visible focus ring (2px accent) and a disabled
/// state (38% text, no tap, semantics marked disabled).
///
/// Direction: everything uses start/end, so the whole file mirrors under an
/// RTL [Directionality]. Chevrons and back arrows are the Material icons that
/// carry `matchTextDirection`, so they flip with the layout.
///
/// The rows deliberately do not take a count or a size by default: a row with
/// no value is correct, a plausible made-up value is a defect.

/// Smallest touch target, in logical points.
const double kSettingsMinTarget = 48;

/// Horizontal page margin.
const double kSettingsMarginH = 16;

/// Picks the Arabic or English string, the way the rest of the app does.
String tr(BuildContext context, {required String ar, required String en}) =>
    isArabicLocale(context) ? ar : en;

bool isArabic(BuildContext context) => isArabicLocale(context);

/// A full Settings page: canvas, a back button, display title, then [children].
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.showBack = true,
    this.bottomPadding = 60,
    this.titleSize,
  });

  final String title;

  /// Small label above the title. Null and empty both render nothing: a person
  /// already knows which app they are in.
  final String? eyebrow;
  final String? subtitle;
  final bool showBack;

  /// Space under the last row. The index passes the dock clearance.
  final double bottomPadding;

  /// Display title size, passed through to [SettingsHeader].
  final double? titleSize;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          children: [
            if (showBack)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, top: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SettingsBackButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
            SettingsHeader(
              eyebrow: eyebrow ?? '',
              title: title,
              subtitle: subtitle,
              titleSize: titleSize,
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 48dp back button. `Icons.arrow_back` flips under RTL, so the arrow always
/// points toward the start edge.
class SettingsBackButton extends StatelessWidget {
  const SettingsBackButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return _Pressable(
      onTap: onPressed,
      semanticLabel: MaterialLocalizations.of(context).backButtonTooltip,
      builder: (context, states) => SizedBox(
        width: kSettingsMinTarget,
        height: kSettingsMinTarget,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: states.contains(WidgetState.pressed)
                ? DarkTrust.hairlineSoft
                : null,
            border: states.contains(WidgetState.focused)
                ? Border.all(color: DarkTrust.accent, width: 2)
                : null,
          ),
          child: const Icon(Icons.arrow_back, color: DarkTrust.text, size: 22),
        ),
      ),
    );
  }
}

/// Optional label, display title, optional subtitle.
class SettingsHeader extends StatelessWidget {
  const SettingsHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    this.titleSize,
  });

  final String eyebrow;
  final String title;
  final String? subtitle;
  final double? titleSize;

  @override
  Widget build(BuildContext context) {
    final ar = isArabicLocale(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              kSettingsMarginH + 4,
              16,
              kSettingsMarginH + 4,
              4,
            ),
            child: Text(
              eyebrow,
              style: DarkTrustType.caption(ar, color: DarkTrust.accent),
            ),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            kSettingsMarginH + 4,
            8,
            kSettingsMarginH + 4,
            4,
          ),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: DarkTrustType.display(ar, size: titleSize),
            ),
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              kSettingsMarginH + 4,
              4,
              kSettingsMarginH + 4,
              12,
            ),
            child: Text(subtitle!, style: DarkTrustType.secondary(ar)),
          )
        else
          const SizedBox(height: 12),
      ],
    );
  }
}

/// A 12% hairline for places that stack rows without tiles.
class SettingsHairline extends StatelessWidget {
  const SettingsHairline({super.key});

  @override
  Widget build(BuildContext context) => const Divider(
    height: 1,
    thickness: 1,
    color: DarkTrust.hairlineSoft,
    indent: kSettingsMarginH,
    endIndent: kSettingsMarginH,
  );
}

/// Section label.
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        kSettingsMarginH + 4,
        24,
        kSettingsMarginH + 4,
        8,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: DarkTrustType.caption(
            isArabicLocale(context),
            color: DarkTrust.accent,
          ),
        ),
      ),
    );
  }
}

/// Short explanatory text under a group of rows.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        kSettingsMarginH + 4,
        8,
        kSettingsMarginH + 4,
        4,
      ),
      child: Text(
        text,
        style: DarkTrustType.secondary(isArabicLocale(context)),
      ),
    );
  }
}

/// Shared interaction shell: focus, hover, pressed, disabled.
///
/// [builder] gets the current [WidgetState]s so each caller paints its own
/// pressed and focused look. The shell owns the 0.98 press scale (skipped when
/// the platform asks to reduce motion), the keyboard activation (Enter and
/// Space) and the semantics.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.builder,
    required this.onTap,
    this.enabled = true,
    this.semanticLabel,
  });

  final Widget Function(BuildContext, Set<WidgetState>) builder;
  final VoidCallback? onTap;
  final bool enabled;
  final String? semanticLabel;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;
  bool _focused = false;
  bool _hovered = false;

  bool get _active => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final states = <WidgetState>{
      if (!_active) WidgetState.disabled,
      if (_active && _pressed) WidgetState.pressed,
      if (_active && _focused) WidgetState.focused,
      if (_active && _hovered) WidgetState.hovered,
    };
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final scale = (_active && _pressed && !reduce) ? 0.98 : 1.0;
    final body = AnimatedScale(
      scale: scale,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: widget.builder(context, states),
    );
    if (!_active) {
      return Semantics(
        enabled: false,
        label: widget.semanticLabel,
        child: body,
      );
    }
    return FocusableActionDetector(
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap!();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: true,
        label: widget.semanticLabel,
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: body,
        ),
      ),
    );
  }
}

/// A row tile: optional squircle icon, title, optional subtitle, optional meta
/// and trailing control. A tappable row with nothing trailing gets a chevron
/// that points toward the end edge in both directions.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.meta,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.icon,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;

  /// Value on the end side. Pass null when there is no real value to show.
  final String? meta;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Delete, remove, disable: danger colour, danger tint on the icon tile.
  final bool destructive;

  /// Leading outline icon in a 36/12 squircle.
  final IconData? icon;

  /// False draws the disabled look and blocks the tap. A row with no [onTap]
  /// is an information row and is not drawn as disabled.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ar = isArabicLocale(context);
    final tappable = onTap != null;
    final off = tappable && !enabled;
    final titleColor = off
        ? DarkTrust.textMuted
        : destructive
        ? DarkTrust.danger
        : DarkTrust.text;
    final showChevron =
        tappable && trailing == null && (meta == null || meta!.isEmpty);

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: kSettingsMarginH,
        vertical: 4,
      ),
      child: _Pressable(
        enabled: enabled,
        onTap: onTap,
        builder: (context, states) {
          final pressed = states.contains(WidgetState.pressed);
          final focused = states.contains(WidgetState.focused);
          return Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: pressed
                  ? Color.alphaBlend(DarkTrust.hairlineSoft, DarkTrust.surface)
                  : DarkTrust.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: focused ? DarkTrust.accent : DarkTrust.hairline,
                width: focused ? 2 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: destructive
                          ? DarkTrust.dangerTint
                          : DarkTrust.accentGlow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: off
                          ? DarkTrust.textMuted
                          : destructive
                          ? DarkTrust.danger
                          : DarkTrust.accent,
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: DarkTrustType.body(
                          ar,
                          weight: FontWeight.w500,
                          color: titleColor,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: DarkTrustType.secondary(
                            ar,
                            color: off
                                ? DarkTrust.textMuted
                                : DarkTrust.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (meta != null && meta!.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      meta!,
                      textAlign: TextAlign.end,
                      style: DarkTrustType.secondary(
                        ar,
                        color: off
                            ? DarkTrust.textMuted
                            : DarkTrust.textTertiary,
                      ),
                    ),
                  ),
                ],
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
                if (showChevron) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right,
                    size: 22,
                    color: off ? DarkTrust.textMuted : DarkTrust.textTertiary,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The "this one is selected" mark for a choice row: the shared 36/12 check
/// tile when selected, an empty 36 box of the same size otherwise, so rows do
/// not shift when the choice changes.
class SettingsCheckMark extends StatelessWidget {
  const SettingsCheckMark({super.key, required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 36,
          height: 36,
          child: selected
              ? const DecoratedBox(
                  decoration: BoxDecoration(
                    color: DarkTrust.accent,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: DarkTrust.canvas,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// A row with a switch on the end. The whole row toggles, so the target is the
/// full row height. Disabled when [onChanged] is null.
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      container: true,
      toggled: value,
      label: title,
      child: ExcludeSemantics(
        child: SettingsRow(
          title: title,
          subtitle: subtitle,
          icon: icon,
          enabled: enabled,
          onTap: () => onChanged?.call(!value),
          trailing: ExcludeFocus(
            child: IgnorePointer(
              child: Switch(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                trackColor: WidgetStateProperty.resolveWith((s) {
                  if (s.contains(WidgetState.disabled)) {
                    return s.contains(WidgetState.selected)
                        ? DarkTrust.accentGlow
                        : DarkTrust.hairlineSoft;
                  }
                  return s.contains(WidgetState.selected)
                      ? DarkTrust.accent
                      : DarkTrust.hairline;
                }),
                trackOutlineColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.selected)
                      ? const Color(0x00000000)
                      : DarkTrust.hairline,
                ),
                thumbColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.disabled)
                      ? DarkTrust.textMuted
                      : s.contains(WidgetState.selected)
                      ? DarkTrust.canvas
                      : DarkTrust.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One option for [showSettingsChoice].
class SettingsChoice<T> {
  const SettingsChoice(this.value, this.label, {this.detail});
  final T value;
  final String label;
  final String? detail;
}

/// A surface sheet with one row per option and the current one marked with the
/// check tile. Returns the picked value, or null when dismissed.
Future<T?> showSettingsChoice<T>(
  BuildContext context, {
  required String title,
  required List<SettingsChoice<T>> options,
  required T current,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: DarkTrust.surface,
    elevation: 0,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DarkTrust.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            SettingsLabel(title),
            for (final o in options)
              SettingsRow(
                title: o.label,
                subtitle: o.detail,
                onTap: () => Navigator.of(ctx).pop(o.value),
                trailing: SettingsCheckMark(selected: o.value == current),
              ),
            const SizedBox(height: 12),
          ],
        ),
      );
    },
  );
}

/// A Dark Trust dialog: surface, 20 radius, hairline, no elevation. [actions]
/// come from [SettingsDialogAction].
Future<T?> showSettingsDialog<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  required List<Widget> actions,
}) {
  return showDialog<T>(
    context: context,
    builder: (ctx) =>
        SettingsAlertDialog(title: title, content: content, actions: actions),
  );
}

/// The dialog shell, shared with dialogs that need a [StatefulBuilder] around
/// their content.
class SettingsAlertDialog extends StatelessWidget {
  const SettingsAlertDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ar = isArabicLocale(context);
    return AlertDialog(
      backgroundColor: DarkTrust.surface,
      surfaceTintColor: const Color(0x00000000),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: DarkTrust.hairline),
      ),
      titlePadding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 8),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 8),
      actionsPadding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 12),
      title: Text(title, style: DarkTrustType.title(ar)),
      content: DefaultTextStyle.merge(
        style: DarkTrustType.secondary(ar, color: DarkTrust.text),
        child: content,
      ),
      actions: actions,
    );
  }
}

/// Kept so older call sites keep compiling.
const double nameSizeForDialog = DarkTrustType.titleSize;

/// A text button for dialogs: 48dp minimum, accent (or danger), a wash when
/// pressed, a ring when focused, 38% text when disabled.
class SettingsDialogAction extends StatelessWidget {
  const SettingsDialogAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ar = isArabicLocale(context);
    final base = destructive ? DarkTrust.danger : DarkTrust.accent;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(kSettingsMinTarget, kSettingsMinTarget),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.symmetric(horizontal: 16),
        ),
        shape: WidgetStateProperty.resolveWith(
          (s) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: s.contains(WidgetState.focused)
                ? const BorderSide(color: DarkTrust.accent, width: 2)
                : BorderSide.none,
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? DarkTrust.textMuted : base,
        ),
        overlayColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.pressed))
            return destructive ? DarkTrust.dangerTint : DarkTrust.accentGlow;
          if (s.contains(WidgetState.hovered) ||
              s.contains(WidgetState.focused))
            return DarkTrust.hairlineSoft;
          return null;
        }),
        textStyle: WidgetStatePropertyAll(
          DarkTrustType.body(ar, weight: FontWeight.w500),
        ),
      ),
      child: Text(label),
    );
  }
}

/// A single-line field: surface fill, 14 radius, hairline, accent ring on
/// focus, danger ring on error, muted when disabled.
InputDecoration settingsFieldDecoration(
  BuildContext context, {
  String? label,
  String? error,
}) {
  final ar = isArabicLocale(context);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    errorText: error,
    filled: true,
    fillColor: DarkTrust.surface,
    labelStyle: DarkTrustType.secondary(ar),
    errorStyle: DarkTrustType.caption(ar, color: DarkTrust.danger),
    counterStyle: DarkTrustType.caption(ar),
    border: border(DarkTrust.hairline),
    enabledBorder: border(DarkTrust.hairline),
    disabledBorder: border(DarkTrust.hairlineSoft),
    focusedBorder: border(DarkTrust.accent, 2),
    errorBorder: border(DarkTrust.danger),
    focusedErrorBorder: border(DarkTrust.danger, 2),
  );
}

/// A one-line confirmation: surface, hairline, 14 radius, no elevation.
void showSettingsToast(BuildContext context, String message) {
  final ar = isArabicLocale(context);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: DarkTrust.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: DarkTrust.hairline),
      ),
      content: Text(
        message,
        style: DarkTrustType.body(ar, weight: FontWeight.w500),
      ),
    ),
  );
}
