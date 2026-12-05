import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chat_pro/core/storage/attachment_crypto.dart';
import 'package:chat_pro/core/storage/attachment_keys.dart';
import 'package:chat_pro/core/storage/attachment_ref.dart';
import 'package:chat_pro/core/storage/attachment_store.dart';
import 'package:chat_pro/core/storage/object_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// A conversation whose key is a fixed secret, standing in for
/// ConversationCrypto so the store can be exercised without key exchange.
class _FakeKeys implements AttachmentKeySource {
  bool available = true;

  /// When true the key cannot be recovered, standing in for a peer whose
  /// identity key is missing or was rotated.
  bool denyOpen = false;

  static const _prefix = 'sealed:';

  @override
  Future<bool> canSeal({required String myUid, required String peerUid}) async =>
      available && myUid.isNotEmpty && peerUid.isNotEmpty;

  @override
  Future<String?> sealContentKey({
    required String myUid,
    required String peerUid,
    required List<int> contentKey,
  }) async {
    if (!await canSeal(myUid: myUid, peerUid: peerUid)) return null;
    return '$_prefix${base64Url.encode(contentKey)}';
  }

  @override
  Future<List<int>?> openContentKey({
    required String myUid,
    required String peerUid,
    required String sealed,
  }) async {
    if (denyOpen || !sealed.startsWith(_prefix)) return null;
    try {
      return base64Url.decode(sealed.substring(_prefix.length));
    } catch (_) {
      return null;
    }
  }
}

/// In-memory object store that runs the real attachment cipher, so the test
/// covers encrypt-then-store and download-then-decrypt end to end.
class _FakeObjectStore implements ObjectStore {
  _FakeObjectStore(this.keys);

  final AttachmentKeySource keys;
  final AttachmentCrypto crypto = AttachmentCrypto();
  final Map<String, Uint8List> objects = {};
  final List<String> removed = [];
  int downloads = 0;

  /// When set, [remove] throws for refs whose path contains this string.
  String? failRemoveFor;
  bool offline = false;

  @override
  Future<MediaRef> putAttachment({
    required File file,
    required String folder,
    required String myUid,
    required String peerUid,
    String? contentType,
    String? fileName,
  }) async {
    return putAttachmentBytes(
      bytes: await file.readAsBytes(),
      folder: folder,
      myUid: myUid,
      peerUid: peerUid,
      fileName: fileName ?? 'file.bin',
      contentType: contentType,
    );
  }

  @override
  Future<MediaRef> putAttachmentBytes({
    required Uint8List bytes,
    required String folder,
    required String myUid,
    required String peerUid,
    required String fileName,
    String? contentType,
  }) async {
    final contentKey = await crypto.newContentKey();
    final sealed = await keys.sealContentKey(
      myUid: myUid,
      peerUid: peerUid,
      contentKey: contentKey,
    );
    final path = '$folder/$fileName';
    final encrypted = sealed != null;
    objects[path] = encrypted
        ? await crypto.encryptBytes(bytes, contentKey: contentKey)
        : bytes;
    return MediaRef(
      bucket: 'chat-pro-media',
      path: path,
      wrappedKey: sealed ?? '',
      encrypted: encrypted,
    );
  }

  @override
  Future<String> signedUrl(MediaRef ref, {Duration ttl = const Duration(minutes: 2)}) async =>
      'https://signed.example/${ref.path}';

  @override
  Future<void> downloadTo(MediaRef ref, File target) async {
    downloads++;
    if (offline) throw const SocketException('offline');
    final bytes = objects[ref.path];
    if (bytes == null) throw const SocketException('missing object');
    await target.writeAsBytes(bytes);
  }

  @override
  Future<void> remove(MediaRef ref) async {
    if (offline) throw const SocketException('offline');
    if (failRemoveFor != null && ref.path.contains(failRemoveFor!)) {
      throw const SocketException('offline');
    }
    // A real bucket returns success for an object that is already gone; it
    // simply does not report a deletion.
    if (objects.remove(ref.path) != null) removed.add(ref.path);
  }
}

