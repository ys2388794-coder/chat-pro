import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Sealed message bodies and sealed attachment bytes.
///
/// Two formats live here, both pure Dart so they can be unit tested without a
/// Flutter plugin:
///
///  * a message body: `e2ee:v1:` + base64(nonce(12) || ciphertext || mac(16)).
///    The database column is plain `text`, so the envelope has to be a single
///    printable token; this is the shape the CHECK constraint in
///    supabase/migrations/20261205_04_message_envelope.sql accepts.
///  * an attachment: `CPF1` + baseNonce(12) + repeated
///    [uint32 ciphertext length][ciphertext || mac(16)] per 1 MiB chunk. The
///    chunking keeps a 200 MB video from having to sit in memory twice.
///
/// Keys: the body key is HKDF-SHA256 over the X25519 shared secret, exactly as
/// the relay path already derives it, so one identity key serves both. The
/// attachment key is random per file and travels inside the sealed body.
const String sealedBodyPrefix = 'e2ee:v1:';

/// Attachment header: four ASCII bytes, then the 12-byte base nonce.
const List<int> sealedFileMagic = <int>[0x43, 0x50, 0x46, 0x31]; // "CPF1"
const int sealedFileNonceLength = 12;
const int sealedFileChunkBytes = 1024 * 1024;

bool isSealedBody(String body) => body.startsWith(sealedBodyPrefix);

/// A 32-byte attachment key.
Uint8List randomKey([Random? random]) {
  final rng = random ?? Random.secure();
  final out = Uint8List(32);
  for (var i = 0; i < out.length; i++) {
    out[i] = rng.nextInt(256);
  }
  return out;
}

/// The JSON that travels inside a sealed body. Every field the server could
/// otherwise read (the text, the file name, the file key, the reply target,
/// the location) lives here.
class EnvelopePayload {
  const EnvelopePayload({
    required this.type,
    required this.body,
    this.replyToId,
    this.meta = const <String, dynamic>{},
    this.fileName,
    this.fileKey,
  });

  final String type;
  final String body;
  final String? replyToId;
  final Map<String, dynamic> meta;

  /// Original name of an attachment, kept off the server row.
  final String? fileName;

  /// Base64 32-byte key of the attachment bytes, when this message carries one.
  final String? fileKey;

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': type,
        'b': body,
        if (replyToId != null && replyToId!.isNotEmpty) 'r': replyToId,
        if (meta.isNotEmpty) 'm': meta,
        if (fileName != null && fileName!.isNotEmpty) 'fn': fileName,
        if (fileKey != null && fileKey!.isNotEmpty) 'fk': fileKey,
      };

  String encode() => jsonEncode(toJson());

  Uint8List? get fileKeyBytes {
    final raw = fileKey;
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.length == 32 ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Returns null for anything that is not a well-formed payload, so a
  /// half-written or hostile body is never read as a message.
  static EnvelopePayload? parse(String json) {
    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final type = decoded['t'];
    final body = decoded['b'];
    if (type is! String || body is! String) return null;
    final reply = decoded['r'];
    final meta = decoded['m'];
    final fileName = decoded['fn'];
    final fileKey = decoded['fk'];
    return EnvelopePayload(
      type: type,
      body: body,
      replyToId: reply is String ? reply : null,
      meta: meta is Map
          ? Map<String, dynamic>.from(meta)
          : const <String, dynamic>{},
      fileName: fileName is String ? fileName : null,
      fileKey: fileKey is String ? fileKey : null,
    );
  }
}

class MessageEnvelope {
  MessageEnvelope({X25519? x25519, AesGcm? aes, Hkdf? hkdf})
      : _x25519 = x25519 ?? X25519(),
        _aes = aes ?? AesGcm.with256bits(),
        _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final X25519 _x25519;
  final AesGcm _aes;
  final Hkdf _hkdf;

  static const _info = 'chatpro-v1';

