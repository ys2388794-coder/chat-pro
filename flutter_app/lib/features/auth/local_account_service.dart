import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/crypto/e2ee_service.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart' show e2eeServiceProvider;

/// Creates (or re-enters) a fully offline Local Account.
///
/// The profile lives only on this device: an encrypted Drift row made active
/// via [AccountsDao.upsertAndActivate], the device E2EE identity key from
/// secure storage, and a stable local uid remembered in secure storage so
/// returning users re-enter the same profile. No server is contacted, which
/// makes this the seamless fallback whenever cloud sign-in is unavailable.
class LocalAccountService {
  LocalAccountService({
    required AppDatabase db,
    required E2eeService e2ee,
    FlutterSecureStorage? storage,
  })  : _db = db,
        _e2ee = e2ee,
        _storage = storage ?? const FlutterSecureStorage();

  final AppDatabase _db;
  final E2eeService _e2ee;
  final FlutterSecureStorage _storage;

  static const _localUidKey = 'chatpro_local_account_uid_v1';
  static const _authModeKey = 'auth_mode';

  Future<void> createOrEnterLocalAccount({
    required String displayName,
    required String username,
    required String avatar,
  }) async {
    final publicKey = await _e2ee.ensureIdentity();

    final cleanDisplay = displayName.trim().isEmpty ? 'Chat Pro User' : displayName.trim();
    var handle = username
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^@'), '')
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    if (handle.length < 3) {
      handle = 'local_user';
    }
    if (handle.length > 24) handle = handle.substring(0, 24);

    var uid = await _storage.read(key: _localUidKey);
    if (uid == null || uid.isEmpty) {
      uid = 'local_${const Uuid().v4()}';
      await _storage.write(key: _localUidKey, value: uid);
    }

    await _db.settingsDao.setString(_authModeKey, 'local');
    await _db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion(
        uid: Value(uid),
        email: const Value(''),
        username: Value(handle),
        displayName: Value(cleanDisplay),
        avatar: Value(avatar),
        publicKey: Value(publicKey),
      ),
    );
  }
}

final localAccountServiceProvider = Provider<LocalAccountService>((ref) {
  return LocalAccountService(
    db: ref.watch(appDatabaseProvider),
    e2ee: ref.watch(e2eeServiceProvider),
  );
});
