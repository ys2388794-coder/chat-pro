import 'package:chat_pro/core/glass/glass_widgets.dart' show kGlassDockClearance;
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_dock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  _clearanceTests();
  Future<void> pump(WidgetTester tester, int index, ValueChanged<int> onChanged) =>
      tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: DarkTrust.canvas,
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatListDock(
              index: index,
              onChanged: onChanged,
              items: const [
                Icon(Icons.chat_bubble_outline),
                Icon(Icons.call_outlined),
                Icon(Icons.person_outline),
              ],
            ),
          ),
        ),
      ));

  testWidgets('dock is 56 high with a 28 radius', (tester) async {
    await pump(tester, 0, (_) {});
    final clip = tester.widget<ClipRRect>(find.byType(ClipRRect));
    expect(clip.borderRadius, BorderRadius.circular(28));
    final bar = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere((c) => c.constraints?.maxHeight == 56);
    expect((bar.decoration! as BoxDecoration).borderRadius, BorderRadius.circular(28));
  });

  testWidgets('only the active item has a 4px dot', (tester) async {
    await pump(tester, 1, (_) {});
    final dots = tester
        .widgetList<Container>(find.byType(Container))
        .where((c) => c.constraints?.maxWidth == 4 && c.constraints?.maxHeight == 4)
        .toList();
    expect(dots, hasLength(3));
    final colors = [
      for (final d in dots) (d.decoration! as BoxDecoration).color,
    ];
    expect(colors.where((c) => c == DarkTrust.accent), hasLength(1));
    expect(colors.where((c) => c == Colors.transparent), hasLength(2));
    // The accent dot is the one under the second item.
    expect(colors[1], DarkTrust.accent);
  });

  testWidgets('every dock item has a tap target of at least 48', (tester) async {
    await pump(tester, 0, (_) {});
    for (final icon in [Icons.chat_bubble_outline, Icons.call_outlined, Icons.person_outline]) {
      final cell = find.ancestor(
          of: find.byIcon(icon), matching: find.byType(GestureDetector)).first;
      final size = tester.getSize(cell);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('tapping an item reports its index', (tester) async {
    int? tapped;
    await pump(tester, 0, (i) => tapped = i);
    await tester.tap(find.byIcon(Icons.call_outlined));
    expect(tapped, 1);
  });
}

void _clearanceTests() {
  test('the dock fits inside the shared clearance', () {
    // 56 high dock + 14 below it must stay inside the shared footprint, so a
    // floating button placed at the clearance never touches the dock.
    expect(kGlassDockClearance, 86);
    expect(ChatListDock.height + 14, lessThanOrEqualTo(kGlassDockClearance));
  });
}
