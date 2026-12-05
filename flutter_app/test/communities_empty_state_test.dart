import 'package:chat_pro/features/communities/communities_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The empty Mega-Communities state used to be a bare Center > Column: the copy
/// ran to the left edge while the icon stayed centred.
void main() {
  testWidgets('the empty state is centred and inset from the left edge', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CommunitiesEmptyState()),
    ));
    await tester.pump();

    final copy = find.text('No Mega-Communities yet. Create one up to 5,000 members!');
    expect(copy, findsOneWidget);
    expect(tester.widget<Text>(copy).textAlign, TextAlign.center);

    final box = tester.getRect(copy);
    expect(box.left, greaterThan(0), reason: 'the copy is still flush against the left edge');
    expect(box.right, lessThan(360));

    final iconCentre = tester.getCenter(find.byIcon(Icons.hub_outlined));
    expect((iconCentre.dx - tester.getCenter(copy).dx).abs(), lessThan(1.0),
        reason: 'the icon and the copy should share a centre line');
  });
}
