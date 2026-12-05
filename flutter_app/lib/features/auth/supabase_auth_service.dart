import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/auth/user_friendly_error.dart';
import '../../core/config/app_config.dart';
import '../../core/push/one_signal_service.dart';
import '../../core/supabase/supabase_service.dart';
import 'session_store.dart';

/// The signed-in user. [id] is `auth.uid()` and equals `profiles.id`.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.email,
    this.avatarUrl = '',
  });

  final String id;
  final String username;
  final String displayName;
  final String email;
  final String avatarUrl;
}

/// Result of [SupabaseAuthService.signUp]. [user] is null only when the
/// project still requires email confirmation, in which case
/// [needsVerification] is true and [verify] finishes the sign-up.
class SignUpResult {
  const SignUpResult({this.user, this.needsVerification = false});

  final AuthUser? user;
  final bool needsVerification;
}

/// Authentication on Supabase Auth: email + password, Google (native
/// ID-token exchange, no browser) and an optional email-code path.
///
/// Public surface mirrors what the UI called on the old service:
/// signIn, signUp, startEmailCode, verify, signOut, currentUser.
class SupabaseAuthService {
  SupabaseAuthService(this._supabase, {AccountSessionStore? sessions})
      : _store = sessions ?? AccountSessionStore();

  final SupabaseService _supabase;
  final AccountSessionStore _store;
  GoogleSignIn? _google;
  bool _watchingSessions = false;

  sb.GoTrueClient get _auth => _supabase.client.auth;

  /// Local part of the 3-24 `[a-z0-9_.]` rule. The database enforces the
  /// same rule; this only gives a fast, friendly failure.
  static final RegExp usernameRule = RegExp(r'^[a-z0-9_.]{3,24}$');

  /// The signed-in user from the persisted Supabase session, or null.
  /// Reads only the stored session (no network); profile fields that the
  /// session does not carry come from user metadata.
  AuthUser? get currentUser {
    if (!_supabase.isReady) return null;
    final user = _auth.currentUser;
    return user == null ? null : _fromAuthUser(user);
  }

  /// Waits for Supabase to initialize (which restores the stored session)
  /// and returns the user, or null when signed out. Never throws.
  Future<AuthUser?> restoreSession() async {
    try {
      await _supabase.ensureInitialized();
      _watchSessions();
      final user = currentUser;
      if (user != null) await _rememberSession();
      return user;
    } catch (_) {
      return null;
    }
  }

  /// Keeps the per-account refresh token current: Supabase rotates the token
  /// on every refresh, so a stale copy would fail to restore the account.
  void _watchSessions() {
    if (_watchingSessions || !_supabase.isReady) return;
    _watchingSessions = true;
    _auth.onAuthStateChange.listen((state) {
      final session = state.session;
      if (session != null) {
        unawaited(_store.save(session.user.id, session.refreshToken));
      }
    });
  }

  Future<void> _rememberSession() async {
    final session = _auth.currentSession;
    if (session != null) {
      await _store.save(session.user.id, session.refreshToken);
    }
  }

