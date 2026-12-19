import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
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

/// The two folders the app keeps photos, voice notes and videos in. A backup
/// carries both, with the same relative paths a restore writes back.
const List<String> backupMediaRoots = <String>['sent_media', 'received_media'];

/// One very large video must not decide whether the rest of the history is
/// backed up, and the whole thing is held in memory while it is sealed.
const int maxMediaFileBytes = 30 * 1024 * 1024;
const int maxMediaTotalBytes = 300 * 1024 * 1024;

enum BackupOutcome {
  done,
  noBackup,
  wrongPassphrase,
  corruptBackup,
  driveNotConnected,
  sessionExpired,
  offline,
  failed,
}

class BackupResult {
  const BackupResult(
    this.outcome, {
    this.file,
    this.restoredHeader,
    this.mediaFiles = 0,
    this.mediaBytes = 0,
    this.skippedMedia = 0,
  });

  final BackupOutcome outcome;
  final DriveBackupFile? file;
  final BackupHeader? restoredHeader;
  final int mediaFiles;
  final int mediaBytes;
  final int skippedMedia;

  bool get ok => outcome == BackupOutcome.done;
}

/// Reads the media folders into memory, skipping anything too large.
///
/// Top-level and free of plugins so a test can point it at a temporary
/// directory and check exactly what a backup carries.
Future<MediaSnapshot> collectMedia(
  Directory documents, {
  int maxFileBytes = maxMediaFileBytes,
  int maxTotalBytes = maxMediaTotalBytes,
}) async {
  final files = <BackupMediaFile>[];
  var total = 0;
  var skipped = 0;
  for (final root in backupMediaRoots) {
    final dir = Directory(p.join(documents.path, root));
    if (!await dir.exists()) continue;
    final entries = await dir.list(recursive: true, followLinks: false).toList();
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final entity in entries) {
      if (entity is! File) continue;
      final length = await entity.length();
      if (length == 0 || length > maxFileBytes || total + length > maxTotalBytes) {
        skipped++;
        continue;
      }
      final relative = p.relative(entity.path, from: documents.path);
      if (!BackupMediaFile.isSafePath(relative)) {
        skipped++;
        continue;
      }
      files.add(BackupMediaFile(path: relative, bytes: await entity.readAsBytes()));
      total += length;
    }
  }
  return MediaSnapshot(files: files, bytes: total, skipped: skipped);
}

class MediaSnapshot {
  const MediaSnapshot({
    required this.files,
    required this.bytes,
    required this.skipped,
  });

  final List<BackupMediaFile> files;
  final int bytes;
  final int skipped;
}

/// Where the device's identity seed lives while a backup is written and read.
///
/// Behind an interface so a test can hold the seed in memory: the real one is
/// the platform keychain, which a plain test cannot open.
abstract class BackupSeedStore {
  Future<String?> read();
  Future<void> write(String seed);
}

class SecureBackupSeedStore implements BackupSeedStore {
  const SecureBackupSeedStore(this._storage);

  final FlutterSecureStorage _storage;

  static const _identityKey = 'identity_private_v1';

  @override
  Future<String?> read() => _storage.read(key: _identityKey);

  @override
  Future<void> write(String seed) =>
      _storage.write(key: _identityKey, value: seed);
}

/// Encrypted backup to the person's own Google Drive, and restore from it.
///
/// What goes in: a consistent snapshot of the local database, the X25519
/// identity key, and the photos, voice notes and videos the messages point at.
///
/// The passphrase never leaves the device: it derives the key here, the file
/// is encrypted here, and Google only ever stores the sealed envelope.
class BackupService {
  BackupService({
    required AppDatabase db,
    FlutterSecureStorage? storage,
    BackupCrypto? crypto,
    SupabaseClient? supabase,
    BackupSeedStore? seedStore,
    http.Client? httpClient,
    String? googleTokenOverride,
    Future<Directory> Function()? documentsDirectory,
  })  : _db = db,
        _storage = storage ?? const FlutterSecureStorage(),
        _crypto = crypto ?? BackupCrypto(),
        _supabase = supabase,
        _seedStore = seedStore,
        _httpClient = httpClient,
        _googleTokenOverride = googleTokenOverride,
        _documentsDirectory = documentsDirectory;

  final AppDatabase _db;
  final FlutterSecureStorage _storage;
  final BackupCrypto _crypto;
  final SupabaseClient? _supabase;
  final BackupSeedStore? _seedStore;
  final http.Client? _httpClient;

  /// A token supplied by a test or a caller that already holds one. The real
  /// path is the provider token on the Supabase session.
  final String? _googleTokenOverride;

  /// Where the snapshot and the media live. Tests point this at a temporary
  /// directory; the app always uses its own documents folder.
  final Future<Directory> Function()? _documentsDirectory;

  Future<Directory> _documents() async =>
      _documentsDirectory != null
          ? _documentsDirectory()
          : getApplicationDocumentsDirectory();

