import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'local_db_security.dart';

/// Real filesystem operations for the migrator.
class FileSystemLocalDbFiles implements LocalDbFiles {
  const FileSystemLocalDbFiles();

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<void> deleteIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    await File(from).rename(to);
  }
}

/// Copies a plaintext database into an encrypted one using SQLCipher's
/// `sqlcipher_export`, which carries the schema and every row across in one
/// statement and cannot leave a half-copied database that looks finished.
class SqlCipherLocalDbCipher implements LocalDbCipher {
  const SqlCipherLocalDbCipher();

  @override
  Future<void> copyEncrypted({
    required String plaintextPath,
    required String encryptedPath,
    required String key,
  }) async {
    final source = sqlite3.open(plaintextPath, mode: OpenMode.readOnly);
    try {
      source.execute("ATTACH DATABASE ? AS encrypted KEY ?", [
        encryptedPath,
        key,
      ]);
      try {
        source.select("SELECT sqlcipher_export('encrypted')");
      } finally {
        source.execute('DETACH DATABASE encrypted');
      }
    } finally {
      source.dispose();
    }
  }
}
