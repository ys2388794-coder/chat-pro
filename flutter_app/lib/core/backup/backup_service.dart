import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/app_database.dart';
import 'backup_crypto.dart';
import 'backup_format.dart';
import 'drive_appdata_client.dart';

/// Where the restore lands before the app swaps it in. The database is open
/// while a restore runs, so the file cannot be replaced in place.
const String restorePendingName = 'chat_pro_v41.sqlite.restore';

enum BackupOutcome {
  done,
  noBackup,
  wrongPassphrase,
  corruptBackup,
  driveNotConnected,
}

class BackupResult {
  const BackupResult(this.outcome, {this.file, this.restoredHeader});

  final BackupOutcome outcome;
  final DriveBackupFile? file;
  final BackupHeader? restoredHeader;

  bool get ok => outcome == BackupOutcome.done;
}

/// Encrypted backup to the person's own Google Drive, and restore from it.
///
/// What goes in: a consistent snapshot of the local database and the X25519
/// identity key. What does not: media files yet (they are large; the next
/// slice should add them as a second, separately encrypted object).
///
/// The passphrase never leaves the device: it derives the key here, the file
/// is encrypted here, and Google only ever stores the sealed envelope.
class BackupService {
  BackupService({
    required AppDatabase db,
    FlutterSecureStorage? storage,
    BackupCrypto? crypto,
    SupabaseClient? supabase,
  })  : _db = db,
        _storage = storage ?? const FlutterSecureStorage(),
        _crypto = crypto ?? BackupCrypto(),
        _supabase = supabase;

  final AppDatabase _db;
  final FlutterSecureStorage _storage;
  final BackupCrypto _crypto;
  final SupabaseClient? _supabase;

  static const _identityKey = 'identity_private_v1';

  /// The Google access token Supabase received at sign-in. Null when the
  /// session did not come from Google, or the token has been dropped.
  String? get googleAccessToken {
    final client = _supabase ?? _trySupabase();
    final token = client?.auth.currentSession?.providerToken;
    return (token == null || token.isEmpty) ? null : token;
  }

  SupabaseClient? _trySupabase() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<DriveBackupFile?> latestBackup() async {
    final token = googleAccessToken;
    if (token == null) return null;
    return DriveAppDataClient(accessToken: token).findBackup();
  }

  /// Snapshots the database, seals it, and uploads it over the previous one.
  Future<BackupResult> backupNow(String passphrase) async {
    final token = googleAccessToken;
    if (token == null) {
      return const BackupResult(BackupOutcome.driveNotConnected);
    }
    final dir = await getApplicationDocumentsDirectory();
    final snapshot = File(p.join(dir.path, 'backup_snapshot.sqlite'));
    if (await snapshot.exists()) await snapshot.delete();
    // VACUUM INTO writes a consistent copy while the database stays open.
    await _db.customStatement(
      "VACUUM INTO '${snapshot.path.replaceAll("'", "''")}'",
    );
    final database = await snapshot.readAsBytes();
    await snapshot.delete();

    final seed = await _storage.read(key: _identityKey) ?? '';
    final header = BackupHeader(
      createdAt: DateTime.now().toUtc(),
      identityPrivateKey: seed,
      identityPublicKey: seed.isEmpty ? '' : await _publicKeyOf(seed),
      databaseSha256: sha256.convert(database).toString(),
      databaseBytes: database.length,
    );
    final container = BackupContainer(header: header, database: database).encode();
    final sealed = await _crypto.seal(container, passphrase);

    final client = DriveAppDataClient(accessToken: token);
    final existing = await client.findBackup();
    final file = await client.upload(sealed, existingId: existing?.id);
    return BackupResult(BackupOutcome.done, file: file);
  }

  /// Downloads, opens and stages a restore. The database swap happens on the
  /// next launch, in [applyPendingRestore].
  Future<BackupResult> restore(String passphrase) async {
    final token = googleAccessToken;
    if (token == null) {
      return const BackupResult(BackupOutcome.driveNotConnected);
    }
    final client = DriveAppDataClient(accessToken: token);
    final file = await client.findBackup();
    if (file == null) return const BackupResult(BackupOutcome.noBackup);

    final sealed = await client.download(file.id);
    final clear = await _crypto.open(sealed, passphrase);
    if (clear == null) return const BackupResult(BackupOutcome.wrongPassphrase);
    final container = BackupContainer.decode(clear);
    if (container == null) return const BackupResult(BackupOutcome.corruptBackup);

    final dir = await getApplicationDocumentsDirectory();
    final target = File(p.join(dir.path, restorePendingName));
    await target.writeAsBytes(container.database, flush: true);
    // The identity key comes back with the rows: without it the restored
    // messages would be ciphertext this phone cannot open.
    if (container.header.identityPrivateKey.isNotEmpty) {
      await _storage.write(
        key: _identityKey,
        value: container.header.identityPrivateKey,
      );
    }
    return BackupResult(
      BackupOutcome.done,
      file: file,
      restoredHeader: container.header,
    );
  }

  /// Runs before the database opens. Returns true when a restore was applied.
  static Future<bool> applyPendingRestore() async {
    final dir = await getApplicationDocumentsDirectory();
    final pending = File(p.join(dir.path, restorePendingName));
    if (!await pending.exists()) return false;
    final live = File(p.join(dir.path, 'chat_pro_v41.sqlite'));
    try {
      for (final suffix in <String>['-wal', '-shm']) {
        final side = File('${live.path}$suffix');
        if (await side.exists()) await side.delete();
      }
      if (await live.exists()) await live.delete();
      await pending.rename(live.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> _publicKeyOf(String seedB64) async {
    final pair = await X25519().newKeyPairFromSeed(base64Decode(seedB64));
    final pub = await pair.extractPublicKey();
    return base64Encode(pub.bytes);
  }
}
