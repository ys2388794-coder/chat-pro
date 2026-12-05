import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/social/notes/note_profiles.dart';
import 'package:chat_pro/features/social/notes/note_reactions.dart';
import 'package:chat_pro/features/social/notes/note_style.dart';
import 'package:chat_pro/features/social/notes_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  avatarTests();
  test('five pages of six styles, ids unique, default resolves', () {
    expect(NoteStyles.pages.length, 5);
    expect(NoteStyles.pages.every((p) => p.length == 6), isTrue);
    final ids = NoteStyles.pages.expand((p) => p).map((s) => s.id).toSet();
    expect(ids.length, 30);
    expect(NoteStyles.byId(NoteStyles.defaultId), isNotNull);
  });

  test('legacy hex notes still render; unknown input falls back to default', () {
    final legacy = NoteStyles.resolve(styleId: '', bgHex: '#112233', textHex: '#FFFFFF');
    expect(legacy.fill, const Color(0xFF112233));
    final bad = NoteStyles.resolve(styleId: '', bgHex: 'zz', textHex: '');
    expect(bad.id, NoteStyles.defaultStyle.id);
  });

  test('every style fill is opaque', () {
    for (final s in NoteStyles.pages.expand((p) => p)) {
      expect(s.fill.a, 1.0, reason: s.id);
    }
  });

  test('reactions: legacy liked_by is merged, the author is never counted', () async {
    final repo = NoteReactionsRepo.instance;
    await repo.load(['a'], legacyLikedBy: {'a': ['x', 'a', 'y']});
    expect(repo.count('a'), 2);
    expect(repo.reactedBy('a', 'x'), isTrue);
    expect(repo.reactedBy('a', 'a'), isFalse);
    repo.forget('a');
    expect(repo.count('a'), 0);
  });

  testWidgets('tray pill: own note shows count only when someone reacted', (tester) async {
    final note = SocialNoteModel.fromRow({
      'author_id': 'me',
      'text': 'hi',
      'expires_at': DateTime.now().add(const Duration(hours: 5)).toUtc().toIso8601String(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    Widget build(int n) => MaterialApp(
          home: Scaffold(
            backgroundColor: DarkTrust.canvas,
            body: Center(
                child: SizedBox(
                    width: 90,
                    height: 128,
                    child: NoteThoughtBubble(avatar: '', labelBelow: 'You', note: note, isOwn: true, heartCount: n))),
          ),
        );
    await tester.pumpWidget(build(0));
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    await tester.pumpWidget(build(3));
    expect(find.text('3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void avatarTests() {
  test('a photo URL or an avatars/ path is a picture; an emoji or blank is not', () {
    expect(isNotePhotoValue('https://x.supabase.co/storage/v1/object/public/chat-pro-media/avatars/u/1.jpg'), isTrue);
    expect(isNotePhotoValue('avatars/u/1_avatar.jpg'), isTrue);
    expect(isNotePhotoValue('🦊'), isFalse);
    expect(isNotePhotoValue(''), isFalse);
    expect(isNotePhotoValue(null), isFalse);
  });

  testWidgets('NotePhotoAvatar never draws an emoji', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: NotePhotoAvatar(avatar: '🦊', radius: 20))));
    expect(find.text('🦊'), findsNothing);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });
}
