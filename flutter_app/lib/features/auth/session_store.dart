import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One refresh token per account, kept in the device keystore.
///
/// Supabase keeps a single session at a time, and the local account rows are
/// only a UI cache. Without a per-account token, switching accounts on this
/// device would leave the previous account signed out (or, worse, show its
/// cached rows under the new session). This store is what the switcher and the
/// router use to restore the session of the account they switch to.
class AccountSessionStore {
  AccountSessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _prefix = 'chatpro_supabase_refresh_';

  Future<void> save(String uid, String? refreshToken) async {
    if (uid.isEmpty) return;
    try {
      if (refreshToken == null || refreshToken.isEmpty) {
        await _storage.delete(key: '$_prefix$uid');
      } else {
        await _storage.write(key: '$_prefix$uid', value: refreshToken);
      }
    } catch (_) {
      // A keystore failure must not break sign-in; the session still works
      // until the app is killed.
    }
  }

  Future<String?> read(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final value = await _storage.read(key: '$_prefix$uid');
      return (value == null || value.isEmpty) ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String uid) async {
    if (uid.isEmpty) return;
    try {
      await _storage.delete(key: '$_prefix$uid');
    } catch (_) {}
  }
}

final accountSessionStoreProvider =
    Provider<AccountSessionStore>((ref) => AccountSessionStore());