void main() {
  late Directory dir;
  late _FakeKeys keys;
  late _FakeObjectStore objects;
  late AttachmentStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('attachment-store-test');
    keys = _FakeKeys();
    objects = _FakeObjectStore(keys);
    store = AttachmentStore(
      objects: objects,
      keys: keys,
      directory: () async => dir,
    );
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('an uploaded attachment opens back to the original bytes', () async {
    final plain = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
    final ref = await objects.putAttachmentBytes(
      bytes: plain,
      folder: 'chats/me',
      myUid: 'me',
      peerUid: 'peer',
      fileName: 'photo.jpg',
    );
    expect(ref.encrypted, isTrue);
    expect(ref.wrappedKey, isNotEmpty);

    final opened = await store.open(ref, myUid: 'peer', peerUid: 'me');
    expect(opened, isNotNull);
    expect(await opened!.readAsBytes(), equals(plain));
  });

  test('the second open reads the cache instead of downloading again', () async {
    final ref = await objects.putAttachmentBytes(
      bytes: Uint8List.fromList(List<int>.generate(64, (i) => i)),
      folder: 'chats/me',
      myUid: 'me',
      peerUid: 'peer',
      fileName: 'a.jpg',
    );
    await store.open(ref, myUid: 'peer', peerUid: 'me');
    await store.open(ref, myUid: 'peer', peerUid: 'me');
    expect(objects.downloads, 1);
  });

  test('an attachment uploaded without a key still opens', () async {
    keys.available = false;
    final plain = Uint8List.fromList(List<int>.generate(100, (i) => 7));
    final ref = await objects.putAttachmentBytes(
      bytes: plain,
      folder: 'groups/g1',
      myUid: 'me',
      peerUid: '',
      fileName: 'b.jpg',
    );
    expect(ref.encrypted, isFalse);
    final opened = await store.open(ref, myUid: 'peer', peerUid: '');
    expect(await opened!.readAsBytes(), equals(plain));
  });

  test('a ciphertext with no available key fails instead of returning bytes',
      () async {
    final ref = await objects.putAttachmentBytes(
      bytes: Uint8List.fromList(List<int>.generate(32, (i) => i)),
      folder: 'chats/me',
      myUid: 'me',
      peerUid: 'peer',
      fileName: 'c.jpg',
    );
    keys.denyOpen = true;
    await expectLater(
      store.open(ref, myUid: 'peer', peerUid: 'stranger'),
      throwsA(isA<AttachmentCryptoException>()),
    );
  });

  test('an empty or unparseable stored value is not an error', () async {
    expect(await store.purgeAckedStored(null), isTrue);
    expect(await store.purgeAckedStored(''), isTrue);
    expect(await store.open(
      const MediaRef(bucket: '', path: ''),
      myUid: 'a',
      peerUid: 'b',
    ), isNull);
  });

  group('delete on acknowledgement', () {
    test('purge removes the object and the local copy', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: 'peer',
        fileName: 'd.jpg',
      );
      final opened = await store.open(ref, myUid: 'peer', peerUid: 'me');
      expect(await opened!.exists(), isTrue);

      expect(await store.purgeAcked(ref: ref), isTrue);
      expect(objects.objects.containsKey(ref.path), isFalse);
      expect(await opened.exists(), isFalse);
      expect(await store.pendingDeleteCount(), 0);
    });

    test('purging twice is the same outcome as purging once', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: 'peer',
        fileName: 'e.jpg',
      );
      expect(await store.purgeAcked(ref: ref), isTrue);
      expect(await store.purgeAcked(ref: ref), isTrue);
      expect(objects.removed.where((path) => path == ref.path).length, 1);
    });

    test('an offline delete is queued and retried later', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: 'peer',
        fileName: 'f.jpg',
      );
      objects.offline = true;
      expect(await store.purgeAcked(ref: ref), isFalse);
      expect(await store.pendingDeleteCount(), 1);

      // Queueing the same ref twice does not duplicate it.
      expect(await store.purgeAcked(ref: ref), isFalse);
      expect(await store.pendingDeleteCount(), 1);

      objects.offline = false;
      expect(await store.flushPendingDeletes(), 0);
      expect(objects.objects.containsKey(ref.path), isFalse);
      expect(await store.pendingDeleteCount(), 0);
    });

    test('a queued delete survives a new store instance', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: 'peer',
        fileName: 'g.jpg',
      );
      objects.offline = true;
      await store.purgeAcked(ref: ref);

      final reopened = AttachmentStore(
        objects: objects,
        keys: keys,
        directory: () async => dir,
      );
      objects.offline = false;
      expect(await reopened.pendingDeleteCount(), 1);
      expect(await reopened.flushPendingDeletes(), 0);
      expect(objects.objects.containsKey(ref.path), isFalse);
    });

    test('group media is never deleted by the acknowledgement path', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: '',
        fileName: 'group.jpg',
      );
      expect(await store.purgeAcked(ref: ref, group: true), isTrue);
      expect(objects.objects.containsKey(ref.path), isTrue);
      expect(objects.removed, isEmpty);
      expect(await store.pendingDeleteCount(), 0);
    });

    test('a stored media string is enough to purge', () async {
      final ref = await objects.putAttachmentBytes(
        bytes: Uint8List.fromList(List<int>.generate(10, (i) => i)),
        folder: 'chats/me',
        myUid: 'me',
        peerUid: 'peer',
        fileName: 'h.jpg',
      );
      expect(await store.purgeAckedStored(ref.encode()), isTrue);
      expect(objects.objects.containsKey(ref.path), isFalse);
    });
  });

  test('url() returns a signed url for a readable ref only', () async {
    const ref = MediaRef(bucket: 'chat-pro-media', path: 'chats/me/z.jpg');
    expect(await store.url(ref), 'https://signed.example/chats/me/z.jpg');
    expect(await store.url(const MediaRef(bucket: '', path: '')), isNull);
  });
}
