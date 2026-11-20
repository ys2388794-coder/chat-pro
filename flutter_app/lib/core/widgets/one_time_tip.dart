import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A subtle, dismissible coach-mark shown exactly once per feature.
///
/// Discovery flags live in SharedPreferences (`tip_voice_note`,
/// `tip_schedule_msg`, `tip_screen_share`, `tip_stories_privacy`, …):
/// the first time a screen with a new capability is opened, the tip
/// explains it once and never bothers the user again.
class OneTimeTip extends StatefulWidget {
  const OneTimeTip({
    super.key,
    required this.tipKey,
    required this.icon,
    required this.message,
  });

  /// SharedPreferences flag suffix, e.g. 'tip_voice_note'.
  final String tipKey;
  final IconData icon;
  final String message;

  @override
  State<OneTimeTip> createState() => _OneTimeTipState();
}

class _OneTimeTipState extends State<OneTimeTip> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(widget.tipKey) != true && mounted) {
        setState(() => _visible = true);
      }
    } catch (_) {}
  }

  Future<void> _dismiss() async {
    setState(() => _visible = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(widget.tipKey, true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              Icon(widget.icon, size: 20, color: theme.colorScheme.onPrimaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: _dismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
