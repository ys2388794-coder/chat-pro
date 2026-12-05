import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Holds the database key.
///
/// The key lives in the platform keystore and nowhere else: not in
/// preferences, not in the database file, not on the server. If it is gone,
/// the encrypted database beside it cannot be opened, which is why the opening
/// sequence treats a missing key as an error rather than a fresh start.
class LocalDbKeyStore {
  LocalDbKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String storageKey = 'local_db_key_v1';

  final FlutterSecureStorage _storage;

  /// The stored key in the form SQLCipher expects: `x'<hex>'`, i.e. a 32-byte
  /// raw key rather than a passphrase to be run through the key derivation.
  Future<String?> read() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  /// Returns the key, creating one on first run.
  Future<String> ensure() async {
    final existing = await read();
    if (existing != null) return existing;
    final fresh = generateKey();
    await _storage.write(key: storageKey, value: fresh);
    return fresh;
  }

  /// 32 random bytes, hex encoded, as a SQLCipher raw key.
  static String generateKey([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return "x'$hex'";
  }
}
