import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Thrown when attachment bytes cannot be sealed or opened: a wrong key, a
/// tampered chunk, a truncated file or a blob that is not in this format.
class AttachmentCryptoException implements Exception {
  const AttachmentCryptoException(this.message);

  final String message;

  @override
  String toString() => 'AttachmentCryptoException: $message';
}

/// Encrypts attachment bytes on the device before they leave it.
///
/// The file format is a 18-byte header followed by independently sealed
/// 64 KiB chunks:
///
/// ```
/// 0..4    magic  "CPAT1"
/// 5       format version (1)
/// 6..9    random nonce prefix, 4 bytes
/// 10..17  plaintext length, uint64 big endian
/// then    chunk 0..n: ciphertext || 16-byte GCM tag
/// ```
///
/// Each chunk's nonce is `prefix || uint64(chunk index)`, and each chunk's
/// additional authenticated data is the header plus the 4-byte chunk index.
/// That binds every chunk to its file and its position, so swapping two
/// chunks, splicing in a chunk from another attachment, or truncating the file
/// fails authentication instead of producing plausible garbage.
///
/// The 32-byte content key is generated per attachment with
/// [newContentKey] and is never stored next to the bytes: the caller wraps it
/// for the conversation (see `attachment_keys.dart`) and stores the wrapped
/// copy in the message row. The server therefore holds ciphertext it has no
/// key for, and deleting the object is enough to make the bytes unrecoverable.
///
/// Chunking keeps memory flat for large videos: encryption reads and writes one
/// chunk at a time rather than loading the file.
class AttachmentCrypto {
  AttachmentCrypto({AesGcm? cipher}) : _cipher = cipher ?? AesGcm.with256bits();

  final AesGcm _cipher;

  /// File magic. Five bytes so a hex dump of a leaked object is obviously not
  /// an image, video or audio file.
  static const List<int> magic = [0x43, 0x50, 0x41, 0x54, 0x31]; // "CPAT1"

  /// Current format version. Bumping it makes old files unreadable on purpose,
  /// so any change must keep a reader for this value.
  static const int formatVersion = 1;

  /// Plaintext bytes per chunk. 64 KiB keeps a 200 MB video at ~64 KiB of RAM.
  static const int chunkSize = 64 * 1024;

  /// GCM tag length in bytes.
  static const int tagLength = 16;

  /// Header length in bytes.
  static const int headerLength = 18;

  static const int contentKeyLength = 32;

  /// True when [blob] starts with this format's header.
  static bool looksSealed(List<int> blob) {
    if (blob.length < headerLength) return false;
    for (var i = 0; i < magic.length; i++) {
      if (blob[i] != magic[i]) return false;
    }
    return blob[magic.length] == formatVersion;
  }

  /// A fresh random 256-bit content key. One per attachment.
  Future<Uint8List> newContentKey() async {
    final random = Random.secure();
    final key = Uint8List(contentKeyLength);
    for (var i = 0; i < key.length; i++) {
      key[i] = random.nextInt(256);
    }
    return key;
  }

  /// A fresh random nonce prefix. Exposed so tests can pin it.
  Uint8List newNoncePrefix([Random? random]) {
    final rnd = random ?? Random.secure();
    final prefix = Uint8List(4);
    for (var i = 0; i < prefix.length; i++) {
      prefix[i] = rnd.nextInt(256);
    }
    return prefix;
  }