  /// Makes [uid] the live Supabase session, from the token saved on this
  /// device. Returns false when there is no saved token or it no longer
  /// works, which means the user has to sign in again.
  Future<bool> activateAccount(String uid) async {
    try {
      await _supabase.ensureInitialized();
      if (!_supabase.isReady || uid.isEmpty) return false;
      _watchSessions();
      if (_auth.currentUser?.id == uid) return true;
      final refreshToken = await _store.read(uid);
      if (refreshToken == null) return false;
      final res = await _auth.setSession(refreshToken);
      final user = res.user;
      if (user == null || user.id != uid) return false;
      await _store.save(uid, res.session?.refreshToken ?? refreshToken);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ── Email + password ─────────────────────────────────────────────────────

  /// [identifier] is an email address or a username.
  ///
  /// A username is signed in by the `username-signin` Edge Function: the
  /// server resolves it to the account and returns a session, so no client
  /// can read another user's email. An unknown username and a wrong password
  /// produce the same error.
  Future<AuthUser> signIn({
    required String identifier,
    required String password,
  }) async {
    await _supabase.ensureInitialized();
    _watchSessions();
    final ident = identifier.trim();
    if (!ident.contains('@')) {
      final session = await _signInWithUsername(ident, password);
      if (session == null) throw const AuthFailure('invalid_credentials');
      final user = session.user;
      if (user == null) throw const AuthFailure('invalid_credentials');
      return _finish(user);
    }
    try {
      final res = await _auth.signInWithPassword(email: ident, password: password);
      final user = res.user;
      if (user == null) throw const AuthFailure('invalid_credentials');
      return await _finish(user);
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  /// Server-side username sign-in. Returns null for an unknown username or a
  /// wrong password (the function does not distinguish the two).
  Future<sb.Session?> _signInWithUsername(String username, String password) async {
    final handle = username.toLowerCase().replaceAll(RegExp(r'^@'), '');
    if (!usernameRule.hasMatch(handle)) return null;
    sb.FunctionResponse res;
    try {
      res = await _supabase.client.functions.invoke(
        'username-signin',
        body: {'username': handle, 'password': password},
      );
    } on sb.FunctionException catch (e) {
      if (e.status == 429) throw const AuthFailure('rate_limited');
      if (e.status == 400 || e.status == 401) return null;
      throw const BackendUnavailableException();
    } catch (_) {
      throw const BackendUnavailableException();
    }
    final data = res.data;
    if (data is! Map) return null;
    final refresh = data['refresh_token'];
    if (refresh is! String || refresh.isEmpty) return null;
    try {
      final auth = await _auth.setSession(refresh);
      return auth.session;
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
    String avatar = '',
  }) async {
    await _supabase.ensureInitialized();
    final handle = username.trim().toLowerCase();
    if (!usernameRule.hasMatch(handle)) {
      throw const AuthFailure('form_username_invalid');
    }
    // The trigger enforces uniqueness too; this check only produces a
    // readable message instead of Supabase's generic "database error".
    final available = await usernameAvailable(handle);
    if (!available) {
      throw const AuthFailure('username_taken', '', null, null, 'username');
    }
    try {
      final res = await _auth.signUp(
        email: email.trim(),
        password: password,
        data: {
          'username': handle,
          'display_name': displayName.trim(),
          if (avatar.isNotEmpty) 'avatar': avatar,
        },
      );
      final user = res.user;
      if (user == null) throw const BackendUnavailableException();
      // Supabase hides "email already registered" behind a user with no
      // identities (when confirmation is on) - treat it as a duplicate.
      if ((user.identities ?? const []).isEmpty && res.session == null) {
        throw const AuthFailure('user_already_exists');
      }
      if (res.session == null) {
        return const SignUpResult(needsVerification: true);
      }
      return SignUpResult(user: await _finish(user));
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  // ── Email code (behind a flag: needs working email delivery) ─────────────

  /// Sends a sign-in code to an existing account. Requires custom SMTP;
  /// Supabase's built-in mailer only delivers to project team members.
  Future<void> startEmailCode({required String identifier}) async {
    if (!AppConfig.emailCodeEnabled) {
      throw const UserFacingException(
        english: 'Email codes are not available yet. Please sign in with your password or Google.',
        arabic: 'رموز البريد غير متاحة بعد. سجّل الدخول بكلمة المرور أو جوجل.',
      );
    }
    await _supabase.ensureInitialized();
    final email = identifier.trim();
    if (!email.contains('@')) {
      // A code has to be sent somewhere, and the client can no longer turn a
      // username into an address.
      throw const UserFacingException(
        english: 'Enter your email address to get a sign-in code.',
        arabic: 'أدخل بريدك الإلكتروني للحصول على رمز الدخول.',
      );
    }
    try {
      await _auth.signInWithOtp(email: email, shouldCreateUser: false);
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  /// Completes [startEmailCode] (or an email-confirmation sign-up).
  Future<AuthUser> verify({
    required String email,
    required String code,
    bool signUp = false,
  }) async {
    await _supabase.ensureInitialized();
    try {
      final res = await _auth.verifyOTP(
        email: email.trim(),
        token: code.trim(),
        type: signUp ? sb.OtpType.signup : sb.OtpType.email,
      );
      final user = res.user;
      if (user == null) throw const AuthFailure('otp_expired');
      return await _finish(user);
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  // ── Google (Android, native) ─────────────────────────────────────────────

  /// Returns null when the user closes the Google chooser.
  Future<AuthUser?> signInWithGoogle() async {
    await _supabase.ensureInitialized();
    if (AppConfig.googleWebClientId.isEmpty) {
      throw const AuthFailure('oauth_not_configured');
    }
    final google = _google ??= GoogleSignIn(
      // The *web* client id: its audience is what Supabase verifies.
      serverClientId: AppConfig.googleWebClientId,
      scopes: const ['email', 'profile'],
    );
    try {
      // Always show the chooser so a second account can be picked.
      await google.signOut();
      final account = await google.signIn();
      if (account == null) return null;
      final tokens = await account.authentication;
      final idToken = tokens.idToken;
      if (idToken == null) throw const AuthFailure('oauth_no_id_token');
      final res = await _auth.signInWithIdToken(
        provider: sb.OAuthProvider.google,
        idToken: idToken,
        accessToken: tokens.accessToken,
      );
      final user = res.user;
      if (user == null) throw const AuthFailure('invalid_credentials');
      return await _finish(user);
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  // ── Session ──────────────────────────────────────────────────────────────

  Future<void> signOut({String? uid}) async {
    final id = uid ?? (_supabase.isReady ? _auth.currentUser?.id : null);
    try {
      if (_supabase.isReady) await _auth.signOut();
    } catch (_) {
      // Local sign-out always proceeds.
    }
    if (id != null) await _store.delete(id);
    try {
      await _google?.signOut();
    } catch (_) {}
    // Push identity is best-effort and serialized in its own service.
    await OneSignalService.instance.setIdentity(null);
    await Sentry.configureScope((scope) => scope.setUser(null));
  }

  // ── Directory helpers (database functions, see supabase/sql) ────────────

  Future<bool> usernameAvailable(String username) async {
    final res = await _supabase.client
        .rpc('username_available', params: {'p_username': username});
    return res == true;
  }

  // ── internals ────────────────────────────────────────────────────────────

  /// Reads the profile row the database trigger created and builds the
  /// user. Falls back to metadata if the row is not readable yet.
  Future<AuthUser> _finish(sb.User user) async {
    Map<String, dynamic>? row;
    try {
      row = await _supabase.client
          .from('profiles')
          .select('username, display_name, avatar_url')
          .eq('id', user.id)
          .maybeSingle();
    } catch (_) {}
    final base = _fromAuthUser(user);
    final result = AuthUser(
      id: user.id,
      username: (row?['username'] as String?) ?? base.username,
      displayName: (row?['display_name'] as String?) ?? base.displayName,
      email: base.email,
      avatarUrl: (row?['avatar_url'] as String?) ?? base.avatarUrl,
    );
    await Sentry.configureScope(
        (scope) => scope.setUser(SentryUser(id: result.id)));
    await _rememberSession();
    return result;
  }

  AuthUser _fromAuthUser(sb.User user) {
    final meta = user.userMetadata ?? const <String, dynamic>{};
    String s(String key) => (meta[key] as String?) ?? '';
    final username = s('username');
    final display = s('display_name').isNotEmpty
        ? s('display_name')
        : (s('full_name').isNotEmpty ? s('full_name') : s('name'));
    return AuthUser(
      id: user.id,
      username: username,
      displayName: display.isNotEmpty ? display : username,
      email: user.email ?? '',
      avatarUrl: s('avatar').isNotEmpty ? s('avatar') : s('picture'),
    );
  }

  /// Maps a Supabase error onto the codes `friendlyErrorMessage` knows.
  AuthFailure _failure(sb.AuthException e) {
    final code = (e.code ?? '').toLowerCase();
    final msg = e.message.toLowerCase();
    var mapped = code;
    if (code.isEmpty) {
      if (msg.contains('invalid login')) mapped = 'invalid_credentials';
      if (msg.contains('already registered')) mapped = 'user_already_exists';
    }
    return AuthFailure(
      mapped.isEmpty ? 'auth_error' : mapped,
      e.message,
      e.message,
      int.tryParse(e.statusCode ?? ''),
    );
  }
}

final authServiceProvider = Provider<SupabaseAuthService>((ref) {
  return SupabaseAuthService(
    ref.read(supabaseServiceProvider),
    sessions: ref.read(accountSessionStoreProvider),
  );
});
