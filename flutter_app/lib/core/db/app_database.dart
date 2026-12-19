import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../backup/backup_service.dart';

part 'app_database.g.dart';

// ─────────────────────────── TABLES ───────────────────────────

/// Stored local user accounts for instant Multi-Account Switching.
class LocalAccounts extends Table {
  TextColumn get uid => text()();
  TextColumn get email => text()();
  TextColumn get username => text()();
  TextColumn get displayName => text()();
  TextColumn get avatar => text().withDefault(const Constant('🦊'))();
  TextColumn get publicKey => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastUsedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {uid};
}

/// Cached contacts, public keys, private nicknames, streaks, and Close Friends flag.
class Contacts extends Table {
  TextColumn get ownerUid => text()();
  TextColumn get peerUid => text()();
  TextColumn get username => text()();
  TextColumn get displayName => text()();
  TextColumn get privateNickname => text().nullable()();
  TextColumn get avatar => text().withDefault(const Constant('🦊'))();
  TextColumn get mood => text().withDefault(const Constant(''))();
  TextColumn get bio => text().withDefault(const Constant(''))();
  TextColumn get identityKey => text()();
  TextColumn get profileJson => text().withDefault(const Constant('{}'))();
  BoolColumn get isCloseFriend => boolean().withDefault(const Constant(false))();
  BoolColumn get isBlocked => boolean().withDefault(const Constant(false))();
  IntColumn get streakCount => integer().withDefault(const Constant(0))();
  TextColumn get lastStreakDay => text().nullable()(); // YYYY-MM-DD UTC
  DateTimeColumn get cachedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {ownerUid, peerUid};
}

/// Chat threads (1-on-1 direct, group, or community channel).
class Conversations extends Table {
  TextColumn get id => text()(); // direct: peerUid, group: grp_<gid>, community: com_<cid>_<chid>
  TextColumn get ownerUid => text()();
  TextColumn get kind => text().withDefault(const Constant('direct'))(); // direct | group | community
  TextColumn get title => text()();
  TextColumn get avatar => text().withDefault(const Constant('💬'))();
  TextColumn get lastMessagePreview => text().withDefault(const Constant(''))();
  DateTimeColumn get lastMessageAt => dateTime().nullable()();
  IntColumn get unreadCount => integer().withDefault(const Constant(0))();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  BoolColumn get isMuted => boolean().withDefault(const Constant(false))();
  TextColumn get pinnedMessageId => text().nullable()();
  TextColumn get metadataJson => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {ownerUid, id};
}

/// Local-first messages table (supports text, voice, circular video, files, location, ephemeral views).
class Messages extends Table {
  TextColumn get id => text()();
  TextColumn get ownerUid => text()();
  TextColumn get conversationId => text()();
  TextColumn get senderUid => text()();
  TextColumn get senderName => text().withDefault(const Constant(''))();
  TextColumn get type => text().withDefault(const Constant('text'))();
  // Types: text, voice, video_note, image, video, file, location, sticker, gif, system
  TextColumn get body => text()();
  TextColumn get localFilePath => text().nullable()();
  TextColumn get fileName => text().nullable()();
  IntColumn get fileSizeBytes => integer().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get metadataJson => text().withDefault(const Constant('{}'))();
  TextColumn get replyToId => text().nullable()();
  TextColumn get mentionsJson => text().withDefault(const Constant('[]'))();
  BoolColumn get isStarred => boolean().withDefault(const Constant(false))();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  IntColumn get maxViews => integer().withDefault(const Constant(0))(); // 0=unlimited, 1=view once, 2=view twice
  IntColumn get viewCount => integer().withDefault(const Constant(0))();
  TextColumn get deliveryStatus => text().withDefault(const Constant('sent'))(); // pending | sent | delivered | read
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {ownerUid, id};
}

/// Scheduled outbound messages processed locally & on app resume.
class ScheduledMessages extends Table {
  TextColumn get id => text()();
  TextColumn get ownerUid => text()();
  TextColumn get conversationId => text()();
  TextColumn get recipientUid => text()();
  TextColumn get type => text().withDefault(const Constant('text'))();
  TextColumn get body => text()();
  TextColumn get localFilePath => text().nullable()();
  DateTimeColumn get scheduledFor => dateTime()();
  TextColumn get status => text().withDefault(const Constant('queued'))(); // queued | sent | failed

