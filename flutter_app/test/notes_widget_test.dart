import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/features/social/notes_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestReplyDispatcher implements NoteChatReplyDispatcher {
  final List<NoteChatDelivery> sent = [];

  @override
  Future<NoteChatDelivery> sendReplyToDirectChat({
    required String myClerkUserId,
    required String myDisplayName,
    required SocialNoteModel note,
    required String replyText,
    String? noteReplyId,
  }) async {
    final delivery = NoteChatDelivery(
      targetPeerClerkUserId: note.clerkUserId,
      chatMessageBody: NoteReplyFormatter.formatReplyMessage(note, replyText),
      metadata: NoteReplyFormatter.buildReplyMetadata(
        note,
        noteReplyId: noteReplyId,
      ),
      remoteConversationId: 'conv_${myClerkUserId}_${note.clerkUserId}',
      remoteMessageId: 'msg_${sent.length + 1}',
    );
    sent.add(delivery);
    return delivery;
  }
}

class _OpenedChat {
  const _OpenedChat({
    required this.peerClerkUserId,
    required this.title,
    required this.avatar,
  });

  final String peerClerkUserId;
  final String title;
  final String avatar;
}

void main() {
  final fixedNow = DateTime.utc(2026, 12, 4, 15, 0, 0);

  LocalAccount makeMe() => LocalAccount(
        uid: 'user_me',
        email: 'me@example.com',
        username: 'me',
        displayName: 'Me',
        avatar: '🦊',
        publicKey: 'pk_test',
        isActive: true,
        lastUsedAt: fixedNow,
      );

  Widget buildHarness({
    required InMemoryNotesRepository repo,
    required LocalAccount me,
    List<_OpenedChat>? openedChats,
  }) {
    return ProviderScope(
      overrides: [
        notesRepositoryProvider.overrideWithValue(repo),
        openDirectChatProvider.overrideWithValue(
          (
            BuildContext context, {
            required String peerClerkUserId,
            required String title,
            required String avatar,
          }) async {
            openedChats?.add(
              _OpenedChat(
                peerClerkUserId: peerClerkUserId,
                title: title,
                avatar: avatar,
              ),
            );
          },
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: Column(
            children: [
              NotesTray(
                me: me,
                contactsOverride: const [],
                now: fixedNow,
                animate: false,
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets(
    'NotesTray filters expired notes and enforces mutuals / close friends audience',
    (tester) async {
      final me = makeMe();
      final dispatcher = _TestReplyDispatcher();

      final aliceMutual = SocialNoteModel(
        id: 'note_alice',
        clerkUserId: 'user_alice',
        username: 'alice',
        displayName: 'Alice',
        avatar: '🐼',
        text: 'Hello mutuals!',
        bgColorHex: '#5B4BDB',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.mutuals,
        createdAt: fixedNow.subtract(const Duration(hours: 2)),
        expiresAt: fixedNow.add(const Duration(hours: 22)),
      );

      final bobCloseAllowed = SocialNoteModel(
        id: 'note_bob',
        clerkUserId: 'user_bob',
        username: 'bob',
        displayName: 'Bob',
        avatar: '🦉',
        text: 'Close friends secret',
        bgColorHex: '#00A884',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.closeFriends,
        createdAt: fixedNow.subtract(const Duration(hours: 1)),
        expiresAt: fixedNow.add(const Duration(hours: 23)),
      );

      final carolCloseDenied = SocialNoteModel(
        id: 'note_carol',
        clerkUserId: 'user_carol',
        username: 'carol',
        displayName: 'Carol',
        avatar: '🐯',
        text: 'Not for you',
        bgColorHex: '#1E2433',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.closeFriends,
        createdAt: fixedNow.subtract(const Duration(hours: 1)),
        expiresAt: fixedNow.add(const Duration(hours: 23)),
      );

      final daveExpired = SocialNoteModel(
        id: 'note_dave',
        clerkUserId: 'user_dave',
        username: 'dave',
        displayName: 'Dave',
        avatar: '🐧',
        text: 'Yesterday note',
        bgColorHex: '#FFFFFF',
        textColorHex: '#111827',
        audience: NoteAudience.mutuals,
        createdAt: fixedNow.subtract(const Duration(hours: 25)),
        expiresAt: fixedNow.subtract(const Duration(hours: 1)),
      );

      final eveStranger = SocialNoteModel(
        id: 'note_eve',
        clerkUserId: 'user_eve',
        username: 'eve',
        displayName: 'Eve',
        avatar: '🦄',
        text: 'Stranger thought',
        bgColorHex: '#FFFFFF',
        textColorHex: '#111827',
        audience: NoteAudience.mutuals,
        createdAt: fixedNow.subtract(const Duration(minutes: 30)),
        expiresAt: fixedNow.add(const Duration(hours: 23, minutes: 30)),
      );

      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        initialNotes: [
          aliceMutual,
          bobCloseAllowed,
          carolCloseDenied,
          daveExpired,
          eveStranger,
        ],
        mutualsByUser: const {
          'user_me': {'user_alice', 'user_bob', 'user_carol', 'user_dave'},
        },
        closeFriendsByAuthor: const {
          'user_bob': {'user_me'},
          'user_carol': {'user_someone_else'},
        },
        clock: () => fixedNow,
      );

      await tester.pumpWidget(buildHarness(repo: repo, me: me));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('notes_tray')), findsOneWidget);
      expect(find.byKey(const Key('note_bubble_own')), findsOneWidget);
      expect(find.text('Your note'), findsOneWidget);

      // Visible: Alice (mutual) and Bob (close friend).
      expect(find.byKey(const Key('note_bubble_user_alice')), findsOneWidget);
      expect(find.text('Hello mutuals!'), findsOneWidget);
      expect(find.byKey(const Key('note_bubble_user_bob')), findsOneWidget);
      expect(find.text('Close friends secret'), findsOneWidget);

      // Hidden: Carol (close friends denied), Dave (expired), Eve (not mutual).
      expect(find.byKey(const Key('note_bubble_user_carol')), findsNothing);
      expect(find.byKey(const Key('note_bubble_user_dave')), findsNothing);
      expect(find.byKey(const Key('note_bubble_user_eve')), findsNothing);
    },
  );

  testWidgets(
    'NoteComposerSheet enforces 60-char limit, custom colors, optional song, and audience',
    (tester) async {
      final me = makeMe();
      final repo = InMemoryNotesRepository(
        replyDispatcher: _TestReplyDispatcher(),
        clock: () => fixedNow,
      );

      await tester.pumpWidget(buildHarness(repo: repo, me: me));
      await tester.pumpAndSettle();

      // Open composer from "Your note".
      await tester.tap(find.byKey(const Key('note_bubble_own')));
      await tester.pumpAndSettle();

      expect(find.text('New Note (24h)'), findsOneWidget);

      // Enter 75 characters — input formatter must cap at 60 characters.
      final tooLong = 'A' * 75;
      final textField = find.byKey(const Key('note_composer_text_field'));
      await tester.enterText(textField, tooLong);
      await tester.pumpAndSettle();

      expect(find.text('60/60'), findsOneWidget);
      final fieldWidget = tester.widget<TextField>(textField);
      expect(fieldWidget.controller!.text.length, 60);

      // Pick custom colors (bg: #5B4BDB, text: #FFFFFF).
      await tester.ensureVisible(
        find.byKey(const Key('note_composer_custom_color_toggle')),
      );
      await tester.tap(
        find.byKey(const Key('note_composer_custom_color_toggle')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('note_bg_swatch_#5B4BDB')));
      await tester.tap(find.byKey(const Key('note_bg_swatch_#5B4BDB')));
      await tester.ensureVisible(find.byKey(const Key('note_fg_swatch_#FFFFFF')));
      await tester.tap(find.byKey(const Key('note_fg_swatch_#FFFFFF')));
      await tester.pumpAndSettle();

      // Attach an optional song manually.
      await tester.ensureVisible(
        find.byKey(const Key('note_composer_manual_song_toggle')),
      );
      await tester.tap(
        find.byKey(const Key('note_composer_manual_song_toggle')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('note_composer_song_title_field')),
        'Midnight City',
      );
      await tester.enterText(
        find.byKey(const Key('note_composer_song_artist_field')),
        'M83',
      );
      await tester.ensureVisible(
        find.byKey(const Key('note_composer_attach_song_btn')),
      );
      await tester.tap(find.byKey(const Key('note_composer_attach_song_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Midnight City'), findsOneWidget);

      // Switch audience to Close Friends.
      await tester.ensureVisible(find.text('Close Friends'));
      await tester.tap(find.text('Close Friends'));
      await tester.pumpAndSettle();

      // Share the note.
      await tester.ensureVisible(
        find.byKey(const Key('note_composer_share_btn')),
      );
      await tester.tap(find.byKey(const Key('note_composer_share_btn')));
      await tester.pumpAndSettle();

      final saved = await repo.fetchUserNote(clerkUserId: 'user_me');
      expect(saved, isNotNull);
      expect(saved!.text.length, 60);
      expect(saved.bgColorHex, '#5B4BDB');
      expect(saved.textColorHex, '#FFFFFF');
      expect(saved.songTitle, 'Midnight City');
      expect(saved.songArtist, 'M83');
      expect(saved.audience, NoteAudience.closeFriends);
      expect(saved.expiresAt, fixedNow.add(const Duration(hours: 24)));
    },
  );

  testWidgets(
    'Tapping a friend note opens sheet with likes & replies and routes reply to 1:1 chat with author',
    (tester) async {
      final me = makeMe();
      final dispatcher = _TestReplyDispatcher();
      final openedChats = <_OpenedChat>[];

      final aliceNote = SocialNoteModel(
        id: 'note_alice',
        clerkUserId: 'user_alice',
        username: 'alice',
        displayName: 'Alice',
        avatar: '🐼',
        text: 'Study session at the library',
        bgColorHex: '#5B4BDB',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.mutuals,
        createdAt: fixedNow.subtract(const Duration(hours: 1)),
        expiresAt: fixedNow.add(const Duration(hours: 23)),
        likes: [
          NoteLike(
            id: 'like_1',
            noteId: 'note_alice',
            clerkUserId: 'user_bob',
            displayName: 'Bob',
            username: 'bob',
            avatar: '🦉',
            createdAt: fixedNow.subtract(const Duration(minutes: 30)),
          ),
        ],
        replies: [
          NoteReply(
            id: 'reply_1',
            noteId: 'note_alice',
            clerkUserId: 'user_bob',
            noteAuthorClerkUserId: 'user_alice',
            body: 'Saving you a seat!',
            displayName: 'Bob',
            username: 'bob',
            avatar: '🦉',
            createdAt: fixedNow.subtract(const Duration(minutes: 20)),
          ),
        ],
      );

      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        initialNotes: [aliceNote],
        mutualsByUser: const {
          'user_me': {'user_alice'},
        },
        clock: () => fixedNow,
      );

      await tester.pumpWidget(
        buildHarness(repo: repo, me: me, openedChats: openedChats),
      );
      await tester.pumpAndSettle();

      // Tap Alice's note bubble in the tray.
      await tester.tap(find.byKey(const Key('note_bubble_user_alice')));
      await tester.pumpAndSettle();

      // Sheet shows existing likes and replies.
      expect(find.byKey(const Key('note_likes_section')), findsOneWidget);
      expect(find.text('1 like'), findsOneWidget);
      expect(find.byKey(const Key('note_replies_section')), findsOneWidget);
      expect(find.text('1 reply'), findsOneWidget);
      expect(find.text('Saving you a seat!'), findsOneWidget);

      // Toggle like -> increments to 2 likes.
      await tester.tap(find.byKey(const Key('note_like_button')));
      await tester.pumpAndSettle();
      expect(find.text('2 likes'), findsOneWidget);

      // Type a reply and send -> dispatches to 1:1 chat with Alice AND opens Alice's chat.
      final replyField = find.byKey(const Key('note_reply_field'));
      await tester.ensureVisible(replyField);
      await tester.enterText(replyField, 'Bringing snacks!');
      await tester.tap(find.byKey(const Key('note_reply_send_btn')));
      await tester.pumpAndSettle();

      expect(dispatcher.sent.length, 1);
      expect(dispatcher.sent.single.targetPeerClerkUserId, 'user_alice');
      expect(
        dispatcher.sent.single.chatMessageBody,
        contains('Study session at the library'),
      );
      expect(
        dispatcher.sent.single.chatMessageBody,
        contains('Bringing snacks!'),
      );

      expect(openedChats.length, 1);
      expect(openedChats.single.peerClerkUserId, 'user_alice');
      expect(openedChats.single.title, 'Alice');

      final savedReplies = await repo.fetchReplies('note_alice');
      expect(savedReplies.length, 2);
      expect(savedReplies.last.clerkUserId, 'user_me');
      expect(savedReplies.last.body, 'Bringing snacks!');
    },
  );

  testWidgets(
    'Tapping own note opens OwnNoteSheet showing likes & replies and supports delete',
    (tester) async {
      final me = makeMe();
      final myNote = SocialNoteModel(
        id: 'note_me',
        clerkUserId: 'user_me',
        username: 'me',
        displayName: 'Me',
        avatar: '🦊',
        text: 'Building Chat Pro!',
        bgColorHex: '#00A884',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.closeFriends,
        createdAt: fixedNow.subtract(const Duration(hours: 2)),
        expiresAt: fixedNow.add(const Duration(hours: 22)),
        likes: [
          NoteLike(
            id: 'l1',
            noteId: 'note_me',
            clerkUserId: 'user_alice',
            displayName: 'Alice',
            username: 'alice',
            avatar: '🐼',
            createdAt: fixedNow.subtract(const Duration(minutes: 40)),
          ),
        ],
        replies: [
          NoteReply(
            id: 'r1',
            noteId: 'note_me',
            clerkUserId: 'user_alice',
            noteAuthorClerkUserId: 'user_me',
            body: 'Ship it!',
            displayName: 'Alice',
            username: 'alice',
            avatar: '🐼',
            createdAt: fixedNow.subtract(const Duration(minutes: 10)),
          ),
        ],
      );

      final repo = InMemoryNotesRepository(
        replyDispatcher: _TestReplyDispatcher(),
        initialNotes: [myNote],
        clock: () => fixedNow,
      );

      await tester.pumpWidget(buildHarness(repo: repo, me: me));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('note_bubble_own')));
      await tester.pumpAndSettle();

      expect(find.text('Likes (1)'), findsOneWidget);
      expect(find.text('Replies (1)'), findsOneWidget);
      expect(find.text('Ship it!'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('own_note_delete_btn')));
      await tester.tap(find.byKey(const Key('own_note_delete_btn')));
      await tester.pumpAndSettle();

      expect(await repo.fetchUserNote(clerkUserId: 'user_me'), isNull);
      expect(find.text('Note...'), findsOneWidget);
    },
  );
}
