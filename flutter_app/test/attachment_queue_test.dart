import 'dart:async';

import 'package:chat_pro/features/chats/attachment_queue.dart';
import 'package:chat_pro/features/chats/attachment_rows.dart';
import 'package:chat_pro/features/chats/pre_send_editor_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Attachment doc(String name) => Attachment.document('/cache/$name', name, 1024);

void main() {
  testWidgets(
    'selection waits for the opening lookup and sends the same file once',
    (tester) async {
      final lookup = Completer<String?>();
      final q = AttachmentQueue(conversation: () => lookup.future);
      addTearDown(q.dispose);
      final selected = doc('early.pdf');
      final id = selected.id;
      final uploads = <Attachment>[];
      final sends = <(String, String, String)>[];
      final confirmed = Completer<void>();
      q.add(
        [selected],
        upload: (file, _, _) async {
          uploads.add(file);
          return 'stored';
        },
        send: (file, _, url) {
          sends.add((file.conversationId, file.id, url));
          return confirmed.future;
        },
      );
      await tester.pump(const Duration(seconds: 8));
      expect(q.rows.single, same(selected));
      expect(selected.state, AttachmentState.queued);
      expect(uploads, isEmpty);
      expect(sends, isEmpty);
      lookup.complete('direct');
      await tester.pump();
      expect(uploads.single, same(selected));
      expect(q.rows.single, same(selected));
      expect(selected.state, AttachmentState.finalizing);
      confirmed.complete();
      await tester.pump();
      expect(sends, [('direct', id, 'stored')]);
      expect(selected.state, AttachmentState.completed);
      expect(q.rows, isEmpty);
    },
  );

  testWidgets(
    'unavailable thread leaves limited photo retryable without a local send',
    (tester) async {
      String? remote;
      final q = AttachmentQueue(conversation: () async => remote);
      addTearDown(q.dispose);
      final photo = Attachment.photo(
        const PreSendResult(
          path: '/cache/edited.png',
          type: 'image',
          caption: 'caption',
        ),
        120,
        1,
      );
      final id = photo.id;
      final transfers = <(Attachment, bool)>[];
      final sends = <(String, String, String, int)>[];
      q.add(
        [photo],
        upload: (file, _, retry) async {
          transfers.add((file, retry));
          return 'stored';
        },
        send: (file, _, _) async {
          sends.add((file.conversationId, file.id, file.body, file.viewLimit));
        },
      );
      await tester.pump();
      expect(photo.state, AttachmentState.failed);
      expect(q.rows.single, same(photo));
      expect(transfers, isEmpty);
      expect(sends, isEmpty);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AttachmentRows(queue: q, arabic: false)),
        ),
      );
      expect(find.text('Failed'), findsOneWidget);
      remote = 'direct';
      await tester.tap(find.text('Retry'));
      q.retry(photo);
      await tester.pump();
      expect(transfers, [(photo, false)]);
      expect(sends, [('direct', id, 'caption', 1)]);
      expect(q.rows, isEmpty);
    },
  );

  testWidgets('late readiness cannot revive a disposed thread', (tester) async {
    final lookup = Completer<String?>();
    final q = AttachmentQueue(conversation: () => lookup.future);
    var calls = 0;
    q.add(
      [doc('old.pdf')],
      upload: (_, _, _) async {
        calls++;
        return 'url';
      },
      send: (_, _, _) async {
        calls++;
      },
    );
    q.dispose();
    lookup.complete('old');
    await tester.pump();
    expect(calls, 0);
  });
  test(
    'byte percentage, sample threshold, stale ETA and server confirmation',
    () async {
      final file = doc('stream.pdf');
      final q = AttachmentQueue(conversation: () async => 'chat');
      addTearDown(q.dispose);
      late AttachmentAttempt transfer;
      final confirmation = Completer<String>();
      q.add(
        [file],
        upload: (_, attempt, _) {
          transfer = attempt;
          return confirmation.future;
        },
        send: (_, _, _) async {},
      );
      await Future<void>.delayed(Duration.zero);
      transfer.progress(128);
      expect(file.percent, 12);
      expect(file.secondsLeft, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 550));
      transfer.progress(256);
      expect(file.percent, 25);
      expect(file.secondsLeft, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 550));
      transfer.progress(384);
      expect(file.secondsLeft, greaterThan(0));
      await Future<void>.delayed(const Duration(milliseconds: 4100));
      expect(file.secondsLeft, isNull);
      expect(file.percent, 37);
      transfer.progress(1024);
      expect(file.state, AttachmentState.finalizing);
      confirmation.complete('url');
      await Future<void>.delayed(Duration.zero);
      expect(file.state, AttachmentState.completed);
    },
  );

  testWidgets('one preview returns a single captioned image only after send', (
    tester,
  ) async {
    PreSendResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await PreSendEditorScreen.show(
                context,
                filePath: 'assets/images/app_logo.png',
                type: 'image',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(PreSendEditorScreen), findsOneWidget);
    expect(find.byTooltip('Crop'), findsOneWidget);
    expect(find.byTooltip('Rotate'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byType(TextField), '  caption  ');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(Attachment.photo(result!, 100, 2).body, 'caption');
    expect(result!.path, 'assets/images/app_logo.png');
  });
  testWidgets(
    'two slots, stall aborts, peers progress and only failed row retries',
    (tester) async {
      final q = AttachmentQueue(
        conversation: () async => 'chat',
        timeout: const Duration(seconds: 5),
      );
      final a = doc('a.pdf'), b = doc('b.pdf'), c = doc('c.pdf');
      final paths = <String>[];
      final stalled = Completer<String>();
      var aborted = false;
      final sent = <Attachment>[];
      q.add(
        [a, b, c],
        upload: (file, attempt, retry) async {
          paths.add(file.objectPath('owner'));
          if (file == a && !retry) {
            attempt.abort = () => aborted = true;
            return stalled.future;
          }
          return 'url';
        },
        send: (file, _, _) async {
          sent.add(file);
        },
      );
      expect(c.state, AttachmentState.queued);
      await tester.pump();
      expect(sent, [b, c]);
      await tester.pump(const Duration(seconds: 5));
      expect(aborted, isTrue);
      expect(q.rows, [a]);
      expect(a.state, AttachmentState.failed);
      q.retry(a);
      q.retry(a);
      q.retry(b);
      stalled.complete('late response');
      await tester.pump();
      expect(sent, [b, c, a]);
      expect(paths, [a, b, c, a].map((f) => f.objectPath('owner')));
      expect(q.rows, isEmpty);
      q.dispose();
    },
  );

  testWidgets(
    'storage checkpoint survives send failure and disposal ignores late progress',
    (tester) async {
      final q = AttachmentQueue(conversation: () async => 'chat');
      final a = doc('a');
      final urls = <String?>[];
      var transfers = 0, sends = 0;
      q.add(
        [a],
        upload: (_, _, _) async {
          transfers++;
          return 'stored';
        },
        send: (_, _, url) async {
          urls.add(url);
          if (++sends == 1) throw StateError('unavailable');
        },
      );
      await tester.pump();
      expect(a.state, AttachmentState.failed);
      q.retry(a);
      await tester.pump();
      expect([transfers, sends], [1, 2]);
      expect(urls, ["stored", "stored"]);
      expect(a.state, AttachmentState.completed);
      final lateUpload = Completer<String>();
      q.add(
        [doc('b')],
        upload: (_, _, _) => lateUpload.future,
        send: (_, _, _) async {
          sends++;
        },
      );
      await tester.pump();
      q.dispose();
      lateUpload.complete('late');
      await tester.pump();
      expect(sends, 2);
    },
  );

  testWidgets(
    'documents retain display name, size and directional failed-row action',
    (tester) async {
      final q = AttachmentQueue(conversation: () async => 'chat');
      final a = doc('${'مستند طويل ' * 20}.pdf');
      expect(a.type, 'file');
      expect(a.body, a.name);
      expect(a.metadata, isNull);
      q.add(
        [a],
        upload: (_, _, _) async => 'url',
        send: (_, _, _) async {
          throw StateError('failed');
        },
      );
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 320,
                child: AttachmentRows(queue: q, arabic: true),
              ),
            ),
          ),
        ),
      );
      expect(find.text(a.name), findsOneWidget);
      expect(find.text('PDF · 1.0 ك.ب'), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      q.dispose();
    },
  );

  test(
    'editor result retains edited path, caption and single-photo limits',
    () {
      for (final limit in [0, 1, 2]) {
        final file = Attachment.photo(
          const PreSendResult(
            path: '/cache/edited.png',
            caption: 'صورة',
            type: 'image',
          ),
          301,
          limit,
        );
        expect(file.name, 'edited.png');
        expect(file.body, 'صورة');
        expect(file.type, 'image');
        expect(file.metadata, limit == 0 ? null : {'max_views': limit});
        expect(file.objectPath('me'), 'chats/me/${file.id}.png');
      }
    },
  );
}
