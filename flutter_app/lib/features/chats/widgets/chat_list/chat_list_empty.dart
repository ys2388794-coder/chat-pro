import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';
import '../../../../core/theme/dark_trust.dart';

/// Empty state: the orbital hub, one line of copy and, when there is a real
/// action, one button. [children] holds extra rows (starter prompts).
class ChatListEmpty extends StatelessWidget {
  const ChatListEmpty({
    super.key,
    required this.message,
    this.icon = Icons.forum_outlined,
    this.actionLabel,
    this.onAction,
    this.children = const [],
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 24),
        DarkTrustOrbitalEmpty(size: 200, icon: icon),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 15, height: 1.4, color: DarkTrust.textSecondary),
          ),
        ),
        if (actionLabel != null && onAction != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DarkTrustPressScale(
              onTap: onAction,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Container(
                  key: const Key('chat-list-empty-action'),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(
                    color: DarkTrust.accent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    actionLabel!,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: DarkTrust.canvas,
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        ...children,
      ],
    );
  }
}

/// A starter prompt row. It fills the composer; it never sends.
class ChatListPromptRow extends StatelessWidget {
  const ChatListPromptRow({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: DarkTrust.hairlineSoft)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontSize: 15, color: DarkTrust.text)),
            ),
            const Icon(Icons.north_east_rounded,
                size: 15, color: DarkTrust.textTertiary),
          ],
        ),
      ),
    );
  }
}
