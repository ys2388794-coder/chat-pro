import 'dart:convert';
import 'dart:typed_data';

/// The container a backup file holds, before it is encrypted.
///
/// Layout:
///   "CPB1"            4 bytes
///   uint32            header length
///   header            UTF-8 JSON (see [BackupHeader])
///   database bytes    the rest of the file
///
/// The header names the identity key so a restore can bring back the ability
/// to read old messages, not just the rows. It is inside the encrypted
/// envelope, so the server and Google never see it.
const List<int> backupMagic = <int>[0x43, 0x50, 0x42, 0x31]; // "CPB1"

class BackupHeader {
  const BackupHeader({
    required this.createdAt,
    required this.identityPrivateKey,
    required this.identityPublicKey,
    required this.databaseSha256,
    required this.databaseBytes,
    this.appVersion = '',
  });

  final DateTime createdAt;

  /// Base64 X25519 seed. Without it a restored phone could read new messages
  /// but never the old ones.
  final String identityPrivateKey;
  final String identityPublicKey;
  final String databaseSha256;
  final int databaseBytes;
  final String appVersion;

  static const int version = 1;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': version,
        'created_at': createdAt.toUtc().toIso8601String(),
        'app': 'chat-pro',
        'app_version': appVersion,
        'identity_private': identityPrivateKey,
        'identity_public': identityPublicKey,
        'db_sha256': databaseSha256,
        'db_bytes': databaseBytes,
      };

  static BackupHeader? parse(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != version) return null;
    final created = DateTime.tryParse(raw['created_at'] as String? ?? '');
    final priv = raw['identity_private'];
    final pub = raw['identity_public'];
    final hash = raw['db_sha256'];
    final bytes = raw['db_bytes'];
    if (created == null || priv is! String || priv.isEmpty) return null;
    if (pub is! String || hash is! String || bytes is! int) return null;
    return BackupHeader(
      createdAt: created,
      identityPrivateKey: priv,
      identityPublicKey: pub,
      databaseSha256: hash,
      databaseBytes: bytes,
      appVersion: raw['app_version'] as String? ?? '',
    );
  }
}

class BackupContainer {
  const BackupContainer({required this.header, required this.database});

  final BackupHeader header;
  final Uint8List database;

  Uint8List encode() {
    final headerBytes = utf8.encode(jsonEncode(header.toJson()));
    final length = ByteData(4)..setUint32(0, headerBytes.length);
    final out = BytesBuilder(copy: false)
      ..add(backupMagic)
      ..add(length.buffer.asUint8List())
      ..add(headerBytes)
      ..add(database);
    return out.takeBytes();
  }

  /// Null for anything that is not a complete, well-formed container.
  static BackupContainer? decode(Uint8List bytes) {
    try {
      if (bytes.length < backupMagic.length + 4) return null;
      for (var i = 0; i < backupMagic.length; i++) {
        if (bytes[i] != backupMagic[i]) return null;
      }
      final length = ByteData.sublistView(
        bytes,
        backupMagic.length,
        backupMagic.length + 4,
      ).getUint32(0);
      final start = backupMagic.length + 4;
      if (length == 0 || start + length > bytes.length) return null;
      final header = BackupHeader.parse(
        jsonDecode(utf8.decode(bytes.sublist(start, start + length))),
      );
      if (header == null) return null;
      final database = Uint8List.sublistView(bytes, start + length);
      if (database.length != header.databaseBytes) return null;
      return BackupContainer(header: header, database: database);
    } catch (_) {
      return null;
    }
  }
}
