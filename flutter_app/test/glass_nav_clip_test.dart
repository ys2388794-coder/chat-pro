import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The travelling highlight is painted inside a rounded pill. Nothing clipped
/// it, so at the last index it sat over the 28px end cap and mid-arc it rose
/// above the pill's top edge. These bounds are the contract.
const _items = <({IconData icon, String label})>[
  (icon: Icons.chat_bubble_rounded, label: 'Chats'),
  (icon: Icons.call_rounded, label: 'Calls'),
  (icon: Icons.person_rounded, label: 'Profile'),
];

void main() {
  testWidgets('the highlight stays inside the pill at rest, mid-arc and last',
      (tester) async {
    var index = 0;
    late StateSetter setIndex;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 64,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setIndex = setState;
                  return GlassNavPill(
                    items: _items,
                    selectedIndex: index,
                    onSelected: (i) => setState(() => index = i),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    void expectInsidePill(String at) {
      final pill = tester.getRect(find.byType(GlassNavPill));
      final highlight = tester.getRect(find.byKey(const ValueKey('nav-highlight')));
      expect(highlight.left, greaterThanOrEqualTo(pill.left - 0.01), reason: 'left at $at');
      expect(highlight.right, lessThanOrEqualTo(pill.right + 0.01), reason: 'right at $at');
      expect(highlight.top, greaterThanOrEqualTo(pill.top - 0.01), reason: 'top at $at');
      expect(highlight.bottom, lessThanOrEqualTo(pill.bottom + 0.01), reason: 'bottom at $at');
    }

    expectInsidePill('first item at rest');

    setIndex(() => index = 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160)); // mid-arc, at the peak
    expectInsidePill('mid-arc to the last item');

    await tester.pumpAndSettle();
    expectInsidePill('last item at rest');
  });
}
