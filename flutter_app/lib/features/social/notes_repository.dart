import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_chat_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../chats/chat_screen.dart';
import '../chats/chat_service.dart';
import 'notes_model.dart';

/// Result of dispatching a Note reply into the 1:1 chat with the note's author.
@immutable
class NoteChatDelivery {
  const NoteChatDelivery({
    required this.targetPeerClerkUserId,
    required this.chatMessageBody,
    required this.metadata,
    this.remoteConversationId,
    this.remoteMessageId,
  });

  final String targetPeerClerkUserId;
  final String chatMessageBody;
  final Map<String, dynamic> metadata;
  final String? remoteConversationId;
  final String? remoteMessageId;
}

/// Result returned when a user replies to a Note (recorded in `note_replies` + routed to 1:1 chat).
@immutable
class NoteReplyResult {
  const NoteReplyResult({
    required this.reply,
    required this.delivery,
  });

  final NoteReply reply;
  final NoteChatDelivery delivery;

  String get targetPeerClerkUserId => delivery.targetPeerClerkUserId;
}

/// Routes Note replies into the 1:1 direct chat with the note's author.
abstract class NoteChatReplyDispatcher {
  Future<NoteChatDelivery> sendReplyToDirectChat({
    required String myClerkUserId,
    required String myDisplayName,
    required SocialNoteModel note,
    required String replyText,
    String? noteReplyId,
  });
}

/// Default 1:1 chat dispatcher: writes the reply into the local Drift 1:1
/// conversation with [note.clerkUserId] and delivers it over Supabase
/// `conversations`/`messages` (with encrypted relay fallback).
class DefaultNoteChatReplyDispatcher implements NoteChatReplyDispatcher {
  DefaultNoteChatReplyDispatcher({
    required AppDatabase db,
    required SupabaseChatService supabaseChat,
    required ChatService chatService,
  })  : _db = db,
        _supabaseChat = supabaseChat,
        _chatService = chatService;

  final AppDatabase _db;
  final SupabaseChatService _supabaseChat;
  final ChatService _chatService;
  final _uuid = const Uuid();

  @override
  Future<NoteChatDelivery> sendReplyToDirectChat({
    required String myClerkUserId,
    required String myDisplayName,
    required SocialNoteModel note,
    required String replyText,
    String? noteReplyId,
  }) async {
    final peerClerkUserId = note.clerkUserId;
    final formattedBody = NoteReplyFormatter.formatReplyMessage(note, replyText);
    final metadata = NoteReplyFormatter.buildReplyMetadata(
      note,
      noteReplyId: noteReplyId,
    );

    String? remoteConvId;
    String? remoteMsgId;
    final now = DateTime.now();

    // 1. Prefer Supabase 1:1 conversation delivery so the author receives it immediately.
    try {
      remoteConvId = await _supabaseChat.ensureDirectConversation(
        myUid: myClerkUserId,
        peerUid: peerClerkUserId,
      );
      final inserted = await _supabaseChat.sendMessage(
        conversationId: remoteConvId,
        senderId: myClerkUserId,
        type: 'text',
        body: formattedBody,
        notifyPeerUid: peerClerkUserId,
        senderName: myDisplayName,
      );
      remoteMsgId = inserted['id'] as String?;
    } catch (_) {
      // Fall back to local + E2EE relay when Supabase is unavailable.
      try {
        await _chatService.sendTextMessage(
          myUid: myClerkUserId,
          myName: myDisplayName,
          peerUid: peerClerkUserId,
          body: formattedBody,
          meta: metadata,
        );
      } catch (_) {}
    }

    // 2. Always ensure the 1:1 conversation & message exist in local Drift cache
    //    so opening ChatScreen(conversationId: peerClerkUserId) immediately shows it.
    final localMsgId = remoteMsgId ?? _uuid.v4();
    try {
      await _db.messagesDao.insertMessage(
        MessagesCompanion(
          id: Value(localMsgId),
          ownerUid: Value(myClerkUserId),
          conversationId: Value(peerClerkUserId),
          senderUid: Value(myClerkUserId),
          senderName: Value(myDisplayName),
          type: const Value('text'),
          body: Value(formattedBody),
          metadataJson: Value(jsonEncode(metadata)),
          deliveryStatus: const Value('sent'),
          createdAt: Value(now),
        ),
      );
      final existing =
          await _db.chatsDao.getConversation(myClerkUserId, peerClerkUserId);
      await _db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(peerClerkUserId),
          ownerUid: Value(myClerkUserId),
          kind: const Value('direct'),
          title: Value(
            existing?.title.isNotEmpty == true
                ? existing!.title
                : note.displayName,
          ),
          avatar: Value(
            existing?.avatar.isNotEmpty == true ? existing!.avatar : note.avatar,
          ),
          lastMessagePreview: Value(formattedBody),
          lastMessageAt: Value(now),
          unreadCount: Value(existing?.unreadCount ?? 0),
          isPinned: Value(existing?.isPinned ?? false),
          isLocked: Value(existing?.isLocked ?? false),
        ),
      );
    } catch (_) {}

    return NoteChatDelivery(
      targetPeerClerkUserId: peerClerkUserId,
      chatMessageBody: formattedBody,
      metadata: metadata,
      remoteConversationId: remoteConvId,
      remoteMessageId: remoteMsgId,
    );
  }
}

