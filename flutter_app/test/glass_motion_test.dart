import 'package:chat_pro/core/glass/glass_backdrop.dart';
import 'package:chat_pro/core/glass/glass_tier.dart';
import 'package:chat_pro/core/glass/glass_widgets.dart';
import 'package:chat_pro/core/glass/motion_spec.dart';
import 'package:chat_pro/core/glass/starter_prompts.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/chats/editorial_chat_list.dart';
import 'package:chat_pro/features/chats/editorial_thread.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/glass_test_theme.dart';

/// Motion, peak-end and failure-state tests.
///
/// These lock down behaviour that is easy to regress and impossible to see in
/// a golden: the composer winds up before it drops into the pill, the selection
/// travels along an arc, a send is confirmed once on the bar's edge, and a
/// failed send is inline on the message with a retry — never a SnackBar.
Widget _host({
  required GlassController controller,
  required Widget child,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return MaterialApp(
    theme: glassTestTheme(),
    home: Directionality(
      textDirection: textDirection,
      // Same shape as the app: the dock is the host's overlay, so it is laid
      // out against the bottom of a bounded box and nothing can grow the
      // content column.
      child: GlassBackdropScope(
        controller: controller,
        wallpaper: const ColoredBox(color: Color(0xFFEFE7DA)),
        content: const SizedBox.expand(),
        overlay: Align(alignment: Alignment.bottomCenter, child: child),
      ),
    ),
  );
}

const _items = <({IconData icon, String label})>[
  (icon: Icons.chat_bubble_rounded, label: 'Chats'),
  (icon: Icons.call_rounded, label: 'Calls'),
  (icon: Icons.groups_rounded, label: 'Groups'),
];

/// Live dock: the selection really changes, so the pill's travel runs.
class _DockHarness extends StatefulWidget {
  const _DockHarness({super.key, this.onSend});

  final VoidCallback? onSend;

  @override
  State<_DockHarness> createState() => _DockHarnessState();
}

class _DockHarnessState extends State<_DockHarness> {
  final TextEditingController _text = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassDock(
      textController: _text,
      hint: 'Message',
      onSend: widget.onSend ?? () {},
      items: _items,
      selectedIndex: _index,
      onSelected: (i) => setState(() => _index = i),
    );
  }
}

Rect _highlightRect(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(
    find.byKey(const ValueKey('nav-highlight')),
  );
  return box.localToGlobal(Offset.zero) & box.size;
}

