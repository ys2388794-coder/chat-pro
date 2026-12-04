import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/features/social/notes_widget.dart';

/// Regression cover for the note marquee timer.
///
/// The marquee used to run a 45 ms `Timer.periodic` forever, whether or not
/// there was anything to scroll, which is 22 layout-and-repaint wakeups per
/// second on the chat list for as long as the tab was mounted. These tests pin
/// both halves of the fix: the timer stops when the text fits, and it comes
/// back when a longer text replaces it.
void main() {
  const style = TextStyle(fontSize: 12);

  // The marquee renders the text twice with a separator, so "fits" has to hold
  // for the doubled string. A wide box and a long string keep the two cases
  // far apart whatever font the test harness resolves.
  final short = 'A';
  final long = 'A song title that will never fit inside this bubble, ' * 5;

  Future<void> pumpMarquee(WidgetTester tester, String text) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: AutoScrollMarquee(text: text, style: style),
            ),
          ),
        ),
      ),
    );
    // initState schedules the first _startScroll in a post-frame callback.
    await tester.pump();
  }

  AutoScrollMarqueeState stateOf(WidgetTester tester) =>
      tester.state<AutoScrollMarqueeState>(find.byType(AutoScrollMarquee));

  testWidgets('the marquee timer stops when the text fits', (tester) async {
    await pumpMarquee(tester, short);
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      stateOf(tester).isAutoScrolling,
      isFalse,
      reason: 'nothing overflows, so the 45 ms timer must stop itself',
    );
    expect(stateOf(tester).scrollOffset, 0);
  });

  testWidgets('the marquee scrolls while the text overflows', (tester) async {
    await pumpMarquee(tester, long);
    await tester.pump(const Duration(milliseconds: 200));

    expect(stateOf(tester).isAutoScrolling, isTrue);
    expect(stateOf(tester).scrollOffset, greaterThan(0));
  });

  testWidgets('a new text restarts a stopped marquee, and a fitting one stops it again',
      (tester) async {
    await pumpMarquee(tester, short);
    await tester.pump(const Duration(milliseconds: 200));
    expect(stateOf(tester).isAutoScrolling, isFalse);

    await pumpMarquee(tester, long);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      stateOf(tester).isAutoScrolling,
      isTrue,
      reason: 'a longer text must restart the timer',
    );
    expect(stateOf(tester).scrollOffset, greaterThan(0));

    await pumpMarquee(tester, short);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      stateOf(tester).isAutoScrolling,
      isFalse,
      reason: 'the text fits again, so the timer must stop again',
    );
  });
}
