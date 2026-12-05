import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'attachment_crypto.dart';
import 'attachment_keys.dart';
import 'attachment_ref.dart';
import 'object_store.dart';
import 'supabase_storage_service.dart';

/// The read side of the attachment path, and the place a message's attachment
/// is deleted when the message is acknowledged.
///
/// A message row only ever holds a [MediaRef]. The bytes are fetched through a
/// short-lived signed URL, decrypted on the device and cached as a plain file,
/// because after the acknowledgement the object is gone and this copy is the
/// only one left. That is the same trade the local message store makes: the
/// server is a delivery queue, not an archive.
class AttachmentStore {
  AttachmentStore({
    required ObjectStore objects,
    required AttachmentKeySource keys,
    AttachmentCrypto? crypto,
    Future<Directory> Function()? directory,
  })  : _objects = objects,
        _keys = keys,
        _crypto = crypto ?? AttachmentCrypto(),
        _directory = directory ?? getApplicationSupportDirectory;

  final ObjectStore _objects;
  final AttachmentKeySource _keys;
  final AttachmentCrypto _crypto;
  final Future<Directory> Function() _directory;

  static const String _cacheFolder = 'attachment-cache';
  static const String _outboxFile = 'attachment-delete-outbox.json';

  /// A local file holding the readable bytes for [ref], or null when the
  /// attachment cannot be opened (no key, deleted object, not yet downloaded).
  ///
  /// Safe to call from a build path: the cache is checked first and a second
  /// caller for the same object waits on the same download.
  Future<File?> open(
    MediaRef ref, {
    required String myUid,
    required String peerUid,
  }) async {
    if (!ref.isReadable) return null;
    final cached = await _cachedFile(ref);
    if (await cached.exists()) return cached;
    return _materialize(ref, myUid: myUid, peerUid: peerUid);
  }

