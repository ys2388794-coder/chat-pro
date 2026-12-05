/// How the local database is opened, and the rules that keep a failed
/// migration from costing someone their history.
///
/// The database file on disk is the only copy of a one-to-one conversation
/// once the server stops storing messages, so the opening sequence is written
/// to fail in the safe direction:
///
///  * the plaintext file is never modified until a complete encrypted copy
///    exists beside it;
///  * a half-written encrypted file is deleted rather than left to be opened;
///  * if the key is missing, the existing plaintext file is opened as it is
///    instead of being replaced by an empty database;
///  * if an encrypted file exists and cannot be opened, that is an error the
///    app has to show, not a reason to start over with a blank database.
library;

/// What is on disk and whether a key is available.
class LocalDbState {
  const LocalDbState({
    required this.plaintextExists,
    required this.encryptedExists,
    required this.keyAvailable,
  });

  final bool plaintextExists;
  final bool encryptedExists;
  final bool keyAvailable;
}

/// The way the database should be opened.
enum LocalDbOpenMode {
  /// Nothing on disk yet: create a new encrypted database.
  createEncrypted,

  /// An encrypted database exists and the key is available.
  openEncrypted,

  /// A plaintext database exists and a key is available: copy it into an
  /// encrypted file, then open that.
  migratePlaintext,

  /// A plaintext database exists but no key is available: open it as it is.
  /// The app is not encrypted at rest in this state, and says so.
  openPlaintextFallback,
}

/// A condition the app cannot recover from on its own.
class LocalDbUnavailable implements Exception {
  const LocalDbUnavailable(this.reason, {this.detail});

  final String reason;
  final String? detail;

  @override
  String toString() =>
      'LocalDbUnavailable($reason${detail == null ? '' : ': $detail'})';
}

class LocalDbPlan {
  const LocalDbPlan._();

  /// Chooses the opening mode. Throws when the only correct answer is to stop
  /// and show the problem: an encrypted database with no key to open it.
  static LocalDbOpenMode decide(LocalDbState state) {
    if (state.encryptedExists) {
      if (!state.keyAvailable) {
        throw const LocalDbUnavailable(
          'key-missing',
          detail: 'An encrypted database exists but its key is unavailable.',
        );
      }
      return LocalDbOpenMode.openEncrypted;
    }
    if (state.plaintextExists) {
      return state.keyAvailable
          ? LocalDbOpenMode.migratePlaintext
          : LocalDbOpenMode.openPlaintextFallback;
    }
    if (!state.keyAvailable) {
      throw const LocalDbUnavailable(
        'key-missing',
        detail: 'Cannot create an encrypted database without a key.',
      );
    }
    return LocalDbOpenMode.createEncrypted;
  }

  /// True when the chosen mode needs the database engine to understand a key.
  static bool needsCipher(LocalDbOpenMode mode) =>
      mode != LocalDbOpenMode.openPlaintextFallback;
}

/// File operations the migrator needs, so the ordering can be tested without
/// touching a real database.
abstract class LocalDbFiles {
  Future<bool> exists(String path);
  Future<void> deleteIfExists(String path);
  Future<void> rename(String from, String to);
}

/// Copies a plaintext database into an encrypted one.
abstract class LocalDbCipher {
  /// Creates [encryptedPath] as an encrypted copy of [plaintextPath]. Throws on
  /// any failure; a partially written file is the migrator's problem to remove.
  Future<void> copyEncrypted({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  });
}

class LocalDbMigrator {
  const LocalDbMigrator({required this.files, required this.cipher});

  final LocalDbFiles files;
  final LocalDbCipher cipher;

  static const String backupSuffix = '.plaintext.bak';

  /// Produces an encrypted copy and only then sets the plaintext file aside.
  ///
  /// If [LocalDbCipher.copyEncrypted] throws, the partial encrypted file is
  /// deleted and the plaintext database is left exactly where it was, so the
  /// next launch can simply open it again.
  Future<void> migrate({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  }) async {
    // A file left behind by an earlier failed attempt must not be opened as if
    // it were a finished database.
    await files.deleteIfExists(encryptedPath);
    try {
      await cipher.copyEncrypted(
        plaintextPath: plaintextPath,
        encryptedPath: encryptedPath,
        key: key,
      );
    } catch (error) {
      await files.deleteIfExists(encryptedPath);
      throw LocalDbUnavailable('migration-failed', detail: '$error');
    }
    // Only now, with a complete encrypted copy on disk, move the plaintext file
    // aside. It is kept rather than deleted so a failed launch can still fall
    // back to it.
    if (await files.exists(plaintextPath)) {
      await files.rename(plaintextPath, '$plaintextPath$backupSuffix');
    }
  }
}
