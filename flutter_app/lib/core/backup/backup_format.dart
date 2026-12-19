import 'dart:convert';
import 'dart:typed_data';

/// The container a backup file holds, before it is encrypted.
///
/// Layout:
///   "CPB1"            4 bytes
///   uint32            header length
///   header            UTF-8 JSON (see [BackupHeader])
///   database bytes
///   media bytes       one block per entry in the header's "media" list,
///                     in the same order
///
/// The header names the identity key so a restore can bring back the ability
/// to read old messages, not just the rows. It is inside the encrypted
/// envelope, so the server and Google never see it.
const List<int> backupMagic = <int>[0x43, 0x50, 0x42, 0x31]; // "CPB1"

/// One photo, voice note or video file, stored with the path it had on the
/// phone so a restore can put it back where the messages expect it.
class BackupMediaFile {
  const BackupMediaFile({required this.path, required this.bytes});

  /// Relative to the app documents directory, e.g. `sent_media/<id>_a.jpg`.
  final String path;
  final Uint8List bytes;

  int get length => bytes.length;

  /// A path a restore may write to: relative, and never climbing out of the
  /// app's own directory. A backup is data from outside; it does not get to
  /// choose where files land.
  static bool isSafePath(String path) {
    if (path.isEmpty || path.startsWith('/') || path.contains('\\')) {
      return false;
    }
    if (path.contains('..') || path.contains(':')) return false;
    return !path.split('/').any((segment) => segment.isEmpty);
  }
}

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

  /// 2 adds the media blocks. A version 1 file still opens: it simply has no
  /// media.
  static const int version = 2;
  static const int oldestSupportedVersion = 1;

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
    final version = raw['v'];
    if (version is! int ||
        version < oldestSupportedVersion ||
        version > BackupHeader.version) {
      return null;
    }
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
  const BackupContainer({
    required this.header,
    required this.database,
    this.media = const <BackupMediaFile>[],
  });

  final BackupHeader header;
  final Uint8List database;
  final List<BackupMediaFile> media;

  int get mediaBytes => media.fold(0, (sum, file) => sum + file.length);

  Uint8List encode() {
    final headerBytes = utf8.encode(jsonEncode(<String, dynamic>{
      ...header.toJson(),
      if (media.isNotEmpty)
        'media': <Map<String, Object>>[
          for (final file in media)
            <String, Object>{'path': file.path, 'bytes': file.length},
        ],
    }));
    final length = ByteData(4)..setUint32(0, headerBytes.length);
    final out = BytesBuilder(copy: false)
      ..add(backupMagic)
      ..add(length.buffer.asUint8List())
      ..add(headerBytes)
      ..add(database);
    for (final file in media) {
      out.add(file.bytes);
    }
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
      final rawHeader = jsonDecode(utf8.decode(bytes.sublist(start, start + length)));
      final header = BackupHeader.parse(rawHeader);
      if (header == null) return null;

      var offset = start + length;
      if (header.databaseBytes < 0 || offset + header.databaseBytes > bytes.length) {
        return null;
      }
      final database =
          Uint8List.sublistView(bytes, offset, offset + header.databaseBytes);
      offset += header.databaseBytes;

      final media = <BackupMediaFile>[];
      final rawMedia = rawHeader is Map ? rawHeader['media'] : null;
      if (rawMedia != null) {
        if (rawMedia is! List) return null;
        for (final item in rawMedia) {
          if (item is! Map) return null;
          final path = item['path'];
          final size = item['bytes'];
          if (path is! String || !BackupMediaFile.isSafePath(path)) return null;
          if (size is! int || size < 0 || offset + size > bytes.length) {
            return null;
          }
          media.add(BackupMediaFile(
            path: path,
            bytes: Uint8List.sublistView(bytes, offset, offset + size),
          ));
          offset += size;
        }
      }
      if (offset != bytes.length) return null;
      return BackupContainer(header: header, database: database, media: media);
    } catch (_) {
      return null;
    }
  }
}
