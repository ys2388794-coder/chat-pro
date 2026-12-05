import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'android_sqlcipher.dart';
import 'local_db_cipher.dart';
import 'local_db_key_store.dart';
import 'local_db_security.dart';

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
  /// Deprecated and never written: mute state lives in [mutedUntil] only, so
  /// there is one source of truth and a chat cannot be muted in one field
  /// while it rings in the other.
  BoolColumn get isMuted => boolean().withDefault(const Constant(false))();

  /// When the mute ends, in the same shape as the server's
  /// conversation_members.muted_until (timestamptz, nullable).
  /// Null means not muted.
  DateTimeColumn get mutedUntil => dateTime().nullable()();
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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          // v2 adds a nullable column, so an existing database keeps every row
          // and gains an empty mute state rather than being recreated.
          if (from < 2) {
            await m.addColumn(conversations, conversations.mutedUntil);
          }
        },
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

/// What the opening sequence found, for anything that needs to tell the user.
///
/// Set while the database is being opened and read afterwards, so a screen can
/// say plainly whether the database on this device is encrypted or was left in
/// its old plaintext form.
class LocalDbRuntime {
  LocalDbRuntime._();

  static LocalDbUnavailable? lastFailure;
  static bool _plaintextFallback = false;

  /// True when the database on disk is the original plaintext file, because no
  /// key was available to encrypt it.
  static bool get isPlaintextFallback => _plaintextFallback;

  static void _note(LocalDbOpenMode mode) {
    _plaintextFallback = mode == LocalDbOpenMode.openPlaintextFallback;
    lastFailure = null;
  }
}

/// File names, kept in one place so the opening sequence and the tests agree.
const String kLocalDbPlaintextName = 'chat_pro_v41.sqlite';
const String kLocalDbEncryptedName = 'chat_pro_v41_enc.sqlite';

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    useSqlCipherOnAndroid();
    final dir = await getApplicationDocumentsDirectory();
    final plaintext = File(p.join(dir.path, kLocalDbPlaintextName));
    final encrypted = File(p.join(dir.path, kLocalDbEncryptedName));
    final keyStore = LocalDbKeyStore();

    final plaintextExists = await plaintext.exists();
    final encryptedExists = await encrypted.exists();

    // A new install has no history to protect, so the key is created here. An
    // existing install only reads its key: a missing key is a fault to show,
    // never a reason to hand back an empty database.
    final String? key = (plaintextExists || encryptedExists)
        ? await keyStore.read()
        : await keyStore.ensure();

    final LocalDbOpenMode mode;
    try {
      mode = LocalDbPlan.decide(LocalDbState(
        plaintextExists: plaintextExists,
        encryptedExists: encryptedExists,
        keyAvailable: key != null,
      ));
    } on LocalDbUnavailable catch (error) {
      LocalDbRuntime.lastFailure = error;
      rethrow;
    }
    LocalDbRuntime._note(mode);

    if (mode == LocalDbOpenMode.migratePlaintext) {
      try {
        await const LocalDbMigrator(
          files: FileSystemLocalDbFiles(),
          cipher: SqlCipherLocalDbCipher(),
        ).migrate(
          plaintextPath: plaintext.path,
          encryptedPath: encrypted.path,
          key: key!,
        );
      } on LocalDbUnavailable catch (error) {
        // The plaintext file is still where it was, so the next launch opens
        // it and tries again rather than losing anything.
        LocalDbRuntime.lastFailure = error;
        rethrow;
      }
    }

    if (mode == LocalDbOpenMode.openPlaintextFallback) {
      return NativeDatabase.createInBackground(
        plaintext,
        isolateSetup: useSqlCipherOnAndroid,
      );
    }

    return NativeDatabase.createInBackground(
      encrypted,
      isolateSetup: useSqlCipherOnAndroid,
      setup: (db) {
        // PRAGMA key fails silently on plain SQLite, which would leave the file
        // unencrypted. Refuse to continue unless SQLCipher is the engine.
        if (db.select('PRAGMA cipher_version;').isEmpty) {
          throw const LocalDbUnavailable('no-sqlcipher');
        }
        db.execute('PRAGMA key = "$key";');
        db.execute('PRAGMA cipher_memory_security = ON;');
        // Reading the schema proves the key matches before drift touches a
        // single row. A wrong key fails here instead of surfacing as an empty
        // chat list.
        try {
          db.select('SELECT count(*) FROM sqlite_master;');
        } on SqliteException catch (error) {
          throw LocalDbUnavailable('wrong-key', detail: error.message);
        }
      },
    );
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

@DriftAccessor(tables: [Conversations, Messages, ScheduledMessages])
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

  Future<void> deleteConversation(String ownerUid, String id) =>
      (delete(conversations)..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id))).go();

  /// Removes one conversation and everything the device holds for it.
  ///
  /// History lives on this device now, so this is a real deletion, not a cache
  /// clear: messages, queued sends and the conversation row go together in one
  /// transaction, so a failure cannot leave messages behind with no
  /// conversation to reach them, and a success cannot leave orphans either.
  /// Returns the number of messages removed.
  Future<int> deleteConversationWithHistory(String ownerUid, String id) {
    return transaction(() async {
      final removed = await (delete(messages)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.conversationId.equals(id)))
          .go();
      await (delete(scheduledMessages)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.conversationId.equals(id)))
          .go();
      await (delete(conversations)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .go();
      return removed;
    });
  }

  /// Mutes a conversation until [until]. Mute state is one column, so this
  /// cannot disagree with itself: a chat is muted exactly while that timestamp
  /// is in the future.
  Future<void> muteConversation(String ownerUid, String id, DateTime until) =>
      (update(conversations)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(ConversationsCompanion(mutedUntil: Value(until)));

  /// Clears the mute.
  Future<void> unmuteConversation(String ownerUid, String id) =>
      (update(conversations)
            ..where((t) => t.ownerUid.equals(ownerUid) & t.id.equals(id)))
          .write(const ConversationsCompanion(mutedUntil: Value(null)));

  /// Every conversation this account currently has muted, as id -> end time.
  /// One query, so a screen can rebuild its mute state on launch instead of
  /// guessing or keeping a copy in memory.
  Future<Map<String, DateTime>> mutedConversations(String ownerUid) async {
    final now = DateTime.now();
    final rows = await (select(conversations)
          ..where((t) =>
              t.ownerUid.equals(ownerUid) & t.mutedUntil.isBiggerThanValue(now)))
        .get();
    return {for (final row in rows) row.id: row.mutedUntil!};
  }

  /// Removes every conversation and every message this account holds on this
  /// device, in one transaction. This is the wipe path: after it returns there
  /// is no local history left to read, whatever the server still has.
  Future<int> wipeAccountHistory(String ownerUid) {
    return transaction(() async {
      final removed = await (delete(messages)
            ..where((t) => t.ownerUid.equals(ownerUid)))
          .go();
      await (delete(scheduledMessages)..where((t) => t.ownerUid.equals(ownerUid))).go();
      await (delete(conversations)..where((t) => t.ownerUid.equals(ownerUid))).go();
      return removed;
    });
  }
}

@DriftAccessor(tables: [Messages, ScheduledMessages])
class MessagesDao extends DatabaseAccessor<AppDatabase> with _$MessagesDaoMixin {
  MessagesDao(super.db);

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
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
