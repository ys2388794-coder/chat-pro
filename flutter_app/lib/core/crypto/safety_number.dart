import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// A safety number for a conversation: 60 digits in 12 groups of five,
/// derived from both parties' X25519 public keys.
///
/// The existing E2eeService already does the encryption (X25519 shared secret,
/// HKDF-SHA256, AES-256-GCM). What it never had was a way to tell whether the
/// key it derived belongs to the person you think you are talking to. The
/// safety number is that check: both sides compute the same digits from the
/// same two public keys, so reading them aloud or scanning them out of band
/// catches a substituted key.
///
/// The keys are sorted before hashing so the digits do not depend on who asks,
/// and a version tag keeps a future format change from silently comparing
/// against old digits.
class SafetyNumber {
  const SafetyNumber._();

  static const String version = 'SN1';

  /// Returns the digits, grouped for reading: `12345 67890 ...`.
  static Future<String> forPublicKeys(
    List<int> myPublicKey,
    List<int> peerPublicKey,
  ) async {
    final a = List<int>.from(myPublicKey);
    final b = List<int>.from(peerPublicKey);
    final ordered = _compare(a, b) <= 0 ? [a, b] : [b, a];
    final digest = await Sha256().hash([
      ...'$version|chat-pro'.codeUnits,
      ...ordered[0],
      ...ordered[1],
    ]);
    final raw = StringBuffer();
    for (var i = 0; i < 30; i++) {
      raw.write(digest.bytes[i].toString().padLeft(3, '0'));
    }
    final digits = raw.toString();
    return [
      for (var i = 0; i < 12; i++) digits.substring(i * 5, i * 5 + 5),
    ].join(' ');
  }

  /// Compares two safety numbers the way the verification screen does.
  static bool matches(String a, String b) =>
      _normalise(a) == _normalise(b) && _normalise(a).length == 60;

  static String _normalise(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static int _compare(List<int> a, List<int> b) {
    final n = math.min(a.length, b.length);
    for (var i = 0; i < n; i++) {
      if (a[i] != b[i]) return a[i] - b[i];
    }
    return a.length - b.length;
  }

  /// Convenience for the verification screen: derives from keypairs.
  static Future<String> forKeyPairs(
    SimpleKeyPair mine,
    SimplePublicKey peer,
  ) async {
    final myPublic = await mine.extractPublicKey();
    return forPublicKeys(myPublic.bytes, peer.bytes);
  }

  /// Base64-free byte form, for storing a verified number next to a thread.
  static Uint8List digitsAsBytes(String formatted) =>
      Uint8List.fromList(_normalise(formatted).codeUnits);
}