  /// Seals [source] into [target] with [contentKey]. Returns the ciphertext
  /// length in bytes (header plus every chunk).
  Future<int> encryptFile({
    required File source,
    required File target,
    required List<int> contentKey,
  }) async {
    _checkKey(contentKey);
    final total = await source.length();
    final header = buildHeader(
      plaintextLength: total,
      noncePrefix: newNoncePrefix(),
    );
    final input = await source.open();
    final output = await target.open(mode: FileMode.write);
    try {
      await output.writeFrom(header);
      var index = 0;
      var read = 0;
      do {
        final want = min(chunkSize, total - read);
        final chunk = await _readFully(input, want);
        if (chunk.length != want) {
          throw const AttachmentCryptoException(
            'Source file shrank while it was being encrypted',
          );
        }
        final sealed = await _sealChunk(
          chunk,
          contentKey: contentKey,
          header: header,
          index: index,
        );
        await output.writeFrom(sealed);
        read += chunk.length;
        index++;
      } while (read < total);
      await output.flush();
      return header.length + _ciphertextLength(total);
    } finally {
      await input.close();
      await output.close();
    }
  }

  /// Opens [source] into [target] with [contentKey]. Returns the plaintext
  /// length in bytes.
  Future<int> decryptFile({
    required File source,
    required File target,
    required List<int> contentKey,
  }) async {
    _checkKey(contentKey);
    final input = await source.open();
    final output = await target.open(mode: FileMode.write);
    try {
      final header = await _readFully(input, headerLength);
      final total = parseHeader(header);
      var read = 0;
      var index = 0;
      do {
        final want = min(chunkSize, total - read);
        final sealed = await _readFully(input, want + tagLength);
        if (sealed.length != want + tagLength) {
          throw const AttachmentCryptoException('Encrypted attachment is truncated');
        }
        final chunk = await _openChunk(
          sealed,
          contentKey: contentKey,
          header: header,
          index: index,
        );
        if (chunk.length != want) {
          throw const AttachmentCryptoException(
            'Encrypted attachment has the wrong chunk length',
          );
        }
        await output.writeFrom(chunk);
        read += chunk.length;
        index++;
      } while (read < total);
      final trailing = await input.read(1);
      if (trailing.isNotEmpty) {
        throw const AttachmentCryptoException(
          'Encrypted attachment has bytes past its declared length',
        );
      }
      await output.flush();
      return total;
    } finally {
      await input.close();
      await output.close();
    }
  }

  /// In-memory variant for tests and small payloads. Same format as
  /// [encryptFile].
  Future<Uint8List> encryptBytes(
    List<int> plaintext, {
    required List<int> contentKey,
  }) async {
    _checkKey(contentKey);
    final header = buildHeader(
      plaintextLength: plaintext.length,
      noncePrefix: newNoncePrefix(),
    );
    final out = BytesBuilder(copy: false)..add(header);
    var index = 0;
    var read = 0;
    do {
      final end = min(read + chunkSize, plaintext.length);
      final chunk = Uint8List.fromList(plaintext.sublist(read, end));
      out.add(await _sealChunk(
        chunk,
        contentKey: contentKey,
        header: header,
        index: index,
      ));
      read = end;
      index++;
    } while (read < plaintext.length);
    return out.toBytes();
  }

  /// In-memory variant of [decryptFile].
  Future<Uint8List> decryptBytes(
    List<int> blob, {
    required List<int> contentKey,
  }) async {
    _checkKey(contentKey);
    if (blob.length < headerLength) {
      throw const AttachmentCryptoException('Not an encrypted attachment');
    }
    final header = Uint8List.fromList(blob.sublist(0, headerLength));
    final total = parseHeader(header);
    final out = BytesBuilder(copy: false);
    var offset = headerLength;
    var read = 0;
    var index = 0;
    do {
      final want = min(chunkSize, total - read);
      final end = offset + want + tagLength;
      if (end > blob.length) {
        throw const AttachmentCryptoException('Encrypted attachment is truncated');
      }
      final sealed = Uint8List.fromList(blob.sublist(offset, end));
      out.add(await _openChunk(
        sealed,
        contentKey: contentKey,
        header: header,
        index: index,
      ));
      offset = end;
      read += want;
      index++;
    } while (read < total);
    if (offset != blob.length) {
      throw const AttachmentCryptoException(
        'Encrypted attachment has bytes past its declared length',
      );
    }
    return out.toBytes();
  }

