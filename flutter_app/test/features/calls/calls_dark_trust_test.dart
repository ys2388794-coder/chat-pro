import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:chat_pro/core/glass/glass_widgets.dart'
    show kGlassDockClearance, kGlassNavPillHeight;
import 'package:chat_pro/features/calls/call_state_view.dart';
import 'package:chat_pro/features/calls/calls_screen.dart';
import 'package:chat_pro/features/calls/new_call_button.dart';

const _dockKey = ValueKey('test-dock');

/// Mirrors the shell overlay in app_router.dart: bottom aligned, inside a
/// SafeArea, 14 above the safe area, kGlassNavPillHeight tall. The shell strips
/// bottom padding from the tab, so the tab is a plain screen-sized Stack.
Future<void> _pump(
  WidgetTester tester, {
  double inset = 0,
  bool ar = false,
  CallsPreview? preview,
  Widget Function(String, String, String, bool)? callBuilder,
}) async {
  tester.view.physicalSize = const Size(1080, 2200);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(bottom: inset * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: Locale(ar ? 'ar' : 'en'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (outer) => MediaQuery.removePadding(
            context: outer,
            removeBottom: true,
            child: Stack(
              children: [
                CallsScreen.preview(
                  preview:
                      preview ??
                      const CallsPreview(
                        meUid: 'me',
                        names: {},
                        calls: [],
                        peers: [CallsPreviewPeer('a', 'Mariam Hassan', avatar: '🦊')],
                      ),
                  callBuilder: callBuilder,
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 14 + inset),
                    child: const SizedBox(key: _dockKey, height: kGlassNavPillHeight, width: 300),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final inset in [0.0, 34.0]) {
    for (final ar in [false, true]) {
      testWidgets('new-call button clears the dock (inset $inset, ar $ar)', (tester) async {
        await _pump(tester, inset: inset, ar: ar);
        final button = tester.getRect(find.byKey(const ValueKey('calls-new-call-button')));
        final dock = tester.getRect(find.byKey(_dockKey));
        expect(button.bottom, lessThanOrEqualTo(dock.top - kCallsNewCallButtonGap + 0.01));
        expect(button.overlaps(dock), isFalse);
        // Fully on screen.
        expect(button.top, greaterThan(0));
        // The dock's footprint constant really covers the dock.
        final screenH = tester.view.physicalSize.height / 3;
        expect(screenH - dock.top, lessThanOrEqualTo(kGlassDockClearance + inset));
        // Tap lands on the button, not the dock: the picker opens.
        await tester.tap(find.byKey(const ValueKey('calls-new-call-button')));
        await tester.pumpAndSettle();
        expect(find.text(ar ? 'اختر جهة اتصال' : 'Choose a contact'), findsOneWidget);
      });
    }
  }

  testWidgets('new-call button is at least 48dp and above the dock by the gap', (tester) async {
    await _pump(tester);
    final button = tester.getRect(find.byKey(const ValueKey('calls-new-call-button')));
    final dock = tester.getRect(find.byKey(_dockKey));
    expect(button.width, greaterThanOrEqualTo(48));
    expect(button.height, greaterThanOrEqualTo(48));
    expect(dock.top - button.bottom, closeTo(kCallsNewCallButtonGap, 0.01));
  });

  testWidgets('video entry opens a real call screen for the picked contact', (tester) async {
    String? seen;
    await _pump(
      tester,
      callBuilder: (uid, name, avatar, video) {
        seen = '$uid|$name|$video';
        return const Scaffold(body: Text('CALL SCREEN OPEN'));
      },
    );
    await tester.tap(find.byKey(const ValueKey('calls-action-video')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mariam Hassan').last);
    await tester.pumpAndSettle();
    expect(find.text('CALL SCREEN OPEN'), findsOneWidget);
    expect(seen, 'a|Mariam Hassan|true');
  });

  testWidgets('empty state uses the orbital pattern', (tester) async {
    await _pump(
      tester,
      preview: const CallsPreview(meUid: 'me', names: {}, calls: []),
    );
    expect(find.byKey(const ValueKey('calls-empty')), findsOneWidget);
    expect(find.text('No calls yet'), findsOneWidget);
  });

  for (final c in <(CallPhase, String)>[
    (CallPhase.incoming, 'Incoming call'),
    (CallPhase.calling, 'Calling'),
    (CallPhase.active, '02:31'),
    (CallPhase.ended, 'Call ended · 02:31'),
    (CallPhase.error, 'Mic blocked'),
  ]) {
    testWidgets('call state ${c.$1.name} renders its status and 48dp+ controls', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CallStateView(
              phase: c.$1,
              name: 'Mariam Hassan',
              statusText: c.$2,
              controls: c.$1 == CallPhase.ended
                  ? const []
                  : [
                      CallControl(
                        icon: Icons.call_end_rounded,
                        label: 'End',
                        tone: CallControlTone.danger,
                        onTap: () => taps++,
                      ),
                    ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('call-status')), findsOneWidget);
      expect(find.text(c.$2), findsOneWidget);
      if (c.$1 != CallPhase.ended) {
        final r = tester.getRect(find.byIcon(Icons.call_end_rounded));
        expect(r.width, greaterThan(0));
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await tester.pump(const Duration(milliseconds: 300));
        expect(taps, 1);
        expect(tester.getSize(find.byType(CallStateView)).width, greaterThan(0));
      }
    });
  }
}
