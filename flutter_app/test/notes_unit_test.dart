import 'package:chat_pro/features/social/notes_model.dart';
import 'package:chat_pro/features/social/notes_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingReplyDispatcher implements NoteChatReplyDispatcher {
  final List<NoteChatDelivery> deliveries = [];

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
      remoteMessageId: 'msg_${deliveries.length + 1}',
    );
    deliveries.add(delivery);
    return delivery;
  }
}

void main() {
  final baseTime = DateTime.utc(2026, 12, 4, 12, 0, 0);

  SocialNoteModel makeNote({
    String id = 'note_1',
    String clerkUserId = 'user_alice',
    String username = 'alice',
    String displayName = 'Alice',
    String text = 'Grabbing coffee',
    String bgColorHex = '#5B4BDB',
    String textColorHex = '#FFFFFF',
    NoteAudience audience = NoteAudience.mutuals,
    DateTime? createdAt,
    DateTime? expiresAt,
    String songTitle = '',
    String songArtist = '',
    String songUrl = '',
    List<NoteLike> likes = const [],
    List<NoteReply> replies = const [],
  }) {
    final created = createdAt ?? baseTime;
    return SocialNoteModel(
      id: id,
      clerkUserId: clerkUserId,
      username: username,
      displayName: displayName,
      avatar: '🦊',
      text: text,
      bgColorHex: bgColorHex,
      textColorHex: textColorHex,
      audience: audience,
      createdAt: created,
      expiresAt: expiresAt ?? created.add(NoteValidation.noteTtl),
      songTitle: songTitle,
      songArtist: songArtist,
      songUrl: songUrl,
      likes: likes,
      replies: replies,
    );
  }

  group('60-character limit and note input validation', () {
    test('accepts exactly 60 characters', () {
      final sixty = 'a' * 60;
      expect(NoteValidation.charCount(sixty), 60);
      expect(NoteValidation.isWithinCharLimit(sixty), isTrue);
      expect(NoteValidation.validateNoteInput(text: sixty), isNull);
    });

    test('rejects 61 characters', () {
      final sixtyOne = 'a' * 61;
      expect(NoteValidation.charCount(sixtyOne), 61);
      expect(NoteValidation.isWithinCharLimit(sixtyOne), isFalse);
      final err = NoteValidation.validateNoteInput(text: sixtyOne);
      expect(err, isNotNull);
      expect(err, contains('60'));
    });

    test('truncates cleanly on Unicode rune boundaries', () {
      final emojis = List.filled(65, '🎵').join();
      final truncated = NoteValidation.truncateToLimit(emojis);
      expect(NoteValidation.charCount(truncated), 60);
      expect(NoteValidation.isWithinCharLimit(truncated), isTrue);
    });

    test('rejects empty text when no song is attached, but allows song-only note', () {
      expect(NoteValidation.validateNoteInput(text: '   '), isNotNull);
      expect(
        NoteValidation.validateNoteInput(
          text: '',
          song: const NoteSong(title: 'Midnight City', artist: 'M83'),
        ),
        isNull,
      );
    });

    test('repository upsertNote enforces the 60-character limit', () async {
      final dispatcher = _RecordingReplyDispatcher();
      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        clock: () => baseTime,
      );

      await expectLater(
        () => repo.upsertNote(
          clerkUserId: 'user_me',
          username: 'me',
          displayName: 'Me',
          avatar: '🦊',
          text: 'x' * 61,
          bgColorHex: '#5B4BDB',
          textColorHex: '#FFFFFF',
          audience: NoteAudience.mutuals,
        ),
        throwsA(isA<ArgumentError>()),
      );

      final saved = await repo.upsertNote(
        clerkUserId: 'user_me',
        username: 'me',
        displayName: 'Me',
        avatar: '🦊',
        text: 'x' * 60,
        bgColorHex: '#5B4BDB',
        textColorHex: '#FFFFFF',
        audience: NoteAudience.mutuals,
      );
      expect(saved.text.length, 60);
      expect(saved.bgColorHex, '#5B4BDB');
      expect(saved.textColorHex, '#FFFFFF');
    });

    test('normalizes valid hex colors and falls back on invalid values', () {
      expect(NoteValidation.normalizeHexColor('#5b4bdb'), '#5B4BDB');
      expect(NoteValidation.normalizeHexColor('00a884'), '#00A884');
      expect(
        NoteValidation.normalizeHexColor('not-a-color', fallback: '#111827'),
        '#111827',
      );
    });
  });

  group('24-hour note expiry', () {
    test('new note expires exactly 24 hours after creation', () async {
      final dispatcher = _RecordingReplyDispatcher();
      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        clock: () => baseTime,
      );

      final note = await repo.upsertNote(
        clerkUserId: 'user_me',
        username: 'me',
        displayName: 'Me',
        avatar: '🦊',
        text: 'Fresh thought',
        bgColorHex: '#FFFFFF',
        textColorHex: '#111827',
        audience: NoteAudience.mutuals,
      );

      expect(note.expiresAt, baseTime.add(const Duration(hours: 24)));
      expect(
        note.isExpiredAt(baseTime.add(const Duration(hours: 23, minutes: 59, seconds: 59))),
        isFalse,
      );
      expect(note.isExpiredAt(baseTime.add(const Duration(hours: 24))), isTrue);
      expect(note.isExpiredAt(baseTime.add(const Duration(hours: 25))), isTrue);
      expect(
        note.timeRemainingAt(baseTime.add(const Duration(hours: 25))),
        Duration.zero,
      );
    });

    test('client filter and repository hide expired own and friend notes', () async {
      final activeFriend = makeNote(
        id: 'note_active',
        clerkUserId: 'user_alice',
        createdAt: baseTime,
      );
      final expiredFriend = makeNote(
        id: 'note_expired_friend',
        clerkUserId: 'user_bob',
        createdAt: baseTime.subtract(const Duration(hours: 24, minutes: 1)),
      );
      final expiredOwn = makeNote(
        id: 'note_expired_own',
        clerkUserId: 'user_me',
        createdAt: baseTime.subtract(const Duration(hours: 25)),
      );

      final ctx = const NoteAudienceContext(
        viewerClerkUserId: 'user_me',
        mutualClerkUserIds: {'user_alice', 'user_bob'},
      );

      final visible = NoteFilter.filterVisible(
        [activeFriend, expiredFriend, expiredOwn],
        ctx,
        now: baseTime,
      );
      expect(visible.map((n) => n.id), ['note_active']);

      final repo = InMemoryNotesRepository(
        replyDispatcher: _RecordingReplyDispatcher(),
        initialNotes: [activeFriend, expiredFriend, expiredOwn],
        mutualsByUser: const {
          'user_me': {'user_alice', 'user_bob'},
        },
        clock: () => baseTime,
      );

      expect(await repo.fetchUserNote(clerkUserId: 'user_me'), isNull);
      final tray = await repo.fetchActiveNotes(viewerClerkUserId: 'user_me');
      expect(tray.map((n) => n.clerkUserId), ['user_alice']);
    });
  });

  group('audience filtering (mutuals and close friends)', () {
    test('mutuals note is visible only to mutuals and hidden from strangers or blocked users', () {
      final aliceNote = makeNote(
        clerkUserId: 'user_alice',
        audience: NoteAudience.mutuals,
      );

      expect(
        NoteFilter.isVisibleTo(
          aliceNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_bob',
            mutualClerkUserIds: {'user_alice'},
          ),
          now: baseTime,
        ),
        isTrue,
      );

      expect(
        NoteFilter.isVisibleTo(
          aliceNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_stranger',
            mutualClerkUserIds: {'user_someone_else'},
          ),
          now: baseTime,
        ),
        isFalse,
      );

      expect(
        NoteFilter.isVisibleTo(
          aliceNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_bob',
            mutualClerkUserIds: {'user_alice'},
            blockedClerkUserIds: {'user_alice'},
          ),
          now: baseTime,
        ),
        isFalse,
      );
    });

    test('close_friends note is visible only to close friends and author, not regular mutuals', () {
      final closeNote = makeNote(
        clerkUserId: 'user_alice',
        audience: NoteAudience.closeFriends,
      );

      // Author always sees own note.
      expect(
        NoteFilter.isVisibleTo(
          closeNote,
          const NoteAudienceContext(viewerClerkUserId: 'user_alice'),
          now: baseTime,
        ),
        isTrue,
      );

      // Regular mutual who is NOT a close friend cannot see it.
      expect(
        NoteFilter.isVisibleTo(
          closeNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_regular_mutual',
            mutualClerkUserIds: {'user_alice'},
          ),
          now: baseTime,
        ),
        isFalse,
      );

      // Close friend CAN see it.
      expect(
        NoteFilter.isVisibleTo(
          closeNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_bestie',
            mutualClerkUserIds: {'user_alice'},
            closeFriendAuthorClerkUserIds: {'user_alice'},
          ),
          now: baseTime,
        ),
        isTrue,
      );

      // Blocked user cannot see it even if previously in close friends.
      expect(
        NoteFilter.isVisibleTo(
          closeNote,
          const NoteAudienceContext(
            viewerClerkUserId: 'user_bestie',
            closeFriendAuthorClerkUserIds: {'user_alice'},
            blockedClerkUserIds: {'user_alice'},
          ),
          now: baseTime,
        ),
        isFalse,
      );
    });

    test('parses canonical clerk_user_id rows and legacy audience values', () {
      final row = {
        'id': 'uuid-123',
        'clerk_user_id': 'user_2clerkTextId',
        'text': 'Hello world',
        'bg_color_hex': '#00A884',
        'text_color_hex': '#FFFFFF',
        'song_title': 'Starboy',
        'song_artist': 'The Weeknd',
        'song_url': 'https://music.youtube.com/search?q=Starboy',
        'audience': 'close_friends',
        'created_at': baseTime.toIso8601String(),
        'expires_at': baseTime.add(const Duration(hours: 24)).toIso8601String(),
        'profiles': {
          'username': 'alice',
          'display_name': 'Alice',
          'avatar_url': '🐼',
        },
      };

      final model = SocialNoteModel.fromRow(row);
      expect(model.id, 'uuid-123');
      expect(model.clerkUserId, 'user_2clerkTextId');
      expect(model.audience, NoteAudience.closeFriends);
      expect(model.hasMusic, isTrue);
      expect(model.songTitle, 'Starboy');
      expect(model.avatar, '🐼');
      expect(NoteAudience.parse('mutual'), NoteAudience.mutuals);
      expect(NoteAudience.parse('close'), NoteAudience.closeFriends);
    });
  });

  group('reply-to-chat routing and likes', () {
    test('replyToNote routes reply to 1:1 chat with the note author and records note_reply', () async {
      final dispatcher = _RecordingReplyDispatcher();
      final aliceNote = makeNote(
        id: 'note_alice_1',
        clerkUserId: 'user_alice',
        username: 'alice',
        displayName: 'Alice',
        text: 'Anyone up for ramen?',
      );
      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        initialNotes: [aliceNote],
        mutualsByUser: const {
          'user_bob': {'user_alice'},
        },
        clock: () => baseTime,
      );

      final result = await repo.replyToNote(
        note: aliceNote,
        replierClerkUserId: 'user_bob',
        replierDisplayName: 'Bob',
        replierUsername: 'bob',
        replierAvatar: '🐼',
        replyText: 'Count me in!',
      );

      // Verify 1:1 chat dispatch targeted the note's author specifically.
      expect(dispatcher.deliveries.length, 1);
      final delivery = dispatcher.deliveries.single;
      expect(delivery.targetPeerClerkUserId, 'user_alice');
      expect(result.targetPeerClerkUserId, 'user_alice');
      expect(delivery.chatMessageBody, contains('Anyone up for ramen?'));
      expect(delivery.chatMessageBody, contains('Count me in!'));
      expect(delivery.metadata['kind'], 'note_reply');
      expect(delivery.metadata['note_id'], 'note_alice_1');
      expect(delivery.metadata['note_author_clerk_user_id'], 'user_alice');

      // Verify reply is persisted on the note for the detail sheet.
      final replies = await repo.fetchReplies('note_alice_1');
      expect(replies.length, 1);
      expect(replies.single.clerkUserId, 'user_bob');
      expect(replies.single.noteAuthorClerkUserId, 'user_alice');
      expect(replies.single.body, 'Count me in!');
    });

    test('replyToNote refuses replies to expired notes or blank text', () async {
      final dispatcher = _RecordingReplyDispatcher();
      final expiredNote = makeNote(
        id: 'note_old',
        clerkUserId: 'user_alice',
        createdAt: baseTime.subtract(const Duration(hours: 25)),
      );
      final activeNote = makeNote(
        id: 'note_live',
        clerkUserId: 'user_alice',
        createdAt: baseTime,
      );
      final repo = InMemoryNotesRepository(
        replyDispatcher: dispatcher,
        initialNotes: [expiredNote, activeNote],
        clock: () => baseTime,
      );

      await expectLater(
        () => repo.replyToNote(
          note: expiredNote,
          replierClerkUserId: 'user_bob',
          replierDisplayName: 'Bob',
          replierUsername: 'bob',
          replierAvatar: '🐼',
          replyText: 'Too late!',
        ),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        () => repo.replyToNote(
          note: activeNote,
          replierClerkUserId: 'user_bob',
          replierDisplayName: 'Bob',
          replierUsername: 'bob',
          replierAvatar: '🐼',
          replyText: '   ',
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(dispatcher.deliveries, isEmpty);
    });

    test('toggleLike adds and removes likes keyed by clerkUserId', () async {
      final aliceNote = makeNote(id: 'note_like_1', clerkUserId: 'user_alice');
      final repo = InMemoryNotesRepository(
        replyDispatcher: _RecordingReplyDispatcher(),
        initialNotes: [aliceNote],
        clock: () => baseTime,
      );

      final liked = await repo.toggleLike(
        note: aliceNote,
        likerClerkUserId: 'user_bob',
        likerDisplayName: 'Bob',
      );
      expect(liked, isTrue);
      expect((await repo.fetchLikes('note_like_1')).map((l) => l.clerkUserId), [
        'user_bob',
      ]);

      final updated = (await repo.fetchUserNote(clerkUserId: 'user_alice'))!;
      final unliked = await repo.toggleLike(
        note: updated,
        likerClerkUserId: 'user_bob',
      );
      expect(unliked, isFalse);
      expect(await repo.fetchLikes('note_like_1'), isEmpty);
    });
  });
}
