import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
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

  /// True between opening the browser for OAuth and the session arriving
  /// back through the deep link. Only a round trip this app started may
  /// drive the UI; a session restored from storage never does.
  bool _oauthPending = false;

  /// True once a reset link has landed back in the app with a session.
  /// Sticky on purpose: the deep link can arrive before any screen is
  /// listening, and the new-password screen must still open.
  bool _recoveryPending = false;

  final StreamController<void> _recoveries = StreamController<void>.broadcast();

  /// Emits each time a password-reset link comes back into the app. The
  /// sign-in screen opens the new-password step when it hears this, and also
  /// checks [recoveryPending] on first build for a link that arrived earlier.
  Stream<void> get recoverySessions => _recoveries.stream;

  bool get recoveryPending => _recoveryPending;

  /// The shortest password the server accepts. The form checks it first so
  /// the answer comes without a round trip.
  static const int minPasswordLength = 8;

  final StreamController<AuthUser> _oauthUsers =
      StreamController<AuthUser>.broadcast();

  /// Emits once each time a browser OAuth round trip lands back in the app
  /// with a live session, so the screen that started it can finish the
  /// sign-in it opened.
  Stream<AuthUser> get oauthSessions => _oauthUsers.stream;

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
      if (session == null) return;
      unawaited(_store.save(session.user.id, session.refreshToken));
      // The deep link came back: supabase_flutter has already exchanged the
      // PKCE code and stored the session by the time this fires, so all that
      // is left is to tell the screen that opened the browser.
      if (state.event == sb.AuthChangeEvent.passwordRecovery) {
        _recoveryPending = true;
        if (!_recoveries.isClosed) _recoveries.add(null);
        return;
      }
      if (_oauthPending && state.event == sb.AuthChangeEvent.signedIn) {
        _oauthPending = false;
        unawaited(_finish(session.user).then((user) {
          if (!_oauthUsers.isClosed) _oauthUsers.add(user);
        }).catchError((Object error, StackTrace stackTrace) {
          debugPrint('OAuth session could not be finished: $error / $stackTrace');
        }));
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
      // Session.user is non-null; a missing session is the only failure case.
      return _finish(session.user);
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

  // ── Password reset ──────────────────────────────────────────────────────

  /// Asks the auth server to email a reset link.
  ///
  /// Completes normally whether or not the address belongs to an account: the
  /// server answers the same way for both on purpose, so this screen can never
  /// be used to find out who has an account here. The screen's copy says the
  /// same thing for the same reason.
  Future<void> sendPasswordReset(String email) async {
    await _supabase.ensureInitialized();
    final address = email.trim();
    if (!address.contains('@') || !address.contains('.')) {
      throw const AuthFailure('form_email_invalid');
    }
    try {
      await _auth.resetPasswordForEmail(
        address,
        redirectTo: AppConfig.oauthRedirectUrl,
      );
    } on sb.AuthException catch (e) {
      throw _failure(e);
    } on BackendUnavailableException {
      rethrow;
    } catch (_) {
      throw const BackendUnavailableException();
    }
  }

  /// Sets the new password on the session the reset link established.
  ///
  /// Throws `reset_link_expired` when there is no recovery session: the link
  /// was used already, expired, or opened on another device.
  Future<void> updatePassword(String password) async {
    await _supabase.ensureInitialized();
    if (!_recoveryPending && _auth.currentSession == null) {
      throw const AuthFailure('reset_link_expired');
    }
    if (password.length < minPasswordLength) {
      throw const AuthFailure('weak_password');
    }
    try {
      await _auth.updateUser(sb.UserAttributes(password: password));
      _recoveryPending = false;
    } on sb.AuthException catch (e) {
      throw _failure(e);
    }
  }

  /// Turns the recovery session into a normal signed-in session, so the app
  /// opens on the user's own data once the new password is saved.
  Future<AuthUser?> completeRecovery() async {
    final user = _auth.currentUser;
    _recoveryPending = false;
    if (user == null) return null;
    return _finish(user);
  }

  /// Drops a pending reset the user backed out of, so it does not reopen.
  void discardRecovery() {
    _recoveryPending = false;
  }

  // ── Google (browser OAuth: the sign-in path the app uses) ───────────────

  /// Opens Google's sign-in page in the system browser. Nothing returns from
  /// here: the session comes back through [AppConfig.oauthRedirectUrl] and is
  /// delivered on [oauthSessions].
  ///
  /// supabase_flutter keeps the PKCE verifier and listens for the incoming
  /// link itself, so there is no code exchange to write by hand.
  Future<void> signInWithOAuthBrowser() async {
    await _supabase.ensureInitialized();
    _watchSessions();
    _oauthPending = true;
    try {
      final launched = await _auth.signInWithOAuth(
        sb.OAuthProvider.google,
        redirectTo: AppConfig.oauthRedirectUrl,
        authScreenLaunchMode: sb.LaunchMode.externalApplication,
        // drive.appdata is the app-private folder only: the backup lives in
        // the person's own Drive, and this app can touch nothing else there.
        scopes: 'email profile https://www.googleapis.com/auth/drive.appdata',
        queryParams: const {'access_type': 'offline', 'prompt': 'consent'},
      );
      if (!launched) {
        _oauthPending = false;
        throw const UserFacingException(
          english:
              'The browser could not be opened. Check that a browser is installed and try again.',
          arabic: 'تعذّر فتح المتصفح. تأكد من وجود متصفح ثم حاول مرة أخرى.',
        );
      }
    } catch (_) {
      _oauthPending = false;
      rethrow;
    }
  }

  // ── Google (Android, native) ─────────────────────────────────────────────

  /// Returns null when the user closes the Google chooser.
  ///
  /// DEAD CODE: the app now signs in through the browser
  /// ([signInWithOAuthBrowser]). Kept so its removal is a separate,
  /// reviewable change; nothing calls it.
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

  /// Sets the username on the signed-in user's own profile row.
  ///
  /// Returns null on success, or a code the UI can translate:
  /// `username_invalid`, `username_taken`, `not_signed_in`, `username_failed`.
  Future<String?> claimUsername(String username) async {
    final handle = username.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
    if (!usernameRule.hasMatch(handle)) return 'username_invalid';
    final user = _auth.currentUser;
    if (user == null) return 'not_signed_in';
    try {
      if (!await usernameAvailable(handle)) return 'username_taken';
      await _supabase.client
          .from('profiles')
          .update({'username': handle}).eq('id', user.id);
      return null;
    } catch (_) {
      return 'username_failed';
    }
  }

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
          .from('profiles_public')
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