  /// Builds the 18-byte header for a file of [plaintextLength] bytes.
  Uint8List buildHeader({
    required int plaintextLength,
    required List<int> noncePrefix,
  }) {
    if (plaintextLength < 0) {
      throw const AttachmentCryptoException('Negative plaintext length');
    }
    if (noncePrefix.length != 4) {
      throw const AttachmentCryptoException('Nonce prefix must be 4 bytes');
    }
    final header = Uint8List(headerLength);
    header.setRange(0, magic.length, magic);
    header[magic.length] = formatVersion;
    header.setRange(magic.length + 1, magic.length + 5, noncePrefix);
    final view = ByteData.sublistView(header);
    view.setUint64(magic.length + 5, plaintextLength, Endian.big);
    return header;
  }

  /// Validates [header] and returns the declared plaintext length.
  int parseHeader(List<int> header) {
    if (header.length != headerLength || !looksSealed(header)) {
      throw const AttachmentCryptoException('Not an encrypted attachment');
    }
    final view = ByteData.sublistView(
      Uint8List.fromList(header),
    );
    return view.getUint64(magic.length + 5, Endian.big);
  }

  Future<Uint8List> _sealChunk(
    Uint8List plaintext, {
    required List<int> contentKey,
    required Uint8List header,
    required int index,
  }) async {
    final nonce = _nonceFor(header, index);
    final box = await _cipher.encrypt(
      plaintext,
      secretKey: SecretKey(contentKey),
      nonce: nonce,
      aad: _aadFor(header, index),
    );
    final out = Uint8List(box.cipherText.length + box.mac.bytes.length);
    out.setRange(0, box.cipherText.length, box.cipherText);
    out.setRange(box.cipherText.length, out.length, box.mac.bytes);
    return out;
  }

  Future<Uint8List> _openChunk(
    Uint8List sealed, {
    required List<int> contentKey,
    required Uint8List header,
    required int index,
  }) async {
    if (sealed.length < tagLength) {
      throw const AttachmentCryptoException('Encrypted attachment is truncated');
    }
    final split = sealed.length - tagLength;
    final box = SecretBox(
      sealed.sublist(0, split),
      nonce: _nonceFor(header, index),
      mac: Mac(sealed.sublist(split)),
    );
    try {
      final clear = await _cipher.decrypt(
        box,
        secretKey: SecretKey(contentKey),
        aad: _aadFor(header, index),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const AttachmentCryptoException(
        'Attachment failed authentication: wrong key or tampered bytes',
      );
    } catch (error) {
      throw AttachmentCryptoException('Attachment could not be opened: $error');
    }
  }

  Uint8List _nonceFor(Uint8List header, int index) {
    final nonce = Uint8List(12);
    nonce.setRange(0, 4, header.sublist(magic.length + 1, magic.length + 5));
    ByteData.sublistView(nonce).setUint64(4, index, Endian.big);
    return nonce;
  }

  Uint8List _aadFor(Uint8List header, int index) {
    final aad = Uint8List(header.length + 4);
    aad.setRange(0, header.length, header);
    ByteData.sublistView(aad).setUint32(header.length, index, Endian.big);
    return aad;
  }

  int _ciphertextLength(int plaintextLength) {
    // An empty file still gets one sealed chunk, so its integrity is checked.
    final chunks = plaintextLength == 0 ? 1 : (plaintextLength + chunkSize - 1) ~/ chunkSize;
    return plaintextLength + chunks * tagLength;
  }

  void _checkKey(List<int> key) {
    if (key.length != contentKeyLength) {
      throw const AttachmentCryptoException('Content key must be 32 bytes');
    }
  }

  Future<Uint8List> _readFully(RandomAccessFile file, int length) async {
    final buffer = Uint8List(length);
    var filled = 0;
    while (filled < length) {
      final got = await file.readInto(buffer, filled, length);
      if (got <= 0) break;
      filled += got;
    }
    return filled == length ? buffer : Uint8List.sublistView(buffer, 0, filled);
  }
}