  BackupSeedStore get _seeds => _seedStore ?? SecureBackupSeedStore(_storage);

  /// The Google access token Supabase received at sign-in. Null when the
  /// session did not come from Google, or the token has been dropped.
  String? get googleAccessToken {
    final override = _googleTokenOverride;
    if (override != null && override.isNotEmpty) return override;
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
    try {
      return await DriveAppDataClient(accessToken: token, httpClient: _httpClient).findBackup();
    } on DriveAuthRequired {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Snapshots the database and the media, seals both, and uploads over the
  /// previous backup so Drive keeps one file.
  Future<BackupResult> backupNow(String passphrase) async {
    final token = googleAccessToken;
    if (token == null) {
      return const BackupResult(BackupOutcome.driveNotConnected);
    }
    try {
      final dir = await _documents();
      final snapshot = File(p.join(dir.path, 'backup_snapshot.sqlite'));
      if (await snapshot.exists()) await snapshot.delete();
      // VACUUM INTO writes a consistent copy while the database stays open.
      await _db.customStatement(
        "VACUUM INTO '${snapshot.path.replaceAll("'", "''")}'",
      );
      final database = await snapshot.readAsBytes();
      await snapshot.delete();

      final media = await collectMedia(dir);
      final seed = await _seeds.read() ?? '';
      final header = BackupHeader(
        createdAt: DateTime.now().toUtc(),
        identityPrivateKey: seed,
        identityPublicKey: seed.isEmpty ? '' : await _publicKeyOf(seed),
        databaseSha256: sha256.convert(database).toString(),
        databaseBytes: database.length,
      );
      final container = BackupContainer(
        header: header,
        database: database,
        media: media.files,
      ).encode();
      final sealed = await _crypto.seal(container, passphrase);

      final client = DriveAppDataClient(accessToken: token, httpClient: _httpClient);
      final existing = await client.findBackup();
      final file = await client.upload(sealed, existingId: existing?.id);
      return BackupResult(
        BackupOutcome.done,
        file: file,
        mediaFiles: media.files.length,
        mediaBytes: media.bytes,
        skippedMedia: media.skipped,
      );
    } catch (error) {
      return BackupResult(outcomeOf(error));
    }
  }

  /// Downloads, opens and stages a restore, media included. The database swap
  /// happens on the next launch, in [applyPendingRestore].
  Future<BackupResult> restore(String passphrase) async {
    final token = googleAccessToken;
    if (token == null) {
      return const BackupResult(BackupOutcome.driveNotConnected);
    }
    DriveBackupFile? file;
    try {
      final client = DriveAppDataClient(accessToken: token, httpClient: _httpClient);
      file = await client.findBackup();
      if (file == null) return const BackupResult(BackupOutcome.noBackup);

      final sealed = await client.download(file.id);
      final clear = await _crypto.open(sealed, passphrase);
      if (clear == null) return const BackupResult(BackupOutcome.wrongPassphrase);
      final container = BackupContainer.decode(clear);
      if (container == null) {
        return const BackupResult(BackupOutcome.corruptBackup);
      }

      final dir = await _documents();
      final target = File(p.join(dir.path, restorePendingName));
      await target.writeAsBytes(container.database, flush: true);

      // Media is replaced, not merged: the backup is the whole state of the
      // old phone, so files this phone added after the backup do not stay.
      for (final root in backupMediaRoots) {
        final existing = Directory(p.join(dir.path, root));
        if (await existing.exists()) await existing.delete(recursive: true);
      }
      for (final media in container.media) {
        final mediaFile = File(p.join(dir.path, media.path));
        await mediaFile.parent.create(recursive: true);
        await mediaFile.writeAsBytes(media.bytes, flush: true);
      }

      // The identity key comes back with the rows: without it the restored
      // messages would be ciphertext this phone cannot open.
      if (container.header.identityPrivateKey.isNotEmpty) {
        await _seeds.write(container.header.identityPrivateKey);
      }
      return BackupResult(
        BackupOutcome.done,
        file: file,
        restoredHeader: container.header,
        mediaFiles: container.media.length,
        mediaBytes: container.mediaBytes,
      );
    } catch (error) {
      return BackupResult(outcomeOf(error), file: file);
    }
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

  /// Turns whatever went wrong into the one thing the screen can say.
  ///
  /// Public so a test can pin the mapping: a dead session and a dead network
  /// send the person to two different places.
  static BackupOutcome outcomeOf(Object error) {
    if (error is DriveAuthRequired) return BackupOutcome.sessionExpired;
    if (error is SocketException) return BackupOutcome.offline;
    if (error is http.ClientException) return BackupOutcome.offline;
    if (error is HttpException) return BackupOutcome.offline;
    return BackupOutcome.failed;
  }

  Future<String> _publicKeyOf(String seedB64) async {
    final pair = await X25519().newKeyPairFromSeed(base64Decode(seedB64));
    final pub = await pair.extractPublicKey();
    return base64Encode(pub.bytes);
  }
}
