import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  Future<void> _pick() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            for (final entry in builtIns.entries)
              ListTile(
                leading: Icon(entry.value == _label
                    ? Icons.check_circle_rounded
                    : Icons.music_note_rounded),
                title: Text(entry.value),
                onTap: () => Navigator.of(ctx).pop(entry.key),
              ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded),
              title: const Text('Choose from device…'),
              onTap: () => Navigator.of(ctx).pop('__file__'),
            ),
          ],
        ),
      ),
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
    return ListTile(
      leading: const Icon(Icons.music_note_rounded),
      title: const Text('Call ringtone'),
      subtitle: Text(widget.subtitle ?? _label),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: _pick,
    );
  }
}
