import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:otp/otp.dart';

/// Handles App Master PIN/Password, OS Biometric Authentication, Locked Chats unlock state,
/// and Offline TOTP 2FA (RFC 6238) stored locally in Keystore/Keychain.
class SecurityService {
  SecurityService({
    FlutterSecureStorage? storage,
    LocalAuthentication? localAuth,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _localAuth = localAuth ?? LocalAuthentication();

  final FlutterSecureStorage _storage;
  final LocalAuthentication _localAuth;

  static const _pinHashKey = 'chatpro_master_pin_hash_v1';
  static const _pinSaltKey = 'chatpro_master_pin_salt_v1';
  static const _biometricEnabledKey = 'chatpro_biometric_enabled_v1';
  static const _totpSecretPrefix = 'chatpro_totp_secret_';
  static const _totpRecoveryPrefix = 'chatpro_totp_recovery_';

  // ─────────────────────────── MASTER PIN / PASSWORD ───────────────────────────

  Future<bool> hasMasterPin() async {
    final hash = await _storage.read(key: _pinHashKey);
    return hash != null && hash.isNotEmpty;
  }

  Future<void> setMasterPin(String pinOrPassword) async {
    final clean = pinOrPassword.trim();
    if (clean.length < 4) {
      throw ArgumentError('PIN or password must be at least 4 characters.');
    }
    final rng = Random.secure();
    final saltBytes = Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
    final saltB64 = base64Encode(saltBytes);
    final hash = _derivePinHash(clean, saltB64);

    await _storage.write(key: _pinSaltKey, value: saltB64);
    await _storage.write(key: _pinHashKey, value: hash);
  }

  Future<bool> verifyMasterPin(String candidate) async {
    final storedHash = await _storage.read(key: _pinHashKey);
    final salt = await _storage.read(key: _pinSaltKey);
    if (storedHash == null || salt == null) return true;
    final candidateHash = _derivePinHash(candidate.trim(), salt);
    return _constantTimeEquals(storedHash, candidateHash);
  }

  Future<void> clearMasterPin() async {
    await _storage.delete(key: _pinHashKey);
    await _storage.delete(key: _pinSaltKey);
    await _storage.delete(key: _biometricEnabledKey);
  }

  String _derivePinHash(String secret, String salt) {
    var digest = sha256.convert(utf8.encode('$salt:$secret')).bytes;
    for (var i = 0; i < 10000; i++) {
      digest = sha256.convert([...digest, ...utf8.encode(salt)]).bytes;
    }
    return base64Encode(digest);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  // ─────────────────────────── BIOMETRIC AUTH ───────────────────────────

  Future<bool> isBiometricAvailable() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      return canCheck || isSupported;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isBiometricEnabled() async {
    final v = await _storage.read(key: _biometricEnabledKey);
    return v == 'true';
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _storage.write(key: _biometricEnabledKey, value: enabled ? 'true' : 'false');
  }

  Future<bool> authenticateBiometric({String reason = 'Unlock Chat Pro'}) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  // ─────────────────────────── OFFLINE TOTP 2FA ───────────────────────────

  /// Generates a 160-bit Base32 TOTP secret on-device (zero SMS cost).
  String generateTotpSecret() {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final rng = Random.secure();
    return List.generate(32, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
  }

  String buildOtpAuthUri({
    required String secret,
    required String accountLabel,
    String issuer = 'ChatPro',
  }) {
    final encodedIssuer = Uri.encodeComponent(issuer);
    final encodedLabel = Uri.encodeComponent(accountLabel);
    return 'otpauth://totp/$encodedIssuer:$encodedLabel?secret=$secret&issuer=$encodedIssuer&algorithm=SHA1&digits=6&period=30';
  }

  bool verifyTotpCode(String secret, String code) {
    final cleanCode = code.replaceAll(RegExp(r'\s+'), '');
    if (cleanCode.length != 6) return false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // Allow +- 30 second clock drift window
    for (final offset in [-30000, 0, 30000]) {
      final expected = OTP.generateTOTPCodeString(
        secret,
        nowMs + offset,
        length: 6,
        interval: 30,
        algorithm: Algorithm.SHA1,
        isGoogle: true,
      );
      if (_constantTimeEquals(expected, cleanCode)) return true;
    }
    return false;
  }

  Future<void> saveTotpSecret(String uid, String secret) =>
      _storage.write(key: '$_totpSecretPrefix$uid', value: secret);

  Future<String?> getTotpSecret(String uid) =>
      _storage.read(key: '$_totpSecretPrefix$uid');

  Future<bool> hasTotp(String uid) async {
    final secret = await getTotpSecret(uid);
    return secret != null && secret.isNotEmpty;
  }

  Future<void> disableTotp(String uid) async {
    await _storage.delete(key: '$_totpSecretPrefix$uid');
    await _storage.delete(key: '$_totpRecoveryPrefix$uid');
  }

  // ──────────────────────── TOTP RECOVERY CODES ────────────────────────
  //
  // Two-step verification that can lock someone out of their own account is
  // worse than none, so a secret is only worth storing next to a way back in.
  // Two exist: the app master PIN (Security page) can switch two-step off from
  // the unlock challenge, and these one-time codes are accepted in place of
  // the authenticator. Only hashes are kept — the plaintext is shown once.

  Future<List<String>> createTotpRecoveryCodes(String uid, {int count = 8}) async {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    final codes = <String>[];
    for (var i = 0; i < count; i++) {
      final raw = List.generate(8, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
      codes.add('${raw.substring(0, 4)}-${raw.substring(4)}');
    }
    final hashes = codes.map(_hashRecoveryCode).toList();
    await _storage.write(key: '$_totpRecoveryPrefix$uid', value: jsonEncode(hashes));
    return codes;
  }

  Future<List<String>> _recoveryHashes(String uid) async {
    final raw = await _storage.read(key: '$_totpRecoveryPrefix$uid');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((e) => '$e').toList();
    } catch (_) {
      return const [];
    }
  }

  Future<int> totpRecoveryCodesRemaining(String uid) async =>
      (await _recoveryHashes(uid)).length;

  /// Accepts one saved recovery code and burns it: each code works once.
  Future<bool> verifyTotpRecoveryCode(String uid, String code) async {
    final hashes = await _recoveryHashes(uid);
    if (hashes.isEmpty) return false;
    final target = _hashRecoveryCode(code);
    var matched = -1;
    for (var i = 0; i < hashes.length; i++) {
      if (_constantTimeEquals(hashes[i], target)) matched = i;
    }
    if (matched < 0) return false;
    final remaining = [...hashes]..removeAt(matched);
    await _storage.write(key: '$_totpRecoveryPrefix$uid', value: jsonEncode(remaining));
    return true;
  }

  /// The single entry point the unlock challenge uses: a 6-digit authenticator
  /// code checked against the stored secret, or a saved recovery code.
  Future<bool> verifySecondFactor(String uid, String code) async {
    final clean = code.replaceAll(RegExp(r'[\s-]+'), '');
    if (clean.isEmpty) return false;
    final secret = await getTotpSecret(uid);
    if (secret != null && secret.isNotEmpty && RegExp(r'^\d{6}$').hasMatch(clean)) {
      if (verifyTotpCode(secret, clean)) return true;
    }
    if (clean.length < 8) return false;
    return verifyTotpRecoveryCode(uid, clean);
  }

  String _hashRecoveryCode(String code) {
    final clean = code.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();
    return base64Encode(sha256.convert(utf8.encode('chatpro-recovery:$clean')).bytes);
  }
}

/// Tracks unlocked state for the app and individual locked conversations during the session.
class SessionLockNotifier extends StateNotifier<SessionLockState> {
  SessionLockNotifier(this._security) : super(const SessionLockState(isChecking: true)) {
    _init();
  }

  final SecurityService _security;

  Future<void> _init() async {
    try {
      final hasPin = await _security
          .hasMasterPin()
          .timeout(const Duration(seconds: 6));
      state = SessionLockState(
        isChecking: false,
        isAppLocked: hasPin,
        unlockedChatIds: const {},
      );
    } catch (error) {
      debugPrint('Secure storage initialization failed: $error');
      state = const SessionLockState(
        isChecking: false,
        isAppLocked: true,
        initializationError: 'Secure storage could not be opened on this device.',
      );
    }
  }

  Future<void> retryInitialization() async {
    state = const SessionLockState(isChecking: true);
    await _init();
  }

  Future<bool> unlockAppWithPin(String pin) async {
    final ok = await _security.verifyMasterPin(pin);
    if (ok) {
      state = state.copyWith(isAppLocked: false);
    }
    return ok;
  }

  Future<bool> unlockAppWithBiometrics() async {
    final ok = await _security.authenticateBiometric(reason: 'Unlock Chat Pro');
    if (ok) {
      state = state.copyWith(isAppLocked: false);
    }
    return ok;
  }

  void lockAppNow() {
    state = state.copyWith(isAppLocked: true, unlockedChatIds: const {});
  }

  void markChatUnlocked(String conversationId) {
    state = state.copyWith(
      unlockedChatIds: {...state.unlockedChatIds, conversationId},
    );
  }

  void lockAllChats() {
    state = state.copyWith(unlockedChatIds: const {});
  }
}

class SessionLockState {
  const SessionLockState({
    this.isChecking = false,
    this.isAppLocked = false,
    this.unlockedChatIds = const {},
    this.initializationError,
  });

  final bool isChecking;
  final bool isAppLocked;
  final Set<String> unlockedChatIds;
  final String? initializationError;

  SessionLockState copyWith({
    bool? isChecking,
    bool? isAppLocked,
    Set<String>? unlockedChatIds,
    String? initializationError,
    bool clearInitializationError = false,
  }) {
    return SessionLockState(
      isChecking: isChecking ?? this.isChecking,
      isAppLocked: isAppLocked ?? this.isAppLocked,
      unlockedChatIds: unlockedChatIds ?? this.unlockedChatIds,
      initializationError: clearInitializationError
          ? null
          : initializationError ?? this.initializationError,
    );
  }
}

final securityServiceProvider = Provider<SecurityService>((ref) => SecurityService());

final sessionLockProvider = StateNotifierProvider<SessionLockNotifier, SessionLockState>((ref) {
  return SessionLockNotifier(ref.watch(securityServiceProvider));
});
