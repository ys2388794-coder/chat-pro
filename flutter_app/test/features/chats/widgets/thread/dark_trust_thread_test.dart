import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/chats/editorial_thread.dart';
import 'package:chat_pro/features/chats/widgets/thread/dark_trust_composer_bar.dart';
import 'package:chat_pro/features/chats/widgets/thread/dark_trust_thread.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Dark Trust thread geometry and composer metrics.
///
/// These read the real render tree: the bubble's box, its border radius and its
/// gradient, and the composer's bar, send and attach sizes. No screenshot is
/// implied here; a passing test means the numbers are what the design says.
Widget _host(Widget child, {double width = 400}) => MaterialApp(
      home: Scaffold(
        backgroundColor: DarkTrust.canvas,
        body: SizedBox(width: width, child: child),
      ),
    );

EditorialMessage _message({
  required String id,
  required String body,
  required bool mine,
  DateTime? at,
  EditorialDelivery state = EditorialDelivery.sent,
  String? senderName,
}) =>
    EditorialMessage(
      id: id,
      body: body,
      mine: mine,
      state: state,
      createdAt: at,
      senderName: senderName,
    );

BoxDecoration _decorationOf(WidgetTester tester, Key key) {
  final container = tester.widget<Container>(find.byKey(key));
  return container.decoration! as BoxDecoration;
}

