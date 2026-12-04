import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/settings/settings_ui.dart';
import '../theme/editorial_tokens.dart';

/// Ringtone selector: built-in tones or a local audio file, persisted
/// per scope (`global` or a peer uid) as `ringtone_<scope>`.
class RingtoneTile extends StatefulWidget {
  const RingtoneTile({super.key, required this.scope, this.subtitle});
  final String scope;
  final String? subtitle;

  @override
  State<RingtoneTile> createState() => _RingtoneTileState();
}

class _RingtoneTileState extends State<RingtoneTile> {
  String _current = 'classic';

  static const builtIns = <String, String>{
    'classic': 'Classic Ring',
    'chime': 'Soft Chime',
    'pulse': 'Pulse Beep',
    'vibrate': 'Vibrate only',
  };

  String get _key => 'ringtone_${widget.scope}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(() => _current = prefs.getString(_key) ?? 'classic');
      }
    });
  }

  String get _label => builtIns[_current] ??
      (_current.startsWith('/') ? _current.split('/').last : _current);

  String _builtInLabel(String key, bool ar) => switch (key) {
        'classic' => ar ? 'رنين كلاسيكي' : 'Classic Ring',
        'chime' => ar ? 'جرس هادئ' : 'Soft Chime',
        'pulse' => ar ? 'نبضة' : 'Pulse Beep',
        'vibrate' => ar ? 'اهتزاز فقط' : 'Vibrate only',
        _ => builtIns[key] ?? key,
      };

  Future<void> _pick() async {
    final ar = isArabic(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: EditorialTokens.of(context).paper,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) {
        final t = EditorialTokens.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsLabel(tr(ctx, ar: 'نغمة المكالمة', en: 'Call ringtone')),
              const SettingsHairline(),
              for (final entry in builtIns.entries)
                SettingsRow(
                  title: _builtInLabel(entry.key, ar),
                  onTap: () => Navigator.of(ctx).pop(entry.key),
                  trailing: entry.key == _current
                      ? Icon(Icons.check, color: t.accent, size: 22)
                      : const SizedBox(width: 22),
                ),
              SettingsRow(
                title: tr(ctx, ar: 'اختر من الجهاز', en: 'Choose from device'),
                onTap: () => Navigator.of(ctx).pop('__file__'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
    if (choice == null) return;
    var value = choice;
    if (choice == '__file__') {
      final result = await FilePicker.pickFiles(type: FileType.audio);
      final path = result.isEmpty ? null : result.single.path;
      if (path == null) return;
      value = path;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value);
    if (mounted) setState(() => _current = value);
  }

  @override
  Widget build(BuildContext context) {
    final ar = isArabic(context);
    final label = builtIns.containsKey(_current) ? _builtInLabel(_current, ar) : _label;
    return SettingsRow(
      title: tr(context, ar: 'نغمة المكالمة', en: 'Call ringtone'),
      subtitle: widget.subtitle ?? label,
      onTap: _pick,
    );
  }
}
