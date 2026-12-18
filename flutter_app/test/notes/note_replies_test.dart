import 'package:chat_pro/features/social/notes/note_replies.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _row({
  required String id,
  required String author,
  required String user,
  required String body,
  required DateTime at,
}) =>
    {
      'id': id,
      'note_author_id': author,
      'user_id': user,
      'body': body,
      'created_at': at.toUtc().toIso8601String(),
    };

void main() {
  group('NoteRepliesRepo', () {
    test('groups replies by the note author, newest first', () async {
      final now = DateTime.now();
      final repo = NoteRepliesRepo(
        fetch: (ids) async => [
          _row(id: 'a', author: 'sara', user: 'omar', body: 'older', at: now.subtract(const Duration(hours: 2))),
          _row(id: 'b', author: 'sara', user: 'nour', body: 'newer', at: now),
          _row(id: 'c', author: 'omar', user: 'sara', body: 'other note', at: now),
        ],
        insert: (_) async {},
      );

      await repo.load(['sara', 'omar']);

      expect(repo.repliesOf('sara').map((r) => r.body).toList(), ['newer', 'older']);
      expect(repo.repliesOf('omar').map((r) => r.body).toList(), ['other note']);
      expect(repo.count('sara'), 2);
      expect(repo.repliesOf('nobody'), isEmpty);
    });

    test('a reply with no user id is ignored', () async {
      final repo = NoteRepliesRepo(
        fetch: (ids) async => [
          _row(id: 'a', author: 'sara', user: '', body: 'ghost', at: DateTime.now()),
        ],
        insert: (_) async {},
      );
      await repo.load(['sara']);
      expect(repo.repliesOf('sara'), isEmpty);
    });

    test('add shows the reply at once and writes exactly those fields', () async {
      final written = <Map<String, dynamic>>[];
      final repo = NoteRepliesRepo(
        fetch: (ids) async => const [],
        insert: (row) async => written.add(row),
      );

      final entry = await repo.add(noteAuthorId: 'sara', userId: 'omar', body: '  hi there  ');

      expect(repo.repliesOf('sara').single.body, 'hi there');
      expect(entry.userId, 'omar');
      expect(written.single, {
        'note_author_id': 'sara',
        'user_id': 'omar',
        'body': 'hi there',
      });
    });

    test('a refused write takes the reply back off the note and rethrows', () async {
      final repo = NoteRepliesRepo(
        fetch: (ids) async => [
          _row(id: 'a', author: 'sara', user: 'nour', body: 'real', at: DateTime.now()),
        ],
        insert: (_) async => throw StateError('refused'),
      );
      await repo.load(['sara']);

      await expectLater(
        repo.add(noteAuthorId: 'sara', userId: 'omar', body: 'not saved'),
        throwsA(isA<StateError>()),
      );
      expect(repo.repliesOf('sara').map((r) => r.body).toList(), ['real']);
    });

    test('an empty reply is refused before anything is written', () async {
      var wrote = false;
      final repo = NoteRepliesRepo(
        fetch: (ids) async => const [],
        insert: (_) async => wrote = true,
      );
      await expectLater(
        repo.add(noteAuthorId: 'sara', userId: 'omar', body: '   '),
        throwsA(isA<ArgumentError>()),
      );
      expect(wrote, isFalse);
      expect(repo.repliesOf('sara'), isEmpty);
    });

    test('a failed load keeps what was already loaded', () async {
      var fail = false;
      final repo = NoteRepliesRepo(
        fetch: (ids) async {
          if (fail) throw StateError('offline');
          return [_row(id: 'a', author: 'sara', user: 'omar', body: 'kept', at: DateTime.now())];
        },
        insert: (_) async {},
      );
      await repo.load(['sara']);
      fail = true;
      await repo.load(['sara']);
      expect(repo.repliesOf('sara').single.body, 'kept');
    });

    test('forget drops a note that was deleted', () async {
      final repo = NoteRepliesRepo(
        fetch: (ids) async => [_row(id: 'a', author: 'sara', user: 'omar', body: 'x', at: DateTime.now())],
        insert: (_) async {},
      );
      await repo.load(['sara']);
      repo.forget('sara');
      expect(repo.repliesOf('sara'), isEmpty);
    });
  });

  group('NoteRepliesSection', () {
    final now = DateTime.now();
    final replies = [
      NoteReplyEntry(id: '1', noteAuthorId: 'me', userId: 'omar', body: 'first reply', createdAt: now),
      NoteReplyEntry(
          id: '2', noteAuthorId: 'me', userId: 'nour', body: 'second reply', createdAt: now.subtract(const Duration(minutes: 5))),
    ];

    Widget harness({List<NoteReplyEntry>? items, void Function(NoteReplyEntry)? onOpen}) => MaterialApp(
          home: Scaffold(
            body: NoteRepliesSection(
              replies: items ?? replies,
              nameFor: (uid) => uid == 'omar' ? 'Omar' : 'Nour',
              avatarFor: (_) => '',
              onOpen: onOpen ?? (_) {},
            ),
          ),
        );

    testWidgets('shows the count, the names and the words', (tester) async {
      await tester.pumpWidget(harness());
      await tester.pump();
      expect(find.text('Replies · 2'), findsOneWidget);
      expect(find.text('Omar'), findsOneWidget);
      expect(find.text('first reply'), findsOneWidget);
      expect(find.text('second reply'), findsOneWidget);
    });

    testWidgets('nothing at all when there are no replies', (tester) async {
      await tester.pumpWidget(harness(items: const []));
      await tester.pump();
      expect(find.textContaining('Replies'), findsNothing);
    });

    testWidgets('tapping a reply opens it', (tester) async {
      NoteReplyEntry? opened;
      await tester.pumpWidget(harness(onOpen: (r) => opened = r));
      await tester.pump();
      await tester.tap(find.text('first reply'));
      await tester.pump();
      expect(opened?.id, '1');
    });
  });
}
