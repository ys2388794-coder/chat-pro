import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';
import '../../../../core/theme/dark_trust.dart';

/// New Chat: a 56 round accent button that sits [bottomClearance] above the
/// bottom edge, so it floats above the dock instead of behind it.
///
/// The screen passes the shell dock's own footprint (the same value
/// `DockClearFab` uses), so the button's position follows the dock.
class ChatListNewChatButton extends StatelessWidget {
  const ChatListNewChatButton({
    super.key,
    required this.onPressed,
    required this.bottomClearance,
  });

  final VoidCallback onPressed;
  final double bottomClearance;

  static const double size = 56;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottomClearance),
      child: Semantics(
        button: true,
        label: 'New Chat / Find Friends',
        excludeSemantics: true,
        child: DarkTrustPressScale(
          onTap: onPressed,
          child: Container(
            key: const Key('chat-list-new-chat'),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: DarkTrust.accent,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: DarkTrust.accentGlass,
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(Icons.edit_outlined,
                size: 24, color: DarkTrust.canvas),
          ),
        ),
      ),
    );
  }
}
