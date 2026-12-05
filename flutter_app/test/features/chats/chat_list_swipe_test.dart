import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_row.dart';
import 'package:chat_pro/features/chats/widgets/chat_list/chat_list_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _rows = [
  ChatListRowData(id: 'a', name: 'Amira', preview: 'One', timestamp: null, avatar: '🦊'),
  ChatListRowData(
      id: 'b', name: 'Bilal', preview: 'Two', timestamp: null, avatar: '🐼', isPinned: true),
];

class _Log {
  final events = <String>[];
}

Widget _host(_Log log,
        {Set<String> selected = const {}, TextDirection dir = TextDirection.ltr}) =>
    MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Scaffold(
          backgroundColor: DarkTrust.canvas,
          body: ChatListView(
            rows: _rows,
            selectedIds: selected,
            bottomPadding: 100,
            onTap: (r) => log.events.add('tap:${r.id}'),
            onLongPress: (r) => log.events.add('long:${r.id}'),
            onPin: (r) => log.events.add('pin:${r.id}'),
            onArchive: (r) => log.events.add('archive:${r.id}'),
            onDelete: (r) => log.events.add('delete:${r.id}'),
          ),
        ),
      ),
    );

Finder _first(String id) =>
    find.descendant(of: find.byKey(const ValueKey('chat-list-swipe-a')), matching: find.byKey(Key('chat-swipe-$id')));

void main() {
  testWidgets('swiping a row reveals pin, archive and delete at 48dp or more',
      (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log));
    await tester.drag(find.text('Amira'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    for (final id in ['pin', 'archive', 'delete']) {
      final size = tester.getSize(_first(id));
      expect(size.width, greaterThanOrEqualTo(48), reason: id);
      expect(size.height, greaterThanOrEqualTo(48), reason: id);
    }
    // The row slid 3 * 72 toward the start edge.
    expect(tester.getTopLeft(find.byType(ChatListRow).first).dx, -216);
  });

  testWidgets('each action fires once for its own row and closes the row',
      (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log));
    for (final id in ['pin', 'archive', 'delete']) {
      await tester.drag(find.text('Amira'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(_first(id));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(ChatListRow).first).dx, 0, reason: id);
    }
    expect(log.events, ['pin:a', 'archive:a', 'delete:a']);
  });

  testWidgets('a pinned row offers Unpin', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log));
    await tester.drag(find.text('Bilal'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Unpin'), findsOneWidget);
  });

  testWidgets('a short drag snaps closed; tapping an open row closes it, not opens',
      (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log));
    await tester.drag(find.text('Amira'), const Offset(-30, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ChatListRow).first).dx, 0);

    await tester.drag(find.text('Amira'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 36));
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(tester.getTopLeft(find.byType(ChatListRow).first).dx, 0);
  });

  testWidgets('RTL slides the other way', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log, dir: TextDirection.rtl));
    await tester.drag(find.text('Amira'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ChatListRow).first).dx, 216);
  });

  testWidgets('swipe is off in selection mode and taps toggle through the screen',
      (tester) async {
    final log = _Log();
    await tester.pumpWidget(_host(log, selected: {'a'}));
    await tester.drag(find.text('Bilal'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-swipe-pin')), findsNothing);
    expect(find.byKey(const Key('chat-list-selected-check')), findsOneWidget);
    await tester.tap(find.text('Bilal'));
    await tester.longPress(find.text('Amira'));
    expect(log.events, ['tap:b', 'long:a']);
  });

  testWidgets('swipe actions are exposed to screen readers', (tester) async {
    final log = _Log();
    final h = tester.ensureSemantics();
    await tester.pumpWidget(_host(log));
    final data = tester.getSemantics(find.byKey(const ValueKey('chat-list-swipe-a')));
    expect(data.getSemanticsData().customSemanticsActionIds, isNotNull);
    expect(data.getSemanticsData().customSemanticsActionIds!.length, 3);
    h.dispose();
  });
}