  @override
  Set<Column> get primaryKey => {id};
}

/// 24-hour Status / Stories cached locally.
class LocalStories extends Table {
  TextColumn get id => text()();
  TextColumn get authorUid => text()();
  TextColumn get authorName => text()();
  TextColumn get authorAvatar => text()();
  TextColumn get mediaType => text()(); // text | image | video
  TextColumn get textContent => text().withDefault(const Constant(''))();
  TextColumn get bgColorHex => text().withDefault(const Constant('#5B4BDB'))();
  TextColumn get localMediaPath => text().nullable()();
  TextColumn get audience => text().withDefault(const Constant('all'))(); // all | close
  BoolColumn get likedByMe => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get expiresAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Customizable 24h Notes (colors, mood, music tag).
class LocalNotes extends Table {
  TextColumn get authorUid => text()();
  TextColumn get authorName => text()();
  TextColumn get authorAvatar => text()();
  TextColumn get content => text()();
  TextColumn get moodEmoji => text().withDefault(const Constant('✨'))();
  TextColumn get musicTitle => text().withDefault(const Constant(''))();
  TextColumn get musicUrl => text().withDefault(const Constant(''))();
  TextColumn get cardColorHex => text().withDefault(const Constant('#5B4BDB'))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {authorUid};
}

/// Custom user-created Stickers stored on device.
class CustomStickers extends Table {
  TextColumn get id => text()();
  TextColumn get ownerUid => text()();
  TextColumn get filePath => text()();
  TextColumn get emojiTag => text().withDefault(const Constant('😀'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Key-value local settings store (theme, language, AI keys, notification flags, quota counters).
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

// ─────────────────────────── DATABASE ───────────────────────────

@DriftDatabase(
  tables: [
    LocalAccounts,
    Contacts,
    Conversations,
    Messages,
    ScheduledMessages,
    LocalStories,
    LocalNotes,
    CustomStickers,
    AppSettings,
  ],
  daos: [
    AccountsDao,
    ContactsDao,
    ChatsDao,
    MessagesDao,
    SocialDao,
    SettingsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_messages_conv_time ON messages (owner_uid, conversation_id, created_at DESC);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_messages_starred ON messages (owner_uid, is_starred);',
          );
        },
      );
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    // A restored backup is staged next to the live file and swapped in here,
    // before the database is opened. Nothing else may open it first.
    await BackupService.applyPendingRestore();
    final file = File(p.join(dir.path, 'chat_pro_v41.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

// ─────────────────────────── DAOs ───────────────────────────

@DriftAccessor(tables: [LocalAccounts])
class AccountsDao extends DatabaseAccessor<AppDatabase> with _$AccountsDaoMixin {
  AccountsDao(super.db);

  Stream<List<LocalAccount>> watchAllAccounts() =>
      (select(localAccounts)..orderBy([(t) => OrderingTerm.desc(t.lastUsedAt)])).watch();

  Future<LocalAccount?> getActiveAccount() =>
      (select(localAccounts)..where((t) => t.isActive.equals(true))).getSingleOrNull();

  Future<void> upsertAndActivate(LocalAccountsCompanion account) async {
    await transaction(() async {
      await (update(localAccounts)).write(const LocalAccountsCompanion(isActive: Value(false)));
      await into(localAccounts).insertOnConflictUpdate(
        account.copyWith(isActive: const Value(true), lastUsedAt: Value(DateTime.now())),
      );
    });
  }

  /// Replaces the stored avatar value for one account without touching which
  /// account is active. Used when a photo is uploaded or when the profile row
  /// turns out to hold a newer one.
  Future<void> setAvatar(String uid, String avatar) =>
      (update(localAccounts)..where((t) => t.uid.equals(uid)))
          .write(LocalAccountsCompanion(avatar: Value(avatar)));

  Future<void> switchAccount(String uid) async {
    await transaction(() async {
      await (update(localAccounts)).write(const LocalAccountsCompanion(isActive: Value(false)));
      await (update(localAccounts)..where((t) => t.uid.equals(uid))).write(
        LocalAccountsCompanion(isActive: const Value(true), lastUsedAt: Value(DateTime.now())),
      );
    });
  }

  Future<void> removeAccount(String uid) =>
      (delete(localAccounts)..where((t) => t.uid.equals(uid))).go();
}

@DriftAccessor(tables: [Contacts])
class ContactsDao extends DatabaseAccessor<AppDatabase> with _$ContactsDaoMixin {
  ContactsDao(super.db);

  Stream<List<Contact>> watchContacts(String ownerUid) => (select(contacts)
        ..where((t) => t.ownerUid.equals(ownerUid))
        ..orderBy([(t) => OrderingTerm.asc(t.displayName)]))
      .watch();

  Future<Contact?> getContact(String ownerUid, String peerUid) => (select(contacts)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.peerUid.equals(peerUid)))
      .getSingleOrNull();

  Future<void> upsertContact(ContactsCompanion entry) =>
      into(contacts).insertOnConflictUpdate(entry);

  Future<void> setNickname(String ownerUid, String peerUid, String? nickname) =>
      (update(contacts)..where((t) => t.ownerUid.equals(ownerUid) & t.peerUid.equals(peerUid)))
          .write(ContactsCompanion(privateNickname: Value(nickname?.trim().isEmpty == true ? null : nickname?.trim())));

  Future<void> setCloseFriend(String ownerUid, String peerUid, bool value) =>
      (update(contacts)..where((t) => t.ownerUid.equals(ownerUid) & t.peerUid.equals(peerUid)))
          .write(ContactsCompanion(isCloseFriend: Value(value)));

  Future<void> setBlocked(String ownerUid, String peerUid, bool value) =>
      (update(contacts)..where((t) => t.ownerUid.equals(ownerUid) & t.peerUid.equals(peerUid)))
          .write(ContactsCompanion(isBlocked: Value(value)));

  Future<List<String>> getCloseFriendUids(String ownerUid) async {
    final rows = await (select(contacts)
          ..where((t) => t.ownerUid.equals(ownerUid) & t.isCloseFriend.equals(true)))
        .get();
    return rows.map((r) => r.peerUid).toList();
  }

  /// Updates chat streak when a message is sent or received on a given UTC day.
  Future<int> recordDailyActivity(String ownerUid, String peerUid, DateTime timestamp) async {
    final c = await getContact(ownerUid, peerUid);
    if (c == null) return 0;
    final dayStr = timestamp.toUtc().toIso8601String().substring(0, 10);
    if (c.lastStreakDay == dayStr) return c.streakCount;

    final yesterday = timestamp.toUtc().subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
    final newCount = (c.lastStreakDay == yesterday) ? c.streakCount + 1 : 1;

    await (update(contacts)..where((t) => t.ownerUid.equals(ownerUid) & t.peerUid.equals(peerUid)))
        .write(ContactsCompanion(
      streakCount: Value(newCount),
      lastStreakDay: Value(dayStr),
    ));
    return newCount;
  }
}

@DriftAccessor(tables: [Conversations])
class ChatsDao extends DatabaseAccessor<AppDatabase> with _$ChatsDaoMixin {
  ChatsDao(super.db);

  Stream<List<Conversation>> watchConversations(String ownerUid, {bool includeLocked = false}) {
    final q = select(conversations)..where((t) => t.ownerUid.equals(ownerUid));
    if (!includeLocked) {
      q.where((t) => t.isLocked.equals(false));
    }
    q.orderBy([
      (t) => OrderingTerm.desc(t.isPinned),
      (t) => OrderingTerm.desc(t.lastMessageAt),
    ]);
    return q.watch();
  }

  Stream<List<Conversation>> watchLockedConversations(String ownerUid) => (select(conversations)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.isLocked.equals(true))
        ..orderBy([(t) => OrderingTerm.desc(t.lastMessageAt)]))
      .watch();

  Future<Conversation?> getConversation(String ownerUid, String id) => (select(conversations)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
      .getSingleOrNull();

  Future<void> upsertConversation(ConversationsCompanion entry) =>
      into(conversations).insertOnConflictUpdate(entry);

  Future<void> togglePinChat(String ownerUid, String id, bool pinned) =>
      (update(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(ConversationsCompanion(isPinned: Value(pinned)));

  Future<void> toggleLockChat(String ownerUid, String id, bool locked) =>
      (update(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(ConversationsCompanion(isLocked: Value(locked)));

  Future<void> setPinnedMessage(String ownerUid, String id, String? messageId) =>
      (update(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(ConversationsCompanion(pinnedMessageId: Value(messageId)));

  Future<void> clearUnread(String ownerUid, String id) =>
      (update(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(const ConversationsCompanion(unreadCount: Value(0)));

  /// Puts the conversation back in the unread state without touching its
  /// messages: the row shows one unread until it is opened again.
  Future<void> markUnread(String ownerUid, String id) =>
      (update(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(const ConversationsCompanion(unreadCount: Value(1)));

  Future<void> deleteConversation(String ownerUid, String id) =>
      (delete(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id))).go();
}

@DriftAccessor(tables: [Messages, ScheduledMessages])
class MessagesDao extends DatabaseAccessor<AppDatabase> with _$MessagesDaoMixin {
  MessagesDao(super.db);

  /// How many messages this device holds. The first-run restore offer asks
  /// once, and only when there is nothing here yet.
  Future<int> countAll() async {
    final count = messages.id.count();
    final query = selectOnly(messages)..addColumns([count]);
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  Stream<List<Message>> watchMessages(String ownerUid, String conversationId) => (select(messages)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.conversationId.equals(conversationId))
        ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
      .watch();

  Stream<List<Message>> watchStarredMessages(String ownerUid) => (select(messages)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.isStarred.equals(true))
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
      .watch();

  Future<List<Message>> searchInChat(String ownerUid, String conversationId, String query) {
    final pattern = '%${query.trim()}%';
    return (select(messages)
          ..where((t) =>
              t.ownerUid.equals(ownerUid) &
              t.conversationId.equals(conversationId) &
              t.body.like(pattern))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  Future<void> insertMessage(MessagesCompanion msg) =>
      into(messages).insertOnConflictUpdate(msg);

  Future<void> insertBatch(List<MessagesCompanion> list) =>
      batch((b) => b.insertAllOnConflictUpdate(messages, list));

  Future<void> toggleStar(String ownerUid, String messageId, bool starred) =>
      (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .write(MessagesCompanion(isStarred: Value(starred)));

  Future<void> togglePinMessage(String ownerUid, String messageId, bool pinned) =>
      (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .write(MessagesCompanion(isPinned: Value(pinned)));

  Future<Message?> getMessage(String ownerUid, String messageId) =>
      (select(messages)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .getSingleOrNull();

  Future<void> incrementEphemeralView(String ownerUid, String messageId) async {
    final m = await (select(messages)
          ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
        .getSingleOrNull();
    if (m == null || m.maxViews == 0) return;
    final next = m.viewCount + 1;
    await (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
        .write(MessagesCompanion(
      viewCount: Value(next),
      localFilePath: next >= m.maxViews ? const Value(null) : Value(m.localFilePath),
      // Drop the remote URL with the file, or the media stays reachable.
      metadataJson: next >= m.maxViews ? const Value('{}') : Value(m.metadataJson),
      body: next >= m.maxViews ? const Value('🔥 Ephemeral media expired') : Value(m.body),
    ));
  }

  /// Moves a message through the delivery lifecycle (pending | sent |
  /// delivered | read | failed) without touching its body or timestamps.
  Future<void> setDeliveryStatus(String ownerUid, String messageId, String status) =>
      (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .write(MessagesCompanion(deliveryStatus: Value(status)));

  /// Records (or clears) the on-device copy of an attachment. Used when a send
  /// or upload fails and the local file must not be presented as delivered.
  Future<void> setLocalPath(String ownerUid, String messageId, String? path) =>
      (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .write(MessagesCompanion(localFilePath: Value(path)));

  /// Turns a message into its tombstone: the content, the file and the sealed
  /// attachment all go, the row stays so the thread keeps its shape.
  Future<void> markDeleted(String ownerUid, String messageId) =>
      (update(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId)))
          .write(const MessagesCompanion(
            type: Value('deleted'),
            body: Value(''),
            localFilePath: Value(null),
            fileName: Value(null),
            fileSizeBytes: Value(null),
            durationMs: Value(null),
            metadataJson: Value('{}'),
            maxViews: Value(0),
            viewCount: Value(0),
          ));

  Future<void> deleteMessage(String ownerUid, String messageId) =>
      (delete(messages)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(messageId))).go();

  Future<void> clearChatHistory(String ownerUid, String conversationId) => (delete(messages)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.conversationId.equals(conversationId)))
      .go();

  // Scheduled messages
  Stream<List<ScheduledMessage>> watchScheduled(String ownerUid) => (select(scheduledMessages)
        ..where((t) => t.ownerUid.equals(ownerUid) & t.status.equals('queued'))
        ..orderBy([(t) => OrderingTerm.asc(t.scheduledFor)]))
      .watch();

  Future<void> enqueueScheduled(ScheduledMessagesCompanion item) =>
      into(scheduledMessages).insertOnConflictUpdate(item);

  Future<List<ScheduledMessage>> getDueScheduled(String ownerUid) => (select(scheduledMessages)
        ..where((t) =>
            t.ownerUid.equals(ownerUid) &
            t.status.equals('queued') &
            t.scheduledFor.isSmallerOrEqualValue(DateTime.now())))
      .get();

  Future<void> markScheduledStatus(String id, String status) =>
      (update(scheduledMessages)..where((t) => t.id.equals(id)))
          .write(ScheduledMessagesCompanion(status: Value(status)));
}

@DriftAccessor(tables: [LocalStories, LocalNotes, CustomStickers])
class SocialDao extends DatabaseAccessor<AppDatabase> with _$SocialDaoMixin {
  SocialDao(super.db);

  Stream<List<LocalStory>> watchActiveStories() {
    final now = DateTime.now();
    return (select(localStories)
          ..where((t) => t.expiresAt.isBiggerThanValue(now))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  Future<void> upsertStory(LocalStoriesCompanion story) =>
      into(localStories).insertOnConflictUpdate(story);

  Future<void> toggleStoryLike(String id, bool liked) =>
      (update(localStories)..where((t) => t.id.equals(id)))
          .write(LocalStoriesCompanion(likedByMe: Value(liked)));

  Future<void> purgeExpiredStories() =>
      (delete(localStories)..where((t) => t.expiresAt.isSmallerOrEqualValue(DateTime.now()))).go();

  Stream<List<LocalNote>> watchNotes() =>
      (select(localNotes)..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])).watch();

  Future<void> upsertNote(LocalNotesCompanion note) =>
      into(localNotes).insertOnConflictUpdate(note);

  Stream<List<CustomSticker>> watchStickers(String ownerUid) => (select(customStickers)
        ..where((t) => t.ownerUid.equals(ownerUid))
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
      .watch();

  Future<void> addSticker(CustomStickersCompanion sticker) =>
      into(customStickers).insertOnConflictUpdate(sticker);

  Future<void> deleteSticker(String id) =>
      (delete(customStickers)..where((t) => t.id.equals(id))).go();
}

@DriftAccessor(tables: [AppSettings])
class SettingsDao extends DatabaseAccessor<AppDatabase> with _$SettingsDaoMixin {
  SettingsDao(super.db);

  Future<String?> getString(String key) async {
    final row = await (select(appSettings)..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setString(String key, String value) =>
      into(appSettings).insertOnConflictUpdate(AppSettingsCompanion(key: Value(key), value: Value(value)));

  Future<void> remove(String key) =>
      (delete(appSettings)..where((t) => t.key.equals(key))).go();

  /// Every entry whose key starts with [prefix], as a map.
  ///
  /// The per-user stores namespace their keys (`appearance.<uid>.font`), so one
  /// read restores all of a user's choices instead of one query per key.
  Future<Map<String, String>> entriesWithPrefix(String prefix) async {
    final rows = await (select(appSettings)
          ..where((t) => t.key.like('$prefix%')))
        .get();
    return {for (final row in rows) row.key: row.value};
  }
}

/// Whether this device sends read receipts. On unless the user turned it off.
const String readReceiptsKey = 'read_receipts';

/// Reads the stored flag. A missing or unreadable value means on: the app
/// behaves the way it always did until someone chooses otherwise.
bool readReceiptsEnabled(String? stored) => stored != 'false';

/// Last known answer from the server for the two profile privacy switches.
/// The switches show this while offline; the profile row is the truth, and
/// the database is what enforces them.
const String showLastSeenKey = 'privacy_show_last_seen';
const String showProfilePhotoKey = 'privacy_show_profile_photo';

/// Same rule as [readReceiptsEnabled]: visible unless the row says otherwise.
bool privacyFlagEnabled(String? stored) => stored != 'false';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
