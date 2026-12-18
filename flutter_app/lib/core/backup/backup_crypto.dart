import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../crypto/message_envelope.dart';

/// Passphrase-based encryption for the Drive backup.
///
/// The key is derived on the device from something only the user knows, so
/// neither the server nor Google can open a backup. Losing the passphrase
/// loses the backup: there is deliberately no recovery path, because any
/// recovery path is a key the server would have to hold.
///
/// File layout:
///   "CPBK1"   5 bytes
///   uint16    salt length
///   salt      random, per backup
///   sealed    AES-256-GCM, chunked (the same cipher as sealed attachments)
const List<int> backupEnvelopeMagic = <int>[0x43, 0x50, 0x42, 0x4B, 0x31]; // "CPBK1"
const int backupSaltLength = 16;

/// Deliberately slow: 210k PBKDF2-SHA256 rounds costs about a second on a
/// phone and multiplies the cost of guessing a passphrase offline.
const int backupPbkdf2Iterations = 210000;

class BackupCrypto {
  BackupCrypto({Pbkdf2? pbkdf2, MessageEnvelope? envelope})
      : _pbkdf2 = pbkdf2 ??
            Pbkdf2(
              macAlgorithm: Hmac.sha256(),
              iterations: backupPbkdf2Iterations,
              bits: 256,
            ),
        _envelope = envelope ?? MessageEnvelope();

  final Pbkdf2 _pbkdf2;
  final MessageEnvelope _envelope;

  Future<Uint8List> deriveKey(String passphrase, List<int> salt) async {
    final key = await _pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    final bytes = await key.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// Encrypts [payload] under [passphrase] and returns the file to upload.
  Future<Uint8List> seal(Uint8List payload, String passphrase) async {
    final salt = _randomBytes(backupSaltLength);
    final key = await deriveKey(passphrase, salt);
    final sealed = await _envelope.encryptBytes(payload, key);
    final length = ByteData(2)..setUint16(0, salt.length);
    final out = BytesBuilder(copy: false)
      ..add(backupEnvelopeMagic)
      ..add(length.buffer.asUint8List())
      ..add(salt)
      ..add(sealed);
    return out.takeBytes();
  }

  /// Null for a wrong passphrase, a tampered file, or a file that is not a
  /// backup. Callers must treat null as "cannot open", never as empty.
  Future<Uint8List?> open(Uint8List file, String passphrase) async {
    try {
      if (file.length < backupEnvelopeMagic.length + 2) return null;
      for (var i = 0; i < backupEnvelopeMagic.length; i++) {
        if (file[i] != backupEnvelopeMagic[i]) return null;
      }
      final start = backupEnvelopeMagic.length;
      final saltLength = ByteData.sublistView(file, start, start + 2).getUint16(0);
      if (saltLength < 8 || saltLength > 64) return null;
      final salt = file.sublist(start + 2, start + 2 + saltLength);
      final sealed = Uint8List.sublistView(file, start + 2 + saltLength);
      final key = await deriveKey(passphrase, salt);
      return await _envelope.decryptBytes(sealed, key);
    } catch (_) {
      return null;
    }
  }

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (var i = 0; i < out.length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }
}
