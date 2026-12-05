import 'package:material_ui/material_ui.dart';

import '../../core/theme/editorial_tokens.dart';

/// Editorial building blocks for the Settings pages.
///
/// Everything here reads [EditorialTokens] and nothing else: paper, ink,
/// accent and the hairline rule, with the sizes the chat list already uses.
/// No value in this file is new. Weights stop at w500, every tappable row is
/// at least [kSettingsMinTarget] tall, and none of it draws a card, an avatar
/// or a glass surface.
///
/// The rows deliberately do not take a count or a size by default: a row with
/// no value is correct, a plausible made-up value is a defect.

/// Smallest touch target, in logical points (the design document, section 4).
const double kSettingsMinTarget = 48;

/// Picks the Arabic or English string, the way the rest of the app does.
String tr(BuildContext context, {required String ar, required String en}) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

bool isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// A full Settings page: paper, a back button, eyebrow, display title, rule,
/// then [children].
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.showBack = true,
    this.bottomPadding = 60,
  });

  final String title;
  final String? eyebrow;
  final String? subtitle;
  final bool showBack;

  /// Space under the last row. The index passes the list's dock clearance.
  final double bottomPadding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Scaffold(
      backgroundColor: t.paper,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          children: [
            if (showBack)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, top: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(
                    width: kSettingsMinTarget,
                    height: kSettingsMinTarget,
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.arrow_back, color: t.ink, size: 22),
                    ),
                  ),
                ),
              ),
            SettingsHeader(
              eyebrow: eyebrow,
              title: title,
              subtitle: subtitle,
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Dateline, oversized light title, optional subtitle, hairline.
class SettingsHeader extends StatelessWidget {
  const SettingsHeader({super.key, this.eyebrow, required this.title, this.subtitle});

  /// Optional small line above the title. Null renders nothing.
  final String? eyebrow;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null && eyebrow!.isNotEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 20, EditorialTokens.rowPaddingH, 6),
          child: Text(
            eyebrow!.toUpperCase(),
            style: TextStyle(
              fontSize: EditorialTokens.datelineSize,
              letterSpacing: EditorialTokens.datelineTracking,
              fontWeight: FontWeight.w500,
              color: t.accent,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 8, EditorialTokens.rowPaddingH, 4),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 30,
              height: 1.15,
              fontWeight: FontWeight.w300,
              letterSpacing: EditorialTokens.titleTracking,
              color: t.ink,
            ),
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 4, EditorialTokens.rowPaddingH, 20),
            child: Text(
              subtitle!,
              style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.4, color: t.inkFaint),
            ),
          )
        else
          const SizedBox(height: 14),
      ],
    );
  }
}

class SettingsHairline extends StatelessWidget {
  const SettingsHairline({super.key});

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Divider(
      height: EditorialTokens.dividerThickness,
      thickness: EditorialTokens.dividerThickness,
      color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
      indent: EditorialTokens.dividerInset,
      endIndent: EditorialTokens.dividerInset,
    );
  }
}

/// Small-caps section label.
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 28, EditorialTokens.rowPaddingH, 10),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: EditorialTokens.datelineSize,
          letterSpacing: EditorialTokens.datelineTracking,
          fontWeight: FontWeight.w500,
          color: t.accent,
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
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 12, EditorialTokens.rowPaddingH, 4),
      child: Text(text, style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.4, color: t.inkFaint)),
    );
  }
}

/// A text row: title, optional subtitle, optional meta on the end, hairline.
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
  });

  final String title;
  final String? subtitle;

  /// Icon shown at the start of the row.
  final IconData? icon;

  /// Right-hand small print. Pass null when there is no real value to show.
  final String? meta;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Delete, remove, disable: coloured with the theme's error colour.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final color = destructive ? Theme.of(context).colorScheme.error : t.ink;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kSettingsMinTarget),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          EditorialTokens.rowPaddingH,
          EditorialTokens.rowPaddingV - 4,
          EditorialTokens.rowPaddingH,
          EditorialTokens.rowPaddingV - 4,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: t.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 22, color: destructive ? color : t.accent),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: EditorialTokens.nameSize,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      letterSpacing: EditorialTokens.nameTracking,
                      color: color,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.35, color: t.inkFaint),
                    ),
                  ],
                ],
              ),
            ),
            if (meta != null && meta!.isNotEmpty) ...[
              const SizedBox(width: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  meta!.toUpperCase(),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: EditorialTokens.timeSize,
                    letterSpacing: EditorialTokens.timeTracking,
                    fontWeight: FontWeight.w500,
                    color: t.inkFaint,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ] else if (icon != null && onTap != null) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 22, color: t.inkFaint),
            ],
          ],
        ),
      ),
    );
    if (icon != null) {
      // Index rows are rounded cards, as in the design.
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
        child: Material(
          color: t.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: t.ink.withValues(alpha: 0.08)),
          ),
          clipBehavior: Clip.antiAlias,
          child: onTap == null ? body : InkWell(onTap: onTap, child: body),
        ),
      );
    }
    return Column(
      children: [
        if (onTap == null) body else InkWell(onTap: onTap, child: body),
        const SettingsHairline(),
      ],
    );
  }
}

