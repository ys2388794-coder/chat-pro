import 'package:material_ui/material_ui.dart';

import '../../core/design/dark_trust_components.dart';
import '../../core/theme/dark_trust.dart';

/// In-code bilingual strings, the app's pattern until ARB lands.
String comT(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

const TextStyle comNameStyle = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  height: 22 / 16,
  color: DarkTrust.text,
);

const TextStyle comMetaStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w400,
  height: 18 / 13,
  color: DarkTrust.textSecondary,
);

const TextStyle comLabelStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.8,
  color: DarkTrust.textTertiary,
);

/// Dark Trust list row: surface card, 18 radius, hairline, press scale.
/// Tap area is at least 48dp tall.
class ComRow extends StatelessWidget {
  const ComRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.subtitleMaxLines = 1,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
      child: Semantics(
        button: true,
        label: '$title. $subtitle',
        excludeSemantics: true,
        onTap: onTap,
        child: DarkTrustCard(
          onTap: onTap,
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DarkTrust.minTapTarget - 24),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: comNameStyle),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          maxLines: subtitleMaxLines,
                          overflow: TextOverflow.ellipsis,
                          style: comMetaStyle),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_outlined, color: DarkTrust.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 48dp icon button in the Dark Trust text colour.
class ComIconButton extends StatelessWidget {
  const ComIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(
            minWidth: DarkTrust.minTapTarget, minHeight: DarkTrust.minTapTarget),
        icon: Icon(icon, color: DarkTrust.text),
        onPressed: onPressed,
      );
}

/// Filled accent action, 48dp tall, 12 radius.
class ComPrimaryButton extends StatelessWidget {
  const ComPrimaryButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: DarkTrust.accent,
          foregroundColor: DarkTrust.canvas,
          disabledBackgroundColor: DarkTrust.accentGlow,
          minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onPressed,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      );
}

/// Dark Trust dialog shell used for the create dialogs.
Future<void> showComDialog(
  BuildContext context, {
  required String title,
  required List<Widget> fields,
  required String confirmLabel,
  required Future<void> Function(BuildContext dialogContext) onConfirm,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DarkTrust.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: DarkTrust.hairline),
      ),
      title: Text(title, style: comNameStyle.copyWith(fontSize: 18)),
      content: Column(mainAxisSize: MainAxisSize.min, children: fields),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
              foregroundColor: DarkTrust.textSecondary,
              minimumSize: const Size(DarkTrust.minTapTarget, DarkTrust.minTapTarget)),
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(comT(ctx, 'Cancel', 'إلغاء')),
        ),
        ComPrimaryButton(label: confirmLabel, onPressed: () => onConfirm(ctx)),
      ],
    ),
  );
}

InputDecoration comField(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: DarkTrust.textTertiary),
      filled: true,
      fillColor: DarkTrust.canvas,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DarkTrust.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DarkTrust.accent),
      ),
    );

/// Shown under a community's groups. Community groups are plaintext on the
/// server, so the screen says so instead of implying otherwise.
class PlaintextNote extends StatelessWidget {
  const PlaintextNote({super.key, this.community = true});

  /// True under a community's groups; false on the standalone groups list.
  final bool community;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 0),
        child: Text(
          community
              ? comT(
                  context,
                  'Messages in community groups are not end-to-end encrypted and do not disappear.',
                  'رسائل مجموعات المجتمع غير مشفرة من طرف إلى طرف ولا تختفي.',
                )
              : comT(
                  context,
                  'Messages in groups are not end-to-end encrypted and do not disappear.',
                  'رسائل المجموعات غير مشفرة من طرف إلى طرف ولا تختفي.',
                ),
          style: comMetaStyle.copyWith(fontSize: 12, color: DarkTrust.textTertiary),
        ),
      );
}

/// Load failure: says so and offers a retry, instead of an empty list that
/// looks like "no communities".
class ComLoadError extends StatelessWidget {
  const ComLoadError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: DarkTrustBanner(
          message: comT(context, "Couldn't load. Tap to retry.", 'تعذّر التحميل. اضغط لإعادة المحاولة.'),
          onTap: onRetry,
        ),
      );
}
