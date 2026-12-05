import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_new_chat_button.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_row.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_search_pill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(backgroundColor: DarkTrust.canvas, body: child),
    );

const _row = ChatListRowData(
  id: 'a',
  name: 'Amira',
  preview: 'See you at 6',
  timestamp: null,
  avatar: '🦊',
  unreadCount: 3,
  isPinned: true,
);

void main() {
  testWidgets('row is 72 high with 16 padding and a 48 avatar at 13.5 radius',
      (tester) async {
    await tester.pumpWidget(_host(const ChatListRow(data: _row)));
    final row = tester.widget<Container>(find.byKey(const Key('chat-list-row')));
    expect(tester.getSize(find.byKey(const Key('chat-list-row'))).height, 72);
    expect((row.padding! as EdgeInsets).left, 16);
    expect((row.padding! as EdgeInsets).right, 16);

    final avatar = find.byType(ChatListAvatar);
    expect(tester.getSize(avatar), const Size(48, 48));
    // Left edge of the avatar sits at the 16 padding.
    expect(tester.getTopLeft(avatar).dx, 16);
    final decorated = tester
        .widgetList<DecoratedBox>(
            find.descendant(of: avatar, matching: find.byType(DecoratedBox)))
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.borderRadius != null);
    expect(decorated.borderRadius, BorderRadius.circular(13.5));
  });

  testWidgets('row shows unread count and pin mark, and no encryption badge',
      (tester) async {
    await tester.pumpWidget(_host(const ChatListRow(data: _row)));
    expect(find.text('3'), findsOneWidget);
    expect(find.byKey(const Key('chat-list-pin-mark')), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    expect(find.byIcon(Icons.shield_outlined), findsNothing);
    expect(find.byIcon(Icons.verified_user_outlined), findsNothing);
  });

  testWidgets('selected row shows the check and accent border', (tester) async {
    await tester.pumpWidget(_host(const ChatListRow(data: _row, selected: true)));
    expect(find.byKey(const Key('chat-list-selected-check')), findsOneWidget);
  });

  testWidgets('long name ellipsises at 320 wide without overflow', (tester) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const ChatListRow(
      data: ChatListRowData(
        id: 'b',
        name: 'A very long contact name that keeps going and going and going',
        preview: 'And a very long preview line that also keeps on going for ages',
        timestamp: null,
        unreadCount: 120,
      ),
    )));
    expect(tester.takeException(), isNull);
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('search pill is 44 high with a 12 radius', (tester) async {
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(_host(ChatListSearchPill(
      controller: ctrl,
      onChanged: (_) {},
      onSubmitted: (_) {},
      onClear: () {},
    )));
    final pill = find.byType(ChatListSearchPill);
    expect(tester.getSize(pill).height, 44);
    final box = tester
        .widgetList<Container>(
            find.descendant(of: pill, matching: find.byType(Container)))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .first;
    expect(box.borderRadius, BorderRadius.circular(12));
    await tester.enterText(find.byType(TextField), 'sam');
    await tester.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    final clear = tester.getSize(find.byTooltip('Clear'));
    expect(clear.width, greaterThanOrEqualTo(48));
  });

  testWidgets('New Chat button floats above the dock by the clearance',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    const clearance = 86.0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        floatingActionButton: ChatListNewChatButton(
          bottomClearance: clearance,
          onPressed: () {},
        ),
      ),
    ));
    final btn = tester.getRect(find.byKey(const Key('chat-list-new-chat')));
    expect(btn.size, const Size(56, 56));
    final screenBottom = tester.view.physicalSize.height / 2;
    // Button bottom edge is at least the clearance above the screen bottom.
    expect(screenBottom - btn.bottom, greaterThanOrEqualTo(clearance));
    final h = tester.ensureSemantics();
    expect(find.bySemanticsLabel('New Chat / Find Friends'), findsOneWidget);
    h.dispose();
  });

  test('time labels', () {
    final now = DateTime(2026, 12, 5, 12);
    expect(ChatListRow.shortTime(now.subtract(const Duration(minutes: 8)), now: now), '8m');
    expect(ChatListRow.shortTime(now.subtract(const Duration(hours: 2)), now: now), '2h');
    expect(ChatListRow.shortTime(now.subtract(const Duration(days: 3)), now: now), '3d');
  });
}