  /// X25519(my private, peer public) -> HKDF-SHA256. Symmetric: the sender and
  /// the recipient derive the same key, which is why the sender can still read
  /// their own copy of what they sent.
  Future<SecretKey> sessionKey(Uint8List mySeed, List<int> peerPublic) async {
    final mine = await _x25519.newKeyPairFromSeed(mySeed);
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(peerPublic, type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(
      secretKey: shared,
      info: utf8.encode(_info),
      nonce: const <int>[],
    );
  }

  Future<String> seal(
    String json, {
    required Uint8List mySeed,
    required List<int> peerPublic,
  }) async {
    final key = await sessionKey(mySeed, peerPublic);
    final box = await _aes.encrypt(utf8.encode(json), secretKey: key);
    final bytes = BytesBuilder(copy: false)
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return '$sealedBodyPrefix${base64Encode(bytes.takeBytes())}';
  }

  /// Null when the body is not sealed, was tampered with, or was sealed to a
  /// key this device does not hold. Callers must treat null as unreadable, not
  /// as an empty message.
  Future<String?> open(
    String body, {
    required Uint8List mySeed,
    required List<int> peerPublic,
  }) async {
    if (!isSealedBody(body)) return null;
    try {
      final all = base64Decode(body.substring(sealedBodyPrefix.length));
      if (all.length <= sealedFileNonceLength + 16) return null;
      final nonce = all.sublist(0, 12);
      final mac = Mac(all.sublist(all.length - 16));
      final cipher = all.sublist(12, all.length - 16);
      final key = await sessionKey(mySeed, peerPublic);
      final clear = await _aes.decrypt(
        SecretBox(cipher, nonce: nonce, mac: mac),
        secretKey: key,
      );
      return utf8.decode(clear);
    } catch (_) {
      return null;
    }
  }

  /// Encrypts a whole buffer in 1 MiB chunks. Used for images, voice notes,
  /// stickers and small files.
  Future<Uint8List> encryptBytes(Uint8List clear, Uint8List key) async {
    final rng = Random.secure();
    final baseNonce = Uint8List(sealedFileNonceLength);
    for (var i = 0; i < baseNonce.length; i++) {
      baseNonce[i] = rng.nextInt(256);
    }
    final out = BytesBuilder(copy: false)
      ..add(sealedFileMagic)
      ..add(baseNonce);
    final secret = SecretKey(key);
    var offset = 0;
    var counter = 0;
    do {
      final end = min(offset + sealedFileChunkBytes, clear.length);
      final chunk = Uint8List.sublistView(clear, offset, end);
      final box = await _aes.encrypt(
        chunk,
        secretKey: secret,
        nonce: _chunkNonce(baseNonce, counter),
      );
      final length = ByteData(4)..setUint32(0, box.cipherText.length);
      out
        ..add(length.buffer.asUint8List())
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      offset = end;
      counter++;
    } while (offset < clear.length);
    return out.takeBytes();
  }

  /// Null on a truncated file, a wrong key, or a tampered chunk.
  Future<Uint8List?> decryptBytes(Uint8List sealed, Uint8List key) async {
    try {
      if (sealed.length < sealedFileMagic.length + sealedFileNonceLength) {
        return null;
      }
      for (var i = 0; i < sealedFileMagic.length; i++) {
        if (sealed[i] != sealedFileMagic[i]) return null;
      }
      final baseNonce = sealed.sublist(
        sealedFileMagic.length,
        sealedFileMagic.length + sealedFileNonceLength,
      );
      final secret = SecretKey(key);
      final out = BytesBuilder(copy: false);
      var offset = sealedFileMagic.length + sealedFileNonceLength;
      var counter = 0;
      while (offset < sealed.length) {
        if (offset + 4 > sealed.length) return null;
        final length = ByteData.sublistView(sealed, offset, offset + 4)
            .getUint32(0);
        offset += 4;
        if (length < 16 || offset + length + 16 > sealed.length) return null;
        final cipher = sealed.sublist(offset, offset + length);
        final mac = Mac(sealed.sublist(offset + length, offset + length + 16));
        offset += length + 16;
        final clear = await _aes.decrypt(
          SecretBox(cipher, nonce: _chunkNonce(baseNonce, counter), mac: mac),
          secretKey: secret,
        );
        out.add(clear);
        counter++;
      }
      return out.takeBytes();
    } catch (_) {
      return null;
    }
  }

  /// Streams [source] through the chunk cipher into [target]. Memory stays at
  /// one chunk, so a large video never has to be held whole.
  Future<int> encryptFile(
    File source,
    Uint8List key,
    File target, {
    void Function(int done)? onProgress,
  }) async {
    final rng = Random.secure();
    final baseNonce = Uint8List(sealedFileNonceLength);
    for (var i = 0; i < baseNonce.length; i++) {
      baseNonce[i] = rng.nextInt(256);
    }
    final secret = SecretKey(key);
    final sink = target.openWrite();
    var written = sealedFileMagic.length + sealedFileNonceLength;
    var counter = 0;
    var pending = BytesBuilder(copy: false);
    try {
      sink.add(sealedFileMagic);
      sink.add(baseNonce);
      await for (final chunk in source.openRead()) {
        pending.add(chunk);
        while (pending.length >= sealedFileChunkBytes) {
          final all = pending.takeBytes();
          final take = Uint8List.sublistView(all, 0, sealedFileChunkBytes);
          final rest = Uint8List.sublistView(all, sealedFileChunkBytes);
          written += await _writeChunk(sink, take, secret, baseNonce, counter++);
          pending = BytesBuilder(copy: false)..add(rest);
        }
        onProgress?.call(written);
      }
      final tail = pending.takeBytes();
      if (tail.isNotEmpty) {
        written += await _writeChunk(sink, tail, secret, baseNonce, counter++);
      }
      await sink.flush();
      await sink.close();
      return written;
    } catch (_) {
      await sink.close();
      rethrow;
    }
  }

  Future<int> _writeChunk(
    IOSink sink,
    Uint8List chunk,
    SecretKey key,
    Uint8List baseNonce,
    int counter,
  ) async {
    final box = await _aes.encrypt(
      chunk,
      secretKey: key,
      nonce: _chunkNonce(baseNonce, counter),
    );
    final length = ByteData(4)..setUint32(0, box.cipherText.length);
    sink
      ..add(length.buffer.asUint8List())
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return 4 + box.cipherText.length + box.mac.bytes.length;
  }

  Uint8List _chunkNonce(Uint8List base, int counter) {
    final nonce = Uint8List(12)..setRange(0, 8, base);
    ByteData.sublistView(nonce, 8, 12).setUint32(0, counter);
    return nonce;
  }
}
