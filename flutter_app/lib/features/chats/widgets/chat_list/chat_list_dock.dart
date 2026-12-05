import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';

/// The chat list's glass dock: [DarkTrustGlassDock] at 56 high with 28 radius
/// and a 4px dot under the active item.
///
/// The dock is a presentation widget. Which tabs exist, and where they go, is
/// the shell's navigation, which this file does not change: the shell passes
/// its own items and its own callback.
class ChatListDock extends StatelessWidget {
  const ChatListDock({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.sideMargin = 48,
    this.bottomMargin = 16,
  });

  final List<Widget> items;
  final int index;
  final ValueChanged<int> onChanged;
  final double sideMargin;
  final double bottomMargin;

  static const double height = 56;
  static const double radius = 28;
  static const double dotSize = 4;

  @override
  Widget build(BuildContext context) => DarkTrustGlassDock(
        items: items,
        index: index,
        onChanged: onChanged,
        sideMargin: sideMargin,
        bottomMargin: bottomMargin,
      );
}