/// Callback used to open the 1:1 chat with a peer (overridable in tests).
typedef OpenDirectChatCallback = Future<void> Function(
  BuildContext context, {
  required String peerClerkUserId,
  required String title,
  required String avatar,
});

Future<void> _defaultOpenDirectChat(
  BuildContext context, {
  required String peerClerkUserId,
  required String title,
  required String avatar,
}) async {
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChatScreen(
        conversationId: peerClerkUserId,
        peerUid: peerClerkUserId,
        title: title,
        avatar: avatar,
        kind: 'direct',
      ),
    ),
  );
}

/// Repository contract for P1 24-hour Notes, likes, replies, and audience filtering.
abstract class NotesRepository {
  Future<List<SocialNoteModel>> fetchActiveNotes({
    required String viewerClerkUserId,
    Set<String> localContactClerkUserIds = const {},
    DateTime? now,
  });

  Future<SocialNoteModel?> fetchUserNote({
    required String clerkUserId,
    DateTime? now,
  });

  Future<SocialNoteModel> upsertNote({
    required String clerkUserId,
    required String username,
    required String displayName,
    required String avatar,
    required String text,
    required String bgColorHex,
    required String textColorHex,
    required NoteAudience audience,
    NoteSong? song,
    DateTime? now,
  });

  Future<void> deleteNote({
    required String clerkUserId,
    String? noteId,
  });

  /// Toggles like for [likerClerkUserId] on [note]. Returns true if now liked.
  Future<bool> toggleLike({
    required SocialNoteModel note,
    required String likerClerkUserId,
    String likerDisplayName = '',
    String likerUsername = '',
    String likerAvatar = '🦊',
  });

  /// Persists the reply in `note_replies` and routes it to the 1:1 chat with the note's author.
  Future<NoteReplyResult> replyToNote({
    required SocialNoteModel note,
    required String replierClerkUserId,
    required String replierDisplayName,
    required String replierUsername,
    required String replierAvatar,
    required String replyText,
    DateTime? now,
  });

  Future<List<NoteLike>> fetchLikes(String noteId);
  Future<List<NoteReply>> fetchReplies(String noteId);
}

/// Supabase-backed Notes repository using Clerk user ids (`clerk_user_id text`).
/// Never uses Supabase Auth UUID identities. Gracefully falls back to an
/// in-memory cache if Supabase is not configured or migrations are pending.
class SupabaseNotesRepository implements NotesRepository {
  SupabaseNotesRepository({
    required SupabaseService supabase,
    required AppDatabase db,
    required NoteChatReplyDispatcher replyDispatcher,
  })  : _supabase = supabase,
        _db = db,
        _replyDispatcher = replyDispatcher;