void main() {
  test('sending has no motion: it is a 50-times-a-day action', () {
    expect(MotionSpec.send, Duration.zero);
    expect(MotionSpec.frequentAction, Duration.zero);
  });

  test('every other motion is eased, never linear', () {
    expect(MotionSpec.meltCurve, isNot(Curves.linear));
    expect(MotionSpec.selectCurve, isNot(Curves.linear));
    expect(MotionSpec.peakCurve, isNot(Curves.linear));
    expect(MotionSpec.melt, greaterThan(Duration.zero));
    expect(MotionSpec.select, greaterThan(Duration.zero));
  });

  test('the stagger adds one beat per index', () {
    expect(MotionSpec.staggered(0, MotionSpec.melt), MotionSpec.melt);
    expect(
      MotionSpec.staggered(1, MotionSpec.melt),
      MotionSpec.melt + MotionSpec.staggerStep,
    );
  });

  testWidgets('the dock winds up 2px, then drops into the pill', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _host(
        controller: GlassController(),
        child: GlassDock(
          textController: text,
          hint: 'Message',
          onSend: () {},
          items: _items,
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final gap = find.descendant(
      of: find.byType(GlassDock),
      matching: find.byType(AnimatedContainer),
    );
    BoxConstraints target() =>
        tester.widget<AnimatedContainer>(gap).constraints ??
        const BoxConstraints();
    expect(target().maxHeight, 12);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    // Anticipation: the gap opens before it closes.
    expect(target().maxHeight, 12 + MotionSpec.anticipationLift);

    await tester.pump(const Duration(milliseconds: 120));
    expect(target().maxHeight, 2);

    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(gap).height, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the selection travels along an arc between items', (tester) async {
    await tester.pumpWidget(
      _host(
        controller: GlassController(),
        child: const _DockHarness(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final start = _highlightRect(tester);

    // Travel starts from the item that was tapped, so use a real selection.
    await tester.tap(find.text('Groups'));
    await tester.pump();
    // Halfway the highlight is above its resting line: an arc, not a slide.
    // (At 50% of select, easeOutBack places it at exactly 1.0, so the bow is
    // at its peak and the check is not sensitive to a frame of slop.)
    await tester.pump(MotionSpec.select ~/ 2);
    final mid = _highlightRect(tester);
    expect(mid.top, lessThan(start.top - 0.9));

    await tester.pumpAndSettle();
    final end = _highlightRect(tester);
    expect(end.left, greaterThan(start.left + 40));
    expect(end.top, closeTo(start.top, 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a send is confirmed once, on the bar edge, not over a message',
      (tester) async {
    final text = TextEditingController(text: 'hello');
    addTearDown(text.dispose);
    var sends = 0;
    await tester.pumpWidget(
      _host(
        controller: GlassController(),
        child: GlassDock(
          textController: text,
          hint: 'Message',
          onSend: () => sends++,
          items: _items,
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    double opacity() => tester
        .widget<AnimatedOpacity>(find.descendant(
          of: find.byType(SendConfirmation),
          matching: find.byType(AnimatedOpacity),
        ))
        .opacity;
    expect(opacity(), 0);

    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    expect(sends, 1);
    expect(find.byType(SendConfirmation), findsOneWidget);
    expect(opacity(), 1);

    // It goes away on its own; there is no SnackBar queue behind it.
    await tester.pump(MotionSpec.peakIn + MotionSpec.peakHold);
    await tester.pump(MotionSpec.peakOut);
    expect(opacity(), 0);
    expect(find.byType(SnackBar), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('ephemeral failures are inline', () {
    const failed = EditorialMessage(
      id: 'm1',
      body: 'draft',
      mine: true,
      state: EditorialDelivery.failed,
    );

    testWidgets('a failed send shows NOT SENT with an inline RETRY',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTestTheme(),
          home: Scaffold(
            body: EditorialThread(
              messages: const [
                EditorialMessage(id: 'm0', body: 'hi', mine: true),
                failed,
              ],
              isGroup: false,
              onRetry: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('NOT SENT'), findsOneWidget);
      expect(find.text('RETRY'), findsOneWidget);
      expect(find.text('SENT'), findsOneWidget);
      // Never a SnackBar: the failure has to sit where the message is.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('retry hands the message to the real pipeline', (tester) async {
      final retried = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTestTheme(),
          home: Scaffold(
            body: EditorialThread(
              messages: const [failed],
              isGroup: false,
              onRetry: (m) => retried.add(m.id),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('RETRY'));
      await tester.pump();
      expect(retried, ['m1']);
    });

    testWidgets('an incoming message shows no delivery state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTestTheme(),
          home: const Scaffold(
            body: EditorialThread(
              messages: [
                EditorialMessage(id: 'm2', body: 'hey', mine: false),
              ],
              isGroup: false,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('SENT'), findsNothing);
      expect(find.text('NOT SENT'), findsNothing);
    });

    testWidgets('a group names the sender above the message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTestTheme(),
          home: const Scaffold(
            body: EditorialThread(
              messages: [
                EditorialMessage(
                  id: 'm3',
                  body: 'hey',
                  mine: false,
                  senderName: 'Mariam Hassan',
                ),
              ],
              isGroup: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('MARIAM HASSAN'), findsOneWidget);
    });
  });

  test('delivery status strings map onto the view states', () {
    expect(EditorialDelivery.parse('pending'), EditorialDelivery.sending);
    expect(EditorialDelivery.parse('sent'), EditorialDelivery.sent);
    expect(EditorialDelivery.parse('delivered'), EditorialDelivery.delivered);
    expect(EditorialDelivery.parse('read'), EditorialDelivery.deliveredRead);
    expect(EditorialDelivery.parse('failed'), EditorialDelivery.failed);
  });

  group('first run', () {
    testWidgets('offers starter prompts, not a blank screen', (tester) async {
      final fills = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTestTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  for (final p in starterPrompts)
                    StarterPromptRow(
                      label: p.label(false),
                      tokens: EditorialTokens.light,
                      onTap: () => fills.add(p.fill(false)),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Explain compound interest simply'), findsOneWidget);
      expect(find.text('Plan my week around two deadlines'), findsOneWidget);

      await tester.tap(find.text('Explain compound interest simply'));
      await tester.pump();
      expect(fills.single, startsWith('Explain compound interest to me'));
    });

    test('prompt copy exists in both languages and never sends', () {
      for (final p in starterPrompts) {
        expect(p.en, isNotEmpty);
        expect(p.ar, isNotEmpty);
        expect(p.fillEn.length, greaterThan(p.en.length));
        expect(p.fillAr.length, greaterThan(p.ar.length));
      }
    });
  });
}
