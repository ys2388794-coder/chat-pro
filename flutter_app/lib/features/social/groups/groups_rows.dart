part of 'groups_screen.dart';

// The rows a group screen is made of: one entry's data, the row that draws it,
// a section label, and the small generic row. Moved out of the screen file so
// that file holds the screen; nothing here changed.
class _GroupEntry {
  _GroupEntry(this.row, this.members);
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> members;
  String get id => row['id'] as String? ?? '';
  String get name => row['title'] as String? ?? 'Group';
  String get avatar => (row['avatar_url'] as String?)?.isNotEmpty == true
      ? row['avatar_url'] as String
      : '👥';
}

// Editorial rows: gutters, name, preview and meta sizes all come from
// EditorialTokens. Only the 48dp touch target and field size are local.
const double _kTouch = 48;
const double _kFieldSize = 16;

/// In-code bilingual strings, the app's pattern until ARB lands.
String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

TextStyle _nameStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.nameSize,
  fontWeight: FontWeight.w500,
  letterSpacing: EditorialTokens.nameTracking,
  color: t.ink,
);

TextStyle _metaStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.previewSize,
  fontWeight: FontWeight.w400,
  color: t.inkFaint,
);

TextStyle _datelineStyle(EditorialTokens t) => TextStyle(
  fontSize: EditorialTokens.datelineSize,
  fontWeight: FontWeight.w500,
  letterSpacing: EditorialTokens.datelineTracking,
  color: t.inkFaint,
);

Color _rule(EditorialTokens t) =>
    t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity);

ButtonStyle _textButton(EditorialTokens t) => TextButton.styleFrom(
  foregroundColor: t.accent,
  minimumSize: const Size(_kTouch, _kTouch),
  textStyle: const TextStyle(
    fontSize: _kFieldSize,
    fontWeight: FontWeight.w500,
  ),
);

InputDecoration _field(EditorialTokens t, String label) {
  final line = UnderlineInputBorder(
    borderSide: BorderSide(
      color: _rule(t),
      width: EditorialTokens.dividerThickness,
    ),
  );
  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(
      fontSize: _kFieldSize,
      fontWeight: FontWeight.w400,
      color: t.inkFaint,
    ),
    filled: false,
    border: line,
    enabledBorder: line,
    focusedBorder: UnderlineInputBorder(
      borderSide: BorderSide(color: t.accent, width: 1),
    ),
    contentPadding: const EdgeInsets.symmetric(vertical: 14),
  );
}

/// One text-only row: name on the left, member count as small caps on the
/// right, hairline underneath. No picture: avatars stay on the list and thread.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.onOpen,
    required this.onSettings,
  });
  final _GroupEntry group;
  final VoidCallback onOpen;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
                EditorialTokens.rowPaddingH / 2,
                EditorialTokens.rowPaddingV,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      group.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _nameStyle(t),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    _t(
                      context,
                      '${group.members.length} members',
                      '${group.members.length} أعضاء',
                    ).toUpperCase(),
                    style: TextStyle(
                      fontSize: EditorialTokens.timeSize,
                      fontWeight: FontWeight.w500,
                      letterSpacing: EditorialTokens.timeTracking,
                      color: t.inkFaint,
                    ),
                  ),
                  IconButton(
                    tooltip: _t(
                      context,
                      'Group Settings & Roles',
                      'إعدادات المجموعة والأدوار',
                    ),
                    constraints: const BoxConstraints(
                      minWidth: _kTouch,
                      minHeight: _kTouch,
                    ),
                    icon: Icon(
                      Icons.admin_panel_settings_outlined,
                      color: t.ink,
                    ),
                    onPressed: onSettings,
                  ),
                ],
              ),
            ),
          ),
        ),
        Divider(
          height: EditorialTokens.dividerThickness,
          thickness: EditorialTokens.dividerThickness,
          indent: EditorialTokens.dividerInset,
          endIndent: EditorialTokens.dividerInset,
          color: _rule(t),
        ),
      ],
    );
  }
}

/// Small-caps section label, same eyebrow style as the header.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        EditorialTokens.rowPaddingH,
        26,
        EditorialTokens.rowPaddingH,
        10,
      ),
      child: Text(text, style: _datelineStyle(t)),
    );
  }
}

/// A navigation row (Communities, Find friends): name, one line of
/// description, hairline underneath. Pushes a real screen via [onTap].
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
                EditorialTokens.rowPaddingH,
                EditorialTokens.rowPaddingV,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: _nameStyle(t)),
                        const SizedBox(height: 4),
                        Text(subtitle, style: _metaStyle(t)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: t.inkFaint),
                ],
              ),
            ),
          ),
        ),
        Divider(
          height: EditorialTokens.dividerThickness,
          thickness: EditorialTokens.dividerThickness,
          indent: EditorialTokens.dividerInset,
          endIndent: EditorialTokens.dividerInset,
          color: _rule(t),
        ),
      ],
    );
  }
}