  final SupabaseService _supabase;
  final AppDatabase _db;
  final NoteChatReplyDispatcher _replyDispatcher;
  final _uuid = const Uuid();

  /// Local session fallback cache (also keeps immediate UI state snappy).
  final Map<String, SocialNoteModel> _cacheByClerkUserId = {};

  @override
  Future<List<SocialNoteModel>> fetchActiveNotes({
    required String viewerClerkUserId,
    Set<String> localContactClerkUserIds = const {},
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    try {
      await _supabase.ensureInitialized();
      final client = _supabase.client;

      final rows = await client
          .from('notes')
          .select(
            '*, profiles!notes_clerk_user_id_fkey(id, username, display_name, avatar_url)',
          )
          .gt('expires_at', clock.toIso8601String())
          .order('created_at', ascending: false)
          .limit(60);

      final rawNotes = (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();

      final noteIds = rawNotes
          .map((r) => r['id'] as String?)
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toList();

      final likesByNote = <String, List<NoteLike>>{};
      final repliesByNote = <String, List<NoteReply>>{};

      if (noteIds.isNotEmpty) {
        try {
          final likeRows = await client
              .from('note_likes')
              .select(
                '*, profiles!note_likes_clerk_user_id_fkey(username, display_name, avatar_url)',
              )
              .inFilter('note_id', noteIds)
              .order('created_at', ascending: false);
          for (final raw in likeRows as List) {
            final like = NoteLike.fromRow(Map<String, dynamic>.from(raw as Map));
            likesByNote.putIfAbsent(like.noteId, () => []).add(like);
          }
        } catch (_) {}

        try {
          final replyRows = await client
              .from('note_replies')
              .select(
                '*, profiles!note_replies_clerk_user_id_fkey(username, display_name, avatar_url)',
              )
              .inFilter('note_id', noteIds)
              .order('created_at', ascending: true);
          for (final raw in replyRows as List) {
            final reply =
                NoteReply.fromRow(Map<String, dynamic>.from(raw as Map));
            repliesByNote.putIfAbsent(reply.noteId, () => []).add(reply);
          }
        } catch (_) {}
      }

      final parsed = rawNotes.map((r) {
        final id = r['id'] as String? ?? '';
        return SocialNoteModel.fromRow(
          r,
          likes: likesByNote[id],
          replies: repliesByNote[id],
        );
      }).toList();

      for (final n in parsed) {
        _cacheByClerkUserId[n.clerkUserId] = n;
      }

      final audienceCtx = await _loadAudienceContext(
        viewerClerkUserId: viewerClerkUserId,
        localContactClerkUserIds: localContactClerkUserIds,
      );
      return NoteFilter.filterVisible(parsed, audienceCtx, now: clock);
    } catch (_) {
      final audienceCtx = NoteAudienceContext(
        viewerClerkUserId: viewerClerkUserId,
        mutualClerkUserIds: localContactClerkUserIds,
      );
      return NoteFilter.filterVisible(
        _cacheByClerkUserId.values,
        audienceCtx,
        now: clock,
      );
    }
  }

  @override
  Future<SocialNoteModel?> fetchUserNote({
    required String clerkUserId,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    try {
      await _supabase.ensureInitialized();
      final row = await _supabase.client
          .from('notes')
          .select(
            '*, profiles!notes_clerk_user_id_fkey(id, username, display_name, avatar_url)',
          )
          .eq('clerk_user_id', clerkUserId)
          .gt('expires_at', clock.toIso8601String())
          .maybeSingle();
      if (row == null) {
        _cacheByClerkUserId.remove(clerkUserId);
        return null;
      }
      final map = Map<String, dynamic>.from(row);
      final noteId = map['id'] as String? ?? clerkUserId;
      final likes = await fetchLikes(noteId);
      final replies = await fetchReplies(noteId);
      final model = SocialNoteModel.fromRow(map, likes: likes, replies: replies);
      if (model.isExpiredAt(clock)) return null;
      _cacheByClerkUserId[clerkUserId] = model;
      return model;
    } catch (_) {
      final cached = _cacheByClerkUserId[clerkUserId];
      if (cached == null || cached.isExpiredAt(clock)) return null;
      return cached;
    }
  }

  @override
  Future<SocialNoteModel> upsertNote({
    required String clerkUserId,
    required String username,
    required String displayName,
    required String avatar,
    required String text,
    required String bgColorHex,
    required String textColorHex,
    required NoteAudience audience,
    NoteSong? song,
    DateTime? now,
  }) async {
    final validationError =
        NoteValidation.validateNoteInput(text: text, song: song);
    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    final created = (now ?? DateTime.now()).toUtc();
    final expires = created.add(NoteValidation.noteTtl);
    final normalizedBg = NoteValidation.normalizeHexColor(bgColorHex);
    final normalizedFg =
        NoteValidation.normalizeHexColor(textColorHex, fallback: '#111827');

    final localCloseFriends = audience == NoteAudience.closeFriends
        ? await _db.contactsDao.getCloseFriendUids(clerkUserId)
        : const <String>[];

    var savedId = _uuid.v4();

    try {
      await _supabase.ensureInitialized();
      final client = _supabase.client;

      // Sync close friends into public.close_friends when posting to Close Friends.
      if (audience == NoteAudience.closeFriends && localCloseFriends.isNotEmpty) {
        try {
          await client.from('close_friends').upsert([
            for (final peerId in localCloseFriends)
              {
                'clerk_user_id': clerkUserId,
                'friend_clerk_user_id': peerId,
              },
          ]);
        } catch (_) {}
      }

      final inserted = await client
          .from('notes')
          .upsert(
            {
              'clerk_user_id': clerkUserId,
              'text': text.trim(),
              'bg_color_hex': normalizedBg,
              'text_color_hex': normalizedFg,
              'song_title': song?.title.trim() ?? '',
              'song_artist': song?.artist.trim() ?? '',
              'song_url': song?.url.trim() ?? '',
              'audience': audience.dbValue,
              'created_at': created.toIso8601String(),
              'expires_at': expires.toIso8601String(),
              'updated_at': created.toIso8601String(),
            },
            onConflict: 'clerk_user_id',
          )
          .select('id')
          .single();
      savedId = (inserted['id'] as String?) ?? savedId;
    } catch (_) {
      // Keep local cache updated even when offline or before migration runs.
    }

    final model = SocialNoteModel(
      id: savedId,
      clerkUserId: clerkUserId,
      username: username,
      displayName: displayName,
      avatar: avatar,
      text: text.trim(),
      bgColorHex: normalizedBg,
      textColorHex: normalizedFg,
      audience: audience,
      closeFriendUids: localCloseFriends,
      createdAt: created,
      expiresAt: expires,
      songTitle: song?.title.trim() ?? '',
      songArtist: song?.artist.trim() ?? '',
      songUrl: song?.url.trim() ?? '',
    );
    _cacheByClerkUserId[clerkUserId] = model;
    return model;
  }

  @override
  Future<void> deleteNote({
    required String clerkUserId,
    String? noteId,
  }) async {
    _cacheByClerkUserId.remove(clerkUserId);
    try {
      await _supabase.ensureInitialized();
      final query = _supabase.client.from('notes').delete();
      if (noteId != null && noteId.isNotEmpty) {
        await query.eq('id', noteId).eq('clerk_user_id', clerkUserId);
      } else {
        await query.eq('clerk_user_id', clerkUserId);
      }
    } catch (_) {}
  }

  @override
  Future<bool> toggleLike({
    required SocialNoteModel note,
    required String likerClerkUserId,
    String likerDisplayName = '',
    String likerUsername = '',
    String likerAvatar = '🦊',
  }) async {
    final alreadyLiked = note.isLikedBy(likerClerkUserId);
    final nextLiked = !alreadyLiked;

    try {
      await _supabase.ensureInitialized();
      if (nextLiked) {
        await _supabase.client.from('note_likes').upsert(
          {
            'note_id': note.id,
            'clerk_user_id': likerClerkUserId,
          },
          onConflict: 'note_id,clerk_user_id',
        );
      } else {
        await _supabase.client
            .from('note_likes')
            .delete()
            .eq('note_id', note.id)
            .eq('clerk_user_id', likerClerkUserId);
      }
    } catch (_) {}

    final cached = _cacheByClerkUserId[note.clerkUserId];
    if (cached != null) {
      final updatedLikes = List<NoteLike>.from(cached.likes);
      if (nextLiked && !updatedLikes.any((l) => l.clerkUserId == likerClerkUserId)) {
        updatedLikes.insert(
          0,
          NoteLike(
            id: '${note.id}_$likerClerkUserId',
            noteId: note.id,
            clerkUserId: likerClerkUserId,
            displayName: likerDisplayName,
            username: likerUsername,
            avatar: likerAvatar,
            createdAt: DateTime.now().toUtc(),
          ),
        );
      } else if (!nextLiked) {
        updatedLikes.removeWhere((l) => l.clerkUserId == likerClerkUserId);
      }
      _cacheByClerkUserId[note.clerkUserId] = cached.copyWith(likes: updatedLikes);
    }

    return nextLiked;
  }

  @override
  Future<NoteReplyResult> replyToNote({
    required SocialNoteModel note,
    required String replierClerkUserId,
    required String replierDisplayName,
    required String replierUsername,
    required String replierAvatar,
    required String replyText,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    if (note.isExpiredAt(clock)) {
      throw StateError('This note has expired.');
    }
    final validationError = NoteValidation.validateReply(replyText);
    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    final cleanReply = replyText.trim();
    var replyId = _uuid.v4();

    // 1. Route reply directly into the 1:1 chat with the note's author.
    final delivery = await _replyDispatcher.sendReplyToDirectChat(
      myClerkUserId: replierClerkUserId,
      myDisplayName: replierDisplayName,
      note: note,
      replyText: cleanReply,
      noteReplyId: replyId,
    );

    // 2. Persist into `public.note_replies` keyed by Clerk user ids.
    try {
      await _supabase.ensureInitialized();
      final inserted = await _supabase.client
          .from('note_replies')
          .insert({
            'note_id': note.id,
            'clerk_user_id': replierClerkUserId,
            'note_author_clerk_user_id': note.clerkUserId,
            'body': cleanReply,
            if (delivery.remoteConversationId != null)
              'conversation_id': delivery.remoteConversationId,
            if (delivery.remoteMessageId != null)
              'message_id': delivery.remoteMessageId,
          })
          .select('id')
          .single();
      replyId = (inserted['id'] as String?) ?? replyId;
    } catch (_) {}

    final reply = NoteReply(
      id: replyId,
      noteId: note.id,
      clerkUserId: replierClerkUserId,
      noteAuthorClerkUserId: note.clerkUserId,
      body: cleanReply,
      displayName: replierDisplayName,
      username: replierUsername,
      avatar: replierAvatar,
      conversationId: delivery.remoteConversationId,
      messageId: delivery.remoteMessageId,
      createdAt: clock,
    );

    final cached = _cacheByClerkUserId[note.clerkUserId];
    if (cached != null) {
      _cacheByClerkUserId[note.clerkUserId] = cached.copyWith(
        replies: [...cached.replies, reply],
      );
    }

    return NoteReplyResult(reply: reply, delivery: delivery);
  }

  @override
  Future<List<NoteLike>> fetchLikes(String noteId) async {
    try {
      await _supabase.ensureInitialized();
      final rows = await _supabase.client
          .from('note_likes')
          .select(
            '*, profiles!note_likes_clerk_user_id_fkey(username, display_name, avatar_url)',
          )
          .eq('note_id', noteId)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((r) => NoteLike.fromRow(Map<String, dynamic>.from(r as Map)))
          .toList();
    } catch (_) {
      final cached = _cacheByClerkUserId.values
          .where((n) => n.id == noteId)
          .firstOrNull;
      return cached?.likes ?? const [];
    }
  }

  @override
  Future<List<NoteReply>> fetchReplies(String noteId) async {
    try {
      await _supabase.ensureInitialized();
      final rows = await _supabase.client
          .from('note_replies')
          .select(
            '*, profiles!note_replies_clerk_user_id_fkey(username, display_name, avatar_url)',
          )
          .eq('note_id', noteId)
          .order('created_at', ascending: true);
      return (rows as List)
          .map((r) => NoteReply.fromRow(Map<String, dynamic>.from(r as Map)))
          .toList();
    } catch (_) {
      final cached = _cacheByClerkUserId.values
          .where((n) => n.id == noteId)
          .firstOrNull;
      return cached?.replies ?? const [];
    }
  }

  Future<NoteAudienceContext> _loadAudienceContext({
    required String viewerClerkUserId,
    required Set<String> localContactClerkUserIds,
  }) async {
    final mutuals = <String>{...localContactClerkUserIds};
    final closeFriendAuthors = <String>{};
    final blocked = <String>{};

    try {
      final client = _supabase.client;

      // Mutuals from `user_mutuals` (bidirectional).
      try {
        final outRows = await client
            .from('user_mutuals')
            .select('peer_clerk_user_id')
            .eq('clerk_user_id', viewerClerkUserId);
        final outSet = (outRows as List)
            .map((r) => (r as Map)['peer_clerk_user_id'] as String)
            .toSet();

        final inRows = await client
            .from('user_mutuals')
            .select('clerk_user_id')
            .eq('peer_clerk_user_id', viewerClerkUserId);
        final inSet = (inRows as List)
            .map((r) => (r as Map)['clerk_user_id'] as String)
            .toSet();
        mutuals.addAll(outSet.intersection(inSet));
      } catch (_) {}

      // Mutual accepted contacts.
      try {
        final friendRows = await client
            .from('contacts')
            .select('peer_id')
            .eq('owner_id', viewerClerkUserId)
            .eq('status', 'friends')
            .eq('is_blocked', false);
        mutuals.addAll(
          (friendRows as List).map((r) => (r as Map)['peer_id'] as String),
        );
      } catch (_) {}

      // Authors who listed viewer as a close friend.
      try {
        final cfRows = await client
            .from('close_friends')
            .select('clerk_user_id')
            .eq('friend_clerk_user_id', viewerClerkUserId);
        closeFriendAuthors.addAll(
          (cfRows as List).map((r) => (r as Map)['clerk_user_id'] as String),
        );
      } catch (_) {}

      // Blocks in either direction.
      try {
        final blkRows = await client
            .from('blocks')
            .select('owner_id, target_id')
            .or('owner_id.eq.$viewerClerkUserId,target_id.eq.$viewerClerkUserId');
        for (final row in blkRows as List) {
          final m = row as Map;
          final owner = m['owner_id'] as String? ?? '';
          final target = m['target_id'] as String? ?? '';
          if (owner == viewerClerkUserId && target.isNotEmpty) {
            blocked.add(target);
          } else if (target == viewerClerkUserId && owner.isNotEmpty) {
            blocked.add(owner);
          }
        }
      } catch (_) {}
    } catch (_) {}

    return NoteAudienceContext(
      viewerClerkUserId: viewerClerkUserId,
      mutualClerkUserIds: mutuals,
      closeFriendAuthorClerkUserIds: closeFriendAuthors,
      blockedClerkUserIds: blocked,
    );
  }
}

/// Deterministic in-memory implementation for unit/widget testing and offline dev.
class InMemoryNotesRepository implements NotesRepository {
  InMemoryNotesRepository({
    required NoteChatReplyDispatcher replyDispatcher,
    Iterable<SocialNoteModel> initialNotes = const [],
    this.mutualsByUser = const {},
    this.closeFriendsByAuthor = const {},
    this.blockedByUser = const {},
    DateTime Function()? clock,
  })  : _replyDispatcher = replyDispatcher,
        _clock = clock ?? DateTime.now {
    for (final note in initialNotes) {
      _notesByClerkUserId[note.clerkUserId] = note;
    }
  }

  final NoteChatReplyDispatcher _replyDispatcher;
  final DateTime Function() _clock;

  /// Map of `clerkUserId -> Set<peerClerkUserId>` who are mutual friends.
  final Map<String, Set<String>> mutualsByUser;

  /// Map of `authorClerkUserId -> Set<friendClerkUserId>` in author's close friends list.
  final Map<String, Set<String>> closeFriendsByAuthor;

  /// Map of `clerkUserId -> Set<blockedClerkUserId>`.
  final Map<String, Set<String>> blockedByUser;

  final Map<String, SocialNoteModel> _notesByClerkUserId = {};
  int _seq = 1;

  NoteAudienceContext _audienceFor(
    String viewerClerkUserId,
    Set<String> localContacts,
  ) {
    final mutuals = <String>{
      ...localContacts,
      ...(mutualsByUser[viewerClerkUserId] ?? const {}),
    };
    final closeAuthors = <String>{};
    closeFriendsByAuthor.forEach((authorId, friends) {
      if (friends.contains(viewerClerkUserId)) {
        closeAuthors.add(authorId);
      }
    });
    final blocked = <String>{
      ...(blockedByUser[viewerClerkUserId] ?? const {}),
    };
    blockedByUser.forEach((ownerId, targets) {
      if (targets.contains(viewerClerkUserId)) {
        blocked.add(ownerId);
      }
    });
    return NoteAudienceContext(
      viewerClerkUserId: viewerClerkUserId,
      mutualClerkUserIds: mutuals,
      closeFriendAuthorClerkUserIds: closeAuthors,
      blockedClerkUserIds: blocked,
    );
  }

  @override
  Future<List<SocialNoteModel>> fetchActiveNotes({
    required String viewerClerkUserId,
    Set<String> localContactClerkUserIds = const {},
    DateTime? now,
  }) async {
    final clock = now ?? _clock();
    final ctx = _audienceFor(viewerClerkUserId, localContactClerkUserIds);
    return NoteFilter.filterVisible(_notesByClerkUserId.values, ctx, now: clock);
  }

  @override
  Future<SocialNoteModel?> fetchUserNote({
    required String clerkUserId,
    DateTime? now,
  }) async {
    final clock = now ?? _clock();
    final note = _notesByClerkUserId[clerkUserId];
    if (note == null || note.isExpiredAt(clock)) return null;
    return note;
  }

  @override
  Future<SocialNoteModel> upsertNote({
    required String clerkUserId,
    required String username,
    required String displayName,
    required String avatar,
    required String text,
    required String bgColorHex,
    required String textColorHex,
    required NoteAudience audience,
    NoteSong? song,
    DateTime? now,
  }) async {
    final err = NoteValidation.validateNoteInput(text: text, song: song);
    if (err != null) throw ArgumentError(err);

    final created = (now ?? _clock()).toUtc();
    final expires = created.add(NoteValidation.noteTtl);
    final note = SocialNoteModel(
      id: 'note_${_seq++}',
      clerkUserId: clerkUserId,
      username: username,
      displayName: displayName,
      avatar: avatar,
      text: text.trim(),
      bgColorHex: NoteValidation.normalizeHexColor(bgColorHex),
      textColorHex:
          NoteValidation.normalizeHexColor(textColorHex, fallback: '#111827'),
      audience: audience,
      closeFriendUids:
          (closeFriendsByAuthor[clerkUserId] ?? const <String>{}).toList(),
      createdAt: created,
      expiresAt: expires,
      songTitle: song?.title.trim() ?? '',
      songArtist: song?.artist.trim() ?? '',
      songUrl: song?.url.trim() ?? '',
    );
    _notesByClerkUserId[clerkUserId] = note;
    return note;
  }

  @override
  Future<void> deleteNote({
    required String clerkUserId,
    String? noteId,
  }) async {
    _notesByClerkUserId.remove(clerkUserId);
  }

  @override
  Future<bool> toggleLike({
    required SocialNoteModel note,
    required String likerClerkUserId,
    String likerDisplayName = '',
    String likerUsername = '',
    String likerAvatar = '🦊',
  }) async {
    final current = _notesByClerkUserId[note.clerkUserId] ?? note;
    final likes = List<NoteLike>.from(current.likes);
    final idx = likes.indexWhere((l) => l.clerkUserId == likerClerkUserId);
    late final bool nowLiked;
    if (idx >= 0) {
      likes.removeAt(idx);
      nowLiked = false;
    } else {
      likes.insert(
        0,
        NoteLike(
          id: 'like_${_seq++}',
          noteId: current.id,
          clerkUserId: likerClerkUserId,
          displayName: likerDisplayName,
          username: likerUsername,
          avatar: likerAvatar,
          createdAt: _clock().toUtc(),
        ),
      );
      nowLiked = true;
    }
    _notesByClerkUserId[current.clerkUserId] = current.copyWith(likes: likes);
    return nowLiked;
  }

  @override
  Future<NoteReplyResult> replyToNote({
    required SocialNoteModel note,
    required String replierClerkUserId,
    required String replierDisplayName,
    required String replierUsername,
    required String replierAvatar,
    required String replyText,
    DateTime? now,
  }) async {
    final clock = (now ?? _clock()).toUtc();
    if (note.isExpiredAt(clock)) {
      throw StateError('This note has expired.');
    }
    final err = NoteValidation.validateReply(replyText);
    if (err != null) throw ArgumentError(err);

    final replyId = 'reply_${_seq++}';
    final delivery = await _replyDispatcher.sendReplyToDirectChat(
      myClerkUserId: replierClerkUserId,
      myDisplayName: replierDisplayName,
      note: note,
      replyText: replyText.trim(),
      noteReplyId: replyId,
    );

    final reply = NoteReply(
      id: replyId,
      noteId: note.id,
      clerkUserId: replierClerkUserId,
      noteAuthorClerkUserId: note.clerkUserId,
      body: replyText.trim(),
      displayName: replierDisplayName,
      username: replierUsername,
      avatar: replierAvatar,
      conversationId: delivery.remoteConversationId,
      messageId: delivery.remoteMessageId,
      createdAt: clock,
    );

    final current = _notesByClerkUserId[note.clerkUserId] ?? note;
    _notesByClerkUserId[current.clerkUserId] = current.copyWith(
      replies: [...current.replies, reply],
    );
    return NoteReplyResult(reply: reply, delivery: delivery);
  }

  @override
  Future<List<NoteLike>> fetchLikes(String noteId) async {
    final note =
        _notesByClerkUserId.values.where((n) => n.id == noteId).firstOrNull;
    return note?.likes ?? const [];
  }

  @override
  Future<List<NoteReply>> fetchReplies(String noteId) async {
    final note =
        _notesByClerkUserId.values.where((n) => n.id == noteId).firstOrNull;
    return note?.replies ?? const [];
  }
}

// ── Riverpod Providers ─────────────────────────────────────────────────────

final noteChatReplyDispatcherProvider = Provider<NoteChatReplyDispatcher>((ref) {
  return DefaultNoteChatReplyDispatcher(
    db: ref.watch(appDatabaseProvider),
    supabaseChat: ref.watch(supabaseChatServiceProvider),
    chatService: ref.watch(chatServiceProvider),
  );
});

final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  return SupabaseNotesRepository(
    supabase: ref.watch(supabaseServiceProvider),
    db: ref.watch(appDatabaseProvider),
    replyDispatcher: ref.watch(noteChatReplyDispatcherProvider),
  );
});

/// Increment to trigger reactive reload of [NotesTray] and [ProfileNoteAvatar].
final notesRefreshTriggerProvider = StateProvider<int>((_) => 0);

/// Opens the 1:1 chat with a note author/replier (overridable in widget tests).
final openDirectChatProvider =
    Provider<OpenDirectChatCallback>((_) => _defaultOpenDirectChat);