void main() {
  testWidgets('outgoing bubble: 20 radius, 4 tail corner, 76% cap, accent border and glow',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(
      DarkTrustThread(
        isGroup: false,
        messages: [
          _message(
            id: 'm1',
            body: 'a message long enough to reach the width cap ' * 4,
            mine: true,
            at: DateTime(2026, 12, 5, 10, 30),
          ),
        ],
      ),
    ));
    await tester.pump();

    final key = const ValueKey('dt-bubble-m1');
    final size = tester.getSize(find.byKey(key));
    expect(size.width, closeTo(400 * DarkTrustBubble.maxWidthFactor, 0.5));

    final decoration = _decorationOf(tester, key);
    final radius = decoration.borderRadius! as BorderRadius;
    expect(radius.topLeft, const Radius.circular(20));
    expect(radius.topRight, const Radius.circular(20));
    expect(radius.bottomLeft, const Radius.circular(20));
    expect(radius.bottomRight, const Radius.circular(4));

    final border = decoration.border! as Border;
    expect(border.top.color, DarkTrust.accent.withValues(alpha: 0.55));

    final gradient = decoration.gradient! as RadialGradient;
    expect(gradient.colors.first, DarkTrust.accentGlow);
  });

  testWidgets('incoming bubble mirrors the tail and drops the glow',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(
      DarkTrustThread(
        isGroup: false,
        messages: [
          _message(
            id: 'm2',
            body: 'incoming',
            mine: false,
            at: DateTime(2026, 12, 5, 10, 31),
          ),
        ],
      ),
    ));
    await tester.pump();

    final key = const ValueKey('dt-bubble-m2');
    final decoration = _decorationOf(tester, key);
    final radius = decoration.borderRadius! as BorderRadius;
    expect(radius.bottomLeft, const Radius.circular(4));
    expect(radius.bottomRight, const Radius.circular(20));
    expect(decoration.gradient, isNull);

    final border = decoration.border! as Border;
    expect(border.top.color, DarkTrust.hairlineSoft);

    // A short message does not stretch to the cap.
    expect(tester.getSize(find.byKey(key)).width,
        lessThan(400 * DarkTrustBubble.maxWidthFactor));
  });

  testWidgets('a failed outgoing message shows Not sent and an inline retry',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var retried = 0;
    await tester.pumpWidget(_host(
      DarkTrustThread(
        isGroup: false,
        messages: [
          _message(
            id: 'm3',
            body: 'did not go',
            mine: true,
            at: DateTime(2026, 12, 5, 10, 32),
            state: EditorialDelivery.failed,
          ),
        ],
        onRetry: (_) => retried++,
      ),
    ));
    await tester.pump();

    expect(find.text('Not sent'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retried, 1);
  });

  testWidgets('day dividers separate messages from different days',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9);
    final yesterday = today.subtract(const Duration(days: 1));

    await tester.pumpWidget(_host(
      DarkTrustThread(
        isGroup: false,
        messages: [
          _message(id: 'a', body: 'yesterday', mine: false, at: yesterday),
          _message(id: 'b', body: 'today', mine: false, at: today),
        ],
      ),
    ));
    await tester.pump();

    expect(find.byType(DarkTrustDateDivider), findsNWidgets(2));
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(
      DarkTrustDateDivider.labelFor(today, now: now),
      'TODAY',
    );
  });

  testWidgets('typing dots appear only while the peer is typing',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget build(bool typing) => _host(
          DarkTrustThread(
            isGroup: false,
            peerTyping: typing,
            messages: [
              _message(
                id: 'm4',
                body: 'hello',
                mine: false,
                at: DateTime(2026, 12, 5, 10, 33),
              ),
            ],
          ),
        );

    await tester.pumpWidget(build(false));
    await tester.pump();
    expect(find.byKey(const Key('dt-typing-row')), findsNothing);

    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('dt-typing-row')), findsOneWidget);
  });

  testWidgets('a reply shows the quoted sender and body inside the bubble',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(
      DarkTrustThread(
        isGroup: false,
        quotes: const {
          'm5': DarkTrustQuote(sender: 'Mona', body: 'see you at 8'),
        },
        messages: [
          _message(
            id: 'm5',
            body: 'on my way',
            mine: true,
            at: DateTime(2026, 12, 5, 10, 34),
          ),
        ],
      ),
    ));
    await tester.pump();

    expect(find.byKey(const Key('dt-bubble-quote')), findsOneWidget);
    expect(find.text('Mona'), findsOneWidget);
    expect(find.text('see you at 8'), findsOneWidget);
  });

  group('composer metrics', () {
    Widget composer({
      bool hasText = false,
      bool videoNoteMode = false,
      VoidCallback? onSend,
      VoidCallback? onAttach,
      VoidCallback? onModeTap,
    }) =>
        _host(
          DarkTrustComposerBar(
            controller: TextEditingController(),
            focusNode: FocusNode(),
            hintText: 'Message…',
            hasText: hasText,
            videoNoteMode: videoNoteMode,
            onSend: onSend,
            onAttach: onAttach,
            onModeTap: onModeTap,
          ),
        );

    testWidgets('bar is 48 high at 24 radius', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(composer());
      await tester.pump();

      final bar = find.byKey(const Key('dt-composer-bar'));
      expect(tester.getSize(bar).height, 48);
      final decoration = _decorationOf(tester, const Key('dt-composer-bar'));
      expect(decoration.borderRadius, BorderRadius.circular(24));
      final hairline = tester
          .widget<Container>(find.byKey(const Key('dt-composer-bar')))
          .foregroundDecoration! as BoxDecoration;
      expect(hairline.border!.top.color, DarkTrust.hairline);
    });

    testWidgets('send is 36, attach is 32, both inside a 48 tap area',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(composer(hasText: true));
      await tester.pump();

      final send = find.byKey(const Key('dt-composer-send'));
      final attach = find.byKey(const Key('dt-composer-attach'));
      expect(tester.getSize(send), const Size(36, 36));
      expect(tester.getSize(attach), const Size(32, 32));

      final sendDecoration = _decorationOf(tester, const Key('dt-composer-send'));
      expect(sendDecoration.shape, BoxShape.circle);
      expect(sendDecoration.color, DarkTrust.accent);

      // The tap areas are the Android minimum, not the drawn size.
      final sendTarget = find.ancestor(
        of: send,
        matching: find.byType(SizedBox),
      );
      expect(tester.getSize(sendTarget.first).height, greaterThanOrEqualTo(48));
      final attachTarget = find.ancestor(
        of: attach,
        matching: find.byType(SizedBox),
      );
      expect(tester.getSize(attachTarget.first).height, greaterThanOrEqualTo(48));
    });

    testWidgets('send fires the callback and swaps icon with text state',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var sent = 0;
      var attachTapped = 0;

      await tester.pumpWidget(composer(
        hasText: true,
        onSend: () => sent++,
        onAttach: () => attachTapped++,
      ));
      await tester.pump();
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);

      await tester.tap(find.byKey(const Key('dt-composer-send')));
      await tester.pump();
      expect(sent, 1);

      await tester.tap(find.byKey(const Key('dt-composer-attach')));
      await tester.pump();
      expect(attachTapped, 1);

      await tester.pumpWidget(composer(hasText: false));
      await tester.pump();
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);

      await tester.pumpWidget(composer(hasText: false, videoNoteMode: true));
      await tester.pump();
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
    });

    testWidgets('long-press an empty send records, long-press text schedules',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var started = 0;
      var ended = 0;
      var scheduled = 0;

      await tester.pumpWidget(_host(
        DarkTrustComposerBar(
          controller: TextEditingController(),
          focusNode: FocusNode(),
          hintText: 'Message…',
          hasText: false,
          onRecordStart: () => started++,
          onRecordEnd: () => ended++,
          onLongPressSend: () => scheduled++,
        ),
      ));
      await tester.pump();

      final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const Key('dt-composer-send'))));
      await tester.pump(const Duration(milliseconds: 700));
      expect(started, 1, reason: 'empty bar: press and hold starts recording');
      await gesture.up();
      await tester.pump();
      expect(ended, 1, reason: 'release finishes the recording');
      expect(scheduled, 0);

      started = 0;
      ended = 0;
      await tester.pumpWidget(_host(
        DarkTrustComposerBar(
          controller: TextEditingController(text: 'hi'),
          focusNode: FocusNode(),
          hintText: 'Message…',
          hasText: true,
          onRecordStart: () => started++,
          onRecordEnd: () => ended++,
          onLongPressSend: () => scheduled++,
        ),
      ));
      await tester.pump();

      final gesture2 = await tester.startGesture(
          tester.getCenter(find.byKey(const Key('dt-composer-send'))));
      await tester.pump(const Duration(milliseconds: 700));
      await gesture2.up();
      await tester.pump();
      expect(scheduled, 1, reason: 'text in the field: long-press schedules');
      expect(started, 0, reason: 'text in the field never starts a recording');
      expect(ended, 0);
    });

    testWidgets('reply chip sits above the bar and clears', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var cleared = 0;
      await tester.pumpWidget(_host(
        DarkTrustComposerBar(
          controller: TextEditingController(),
          focusNode: FocusNode(),
          hintText: 'Message…',
          hasText: true,
          replyPreview: DarkTrustReplyChip(
            label: 'see you at 8',
            onClear: () => cleared++,
          ),
        ),
      ));
      await tester.pump();

      expect(find.byKey(const Key('dt-composer-reply')), findsOneWidget);
      final chipTop = tester.getTopLeft(find.byKey(const Key('dt-composer-reply'))).dy;
      final barTop = tester.getTopLeft(find.byKey(const Key('dt-composer-bar'))).dy;
      expect(chipTop, lessThan(barTop));

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(cleared, 1);
    });
  });
}
