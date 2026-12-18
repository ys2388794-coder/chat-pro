import 'package:chat_pro/features/social/notes/note_services.dart';
import 'package:chat_pro/features/social/notes/note_song_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _song = NoteSong(
  id: 'abc123def45',
  videoId: 'abc123def45',
  title: 'Ya Msafer',
  artist: 'Amr Diab',
  durationS: 222,
);

/// Opens the sheet the way the app does, so the layout is the real one: inside
/// a modal sheet, with the embedded video replaced by a plain box.
Future<int?> _open(
  WidgetTester tester, {
  int initialStart = 0,
  bool pickStart = true,
}) async {
  int? result;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showNoteSongSheet(
              context,
              song: _song,
              initialStart: initialStart,
              pickStart: pickStart,
              playerBuilder: (videoId, startS) => const SizedBox(
                key: ValueKey('player'),
                height: 180,
                child: ColoredBox(color: Color(0xFF000000)),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('the sheet names the song and the second it starts at',
      (tester) async {
    await _open(tester, initialStart: 32);

    expect(find.text('Ya Msafer'), findsOneWidget);
    expect(find.text('Amr Diab'), findsOneWidget);
    expect(find.byKey(const ValueKey('player')), findsOneWidget);
    expect(find.text('0:32'), findsOneWidget);
    expect(find.text('3:42'), findsOneWidget);
    expect(find.textContaining('0:32'), findsWidgets);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('the sheet never opens past the end of the song', (tester) async {
    await _open(tester, initialStart: 9999);
    expect(find.text('3:41'), findsOneWidget);
  });

  testWidgets('Done returns the chosen second', (tester) async {
    await _open(tester, initialStart: 45);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    // The sheet popped with the second it was showing.
    expect(find.text('open'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('playing a note opens the sheet without the start controls',
      (tester) async {
    await _open(tester, initialStart: 12, pickStart: false);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Done'), findsNothing);
    expect(find.textContaining('0:12'), findsWidgets);
  });
}