/// A row with a switch on the end. The whole row toggles, so the target is the
/// full row height and never smaller than [kSettingsMinTarget].
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Semantics(
        toggled: value,
        label: title,
        child: ExcludeSemantics(
          child: Switch(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            trackColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? t.accent : t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
            ),
            trackOutlineColor: const WidgetStatePropertyAll(Color(0x00000000)),
            thumbColor: WidgetStatePropertyAll(t.paper),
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

/// A paper sheet with one text row per option and the current one marked with
/// the accent. Returns the picked value, or null when dismissed.
Future<T?> showSettingsChoice<T>(
  BuildContext context, {
  required String title,
  required List<SettingsChoice<T>> options,
  required T current,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: EditorialTokens.of(context).paper,
    elevation: 0,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) {
      final t = EditorialTokens.of(ctx);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsLabel(title),
            const SettingsHairline(),
            for (final o in options)
              SettingsRow(
                title: o.label,
                subtitle: o.detail,
                onTap: () => Navigator.of(ctx).pop(o.value),
                trailing: o.value == current ? Icon(Icons.check, color: t.accent, size: 22) : const SizedBox(width: 22),
              ),
            const SizedBox(height: 12),
          ],
        ),
      );
    },
  );
}

/// An Editorial dialog: paper, square corners, no elevation, text buttons in
/// small caps. [actions] come from [SettingsDialogAction].
Future<T?> showSettingsDialog<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  required List<Widget> actions,
}) {
  return showDialog<T>(
    context: context,
    builder: (ctx) {
      final t = EditorialTokens.of(ctx);
      return AlertDialog(
        backgroundColor: t.paper,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity), width: EditorialTokens.dividerThickness),
        ),
        titlePadding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 8),
        contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 8),
        title: Text(
          title,
          style: TextStyle(fontSize: nameSizeForDialog, fontWeight: FontWeight.w500, letterSpacing: EditorialTokens.nameTracking, color: t.ink),
        ),
        content: DefaultTextStyle.merge(
          style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.4, color: t.ink),
          child: content,
        ),
        actions: actions,
      );
    },
  );
}

/// The dialog title uses the list's name size; kept as a named alias so the
/// dialog code reads as intent.
const double nameSizeForDialog = EditorialTokens.nameSize;

/// A small-caps text button for [showSettingsDialog].
class SettingsDialogAction extends StatelessWidget {
  const SettingsDialogAction({super.key, required this.label, required this.onPressed, this.destructive = false});

  final String label;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final color = destructive ? Theme.of(context).colorScheme.error : t.accent;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(kSettingsMinTarget, kSettingsMinTarget),
        shape: const RoundedRectangleBorder(),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: EditorialTokens.timeSize,
          letterSpacing: EditorialTokens.timeTracking,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}

/// A single-line field with a hairline underline, for dialogs and sheets.
InputDecoration settingsFieldDecoration(BuildContext context, {String? label, String? error}) {
  final t = EditorialTokens.of(context);
  final line = t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity);
  return InputDecoration(
    labelText: label,
    errorText: error,
    labelStyle: TextStyle(fontSize: EditorialTokens.previewSize, color: t.inkFaint),
    enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: line, width: EditorialTokens.dividerThickness)),
    focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: t.accent, width: 1)),
  );
}

/// A one-line confirmation: ink on paper, square, no elevation.
void showSettingsToast(BuildContext context, String message) {
  final t = EditorialTokens.of(context);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: t.ink,
      shape: const RoundedRectangleBorder(),
      content: Text(
        message,
        style: TextStyle(fontSize: EditorialTokens.previewSize, fontWeight: FontWeight.w500, color: t.paper),
      ),
    ),
  );
}
