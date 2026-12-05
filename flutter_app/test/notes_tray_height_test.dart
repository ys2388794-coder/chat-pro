import 'package:chat_pro/features/social/notes_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _bubble(double height) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 90,
            height: height,
            child: const NoteThoughtBubble(
              avatar: '🦊',
              labelBelow: 'Mariam Hassan',
              isOwnEmptyPlaceholder: true,
            ),
          ),
        ),
      ),
    );

/// A tray slot has to cover the avatar block, the 4pt gap and the label line,
/// or the bubble's column overflows at the bottom.
void main() {
  testWidgets('a tray slot has room for the label line', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    // What the tray actually gives one bubble: its height minus 4pt of padding
    // above and below.
    await tester.pumpWidget(_bubble(NotesTray.itemHeight - 8));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'the tray slot is still too short');

    // The old budget (a 126pt tray) could not fit the label line, so this test
    // would catch a regression back to it.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(_bubble(118));
    await tester.pump();
    expect(tester.takeException(), isNotNull, reason: 'the short slot should overflow');
  });
}