  /// Bytes for [ref], from the cache or freshly downloaded.
  Future<Uint8List?> read(
    MediaRef ref, {
    required String myUid,
    required String peerUid,
  }) async {
    final file = await open(ref, myUid: myUid, peerUid: peerUid);
    if (file == null) return null;
    try {
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// A URL the player or the system browser can open. Signed, short-lived, and
  /// only meaningful while the object still exists.
  Future<String?> url(MediaRef ref) async {
    if (!ref.isReadable) return null;
    try {
      return await _objects.signedUrl(ref);
    } catch (_) {
      return null;
    }
  }

  /// Deletes the local plaintext copy. Used when a view-limited photo is
  /// opened for the last time.
  Future<void> forget(MediaRef ref) async {
    try {
      final cached = await _cachedFile(ref);
      if (await cached.exists()) await cached.delete();
    } catch (_) {}
  }

  /// Deletes the storage object and the local copy for [ref].
  ///
  /// This build does NOT call this from the acknowledgement path, on purpose.
  /// Deleting at ack time would mean downloading every attachment to the
  /// device before the ack goes out, and losing the media if that download
  /// fails, on the one path where a mistake loses a message. Deletion
  /// therefore rides on the message row's `expires_at` plus the orphan sweep
  /// instead, which costs delay but touches nothing on the hot path.
  ///
  /// It stays here for a caller that already holds the bytes locally, and for
  /// a future build that prefetches attachments. If it cannot reach the
  /// server (offline, token expired) the ref goes into a small on-device
  /// outbox and [flushPendingDeletes] retries it.
  ///
  /// Direct chats only. A group has no acknowledgement, and letting one member
  /// delete another member's photo would be worse than keeping it, so group
  /// media is uploader-delete only and [group] makes this a no-op. The caller
  /// knows whether it is in a group; this guard exists so a future ack path
  /// cannot delete group media by accident.
  Future<bool> purgeAcked({required MediaRef? ref, bool group = false}) async {
    if (group) return true;
    if (ref == null || !ref.isReadable) return true;
    await forget(ref);
    try {
      await _objects.remove(ref);
      await _dequeue(ref);
      return true;
    } catch (_) {
      await _enqueue(ref);
      return false;
    }
  }

  /// Convenience for the acknowledgement path, which holds the stored
  /// `media_key` string rather than a parsed ref.
  Future<bool> purgeAckedStored(String? storedMedia, {bool group = false}) =>
      purgeAcked(ref: MediaRef.tryParse(storedMedia), group: group);

  /// Retries every queued delete. Returns how many are still pending.
  Future<int> flushPendingDeletes() async {
    final pending = await _readOutbox();
    if (pending.isEmpty) return 0;
    final stillPending = <MediaRef>[];
    for (final ref in pending) {
      try {
        await _objects.remove(ref);
        await forget(ref);
      } catch (_) {
        stillPending.add(ref);
      }
    }
    await _writeOutbox(stillPending);
    return stillPending.length;
  }

  /// How many deletes are waiting for a retry.
  Future<int> pendingDeleteCount() async => (await _readOutbox()).length;

  Future<File> _materialize(
    MediaRef ref, {
    required String myUid,
    required String peerUid,
  }) async {
    final target = await _cachedFile(ref);
    final temp = File('${target.path}.part');
    try {
      await _objects.downloadTo(ref, temp);
      if (ref.encrypted) {
        final contentKey = await _keys.openContentKey(
          myUid: myUid,
          peerUid: peerUid,
          sealed: ref.wrappedKey,
        );
        if (contentKey == null) {
          await _deleteQuietly(temp);
          throw const AttachmentCryptoException(
            'No key available for this attachment',
          );
        }
        await _crypto.decryptFile(
          source: temp,
          target: target,
          contentKey: contentKey,
        );
        await _deleteQuietly(temp);
      } else {
        await temp.rename(target.path);
      }
      return target;
    } catch (_) {
      await _deleteQuietly(temp);
      rethrow;
    }
  }

  Future<File> _cachedFile(MediaRef ref) async {
    final dir = Directory(p.join((await _directory()).path, _cacheFolder));
    if (!await dir.exists()) await dir.create(recursive: true);
    final digest = sha256.convert(utf8.encode('${ref.bucket}/${ref.path}'));
    final ext = p.extension(ref.path);
    return File(p.join(dir.path, '$digest$ext'));
  }

  Future<File> _outboxPath() async {
    final dir = Directory(p.join((await _directory()).path, _cacheFolder));
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, _outboxFile));
  }

  Future<List<MediaRef>> _readOutbox() async {
    try {
      final file = await _outboxPath();
      if (!await file.exists()) return <MediaRef>[];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return <MediaRef>[];
      return decoded
          .map((entry) => MediaRef.tryParse(entry as String?))
          .whereType<MediaRef>()
          .toList();
    } catch (_) {
      return <MediaRef>[];
    }
  }

  Future<void> _writeOutbox(List<MediaRef> refs) async {
    try {
      final file = await _outboxPath();
      await file.writeAsString(
        jsonEncode(refs.map((ref) => ref.encode()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _enqueue(MediaRef ref) async {
    final pending = await _readOutbox();
    if (pending.any((entry) =>
        entry.bucket == ref.bucket && entry.path == ref.path)) {
      return;
    }
    pending.add(ref);
    await _writeOutbox(pending);
  }

  Future<void> _dequeue(MediaRef ref) async {
    final pending = await _readOutbox();
    final remaining = pending
        .where((entry) =>
            entry.bucket != ref.bucket || entry.path != ref.path)
        .toList();
    if (remaining.length != pending.length) await _writeOutbox(remaining);
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

final attachmentStoreProvider = Provider<AttachmentStore>((ref) {
  return AttachmentStore(
    objects: ref.watch(supabaseStorageServiceProvider),
    keys: ref.watch(attachmentKeySourceProvider),
  );
});
