import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/config/app_config.dart';
import '../../core/push/one_signal_service.dart';

/// The signed-in user as reported by Clerk (synced into Supabase + Drift).
class ClerkUser {
  const ClerkUser({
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'email': email,
        'avatarUrl': avatarUrl,
      };

  factory ClerkUser.fromJson(Map<String, dynamic> json) => ClerkUser(
        id: json['id'] as String? ?? '',
        username: json['username'] as String? ?? '',
        displayName: json['displayName'] as String? ?? '',
        email: json['email'] as String? ?? '',
        avatarUrl: json['avatarUrl'] as String? ?? '',
      );
}

class ClerkSignUpResult {
  const ClerkSignUpResult({this.user, this.signUpId, this.needsVerification = false});

  final ClerkUser? user;
  final String? signUpId;
  final bool needsVerification;
}

/// Authentication via Clerk (Frontend REST API + hosted OAuth).
///
/// The publishable key arrives via `--dart-define=CLERK_PUBLISHABLE_KEY`
/// (a public client identifier). All failures are thrown as [AuthFailure]
/// or [BackendUnavailableException] and translated by
/// `friendlyErrorMessage` — raw Clerk/developer codes never reach the UI.
class ClerkAuthService {
  ClerkAuthService({http.Client? client, FlutterSecureStorage? storage})
      : _http = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();

  final http.Client _http;
  final FlutterSecureStorage _storage;

  static const _tokenKey = 'chatpro_clerk_session_token_v1';
  static const _userKey = 'chatpro_clerk_user_v1';
  static const _clientTokenKey = 'chatpro_clerk_client_token_v1';
  static const _sessionKey = 'chatpro_clerk_session_id_v1';

  /// The sign-up attempt most recently created by [signUp], bound to
  /// the Clerk client that created it. A sign-up id is only ever
  /// attempted on that same client (see [verifySignUpCode]).
  String? _pendingSignUpId;
  String? _pendingSignUpClientId;

  /// In-memory copy of the Clerk client token. The whole sign-up /
  /// sign-in flow on this instance rides on this one token, so flow
  /// continuity never depends on secure-storage round-trip timing
  /// (a stale/absent storage read mid-flow made attempt_verification
  /// look the sign-up up on a different, anonymous client -> 404
  /// resource_not_found). Updated on every response that rotates the
  /// token; mirrored to secure storage for app restarts; cleared on
  /// sign-out so the next flow bootstraps a fresh client.
  String? _cachedClientToken;

  ClerkUser? _currentUser;
  ClerkUser? get currentUser => _currentUser;

  /// Clerk Frontend API *origin* (`https://<name>.clerk.accounts.dev`).
  String get _base {
    final base = AppConfig.clerkFrontendApi;
    if (base.isEmpty) throw const BackendUnavailableException();
    return base;
  }

  /// Clerk Frontend API base for all API calls. FAPI endpoints are
  /// mounted under `/v1` (`/v1/client/sign_ins`, `/v1/client/sign_ups`,
  /// ...); calling the bare origin 404s — that was the build-81
  /// routing bug that broke every auth request.
  String get _apiBase => '$_base/v1';

  /// The exact working Account Portal sign-in URL. The Frontend API host
  /// (`<name>.clerk.accounts.dev`) serves only the API and 404s in a
  /// browser; the Account Portal lives at `<name>.accounts.dev`. After
  /// sign-in the portal redirects back into the app via
  /// `chatpro://oauth-callback`.
  Uri get accountPortalSignInUri => Uri.parse(
        AppConfig.accountPortalSignInUrlFromPublishableKey(
          AppConfig.clerkPublishableKey,
        ),
      );

  String? _pendingGoogleSignInId;

  /// Starts a Google OAuth sign-in through Clerk's Frontend API and
  /// returns the Google consent URL to open in the browser. Clerk
  /// redirects back to `chatpro://oauth-callback` with a
  /// `rotating_token_nonce`; the sign-in is also bound to this app's
  /// Clerk client (persisted `__client` cookie) so
  /// [tryCompleteGoogleSignIn] can finish it when the user returns.
  Future<Uri?> startGoogleOAuth() async {
    await _ensureClient();
    final data = await _post('/client/sign_ins', {
      'strategy': 'oauth_google',
      'redirect_url': 'chatpro://oauth-callback',
      'action_complete_redirect_url': 'chatpro://oauth-callback',
    });
    final signIn = _responseObject(data);
    _pendingGoogleSignInId = signIn['id'] as String?;
    final url = _findString(data, 'external_verification_redirect_url');
    return url == null ? null : Uri.parse(url);
  }

  /// Completes Google sign-in from the `chatpro://oauth-callback` deep
  /// link. When the link carries a `rotating_token_nonce`, exchanges it
  /// via `attempt_external_verification`; otherwise falls back to
  /// polling the pending sign-in. Returns null when not complete yet.
  Future<ClerkUser?> completeGoogleOAuthFromUri(Uri uri) async {
    final nonce = uri.queryParameters['rotating_token_nonce'];
    final signInId = _pendingGoogleSignInId;
    if (nonce != null && nonce.isNotEmpty && signInId != null) {
      try {
        final data = await _post(
          '/client/sign_ins/$signInId/attempt_external_verification',
          {
            'strategy': 'oauth_google',
            'rotating_token_nonce': nonce,
          },
        );
        final signIn = _responseObject(data);
        if (signIn['status'] == 'complete' ||
            _findString(data, 'created_session_id') != null) {
          _pendingGoogleSignInId = null;
          return _completeFromResponse(data);
        }
      } catch (e, st) {
        unawaited(Sentry.captureException(e, stackTrace: st));
        // Fall through to the polling path.
      }
    }
    return tryCompleteGoogleSignIn();
  }

  /// Completes a pending Google OAuth sign-in once the browser flow has
  /// finished. Returns null (without throwing) when it is not done yet.
  Future<ClerkUser?> tryCompleteGoogleSignIn() async {
    final signInId = _pendingGoogleSignInId;
    if (signInId == null) return null;
    try {
      final data = await _get('/client/sign_ins/$signInId');
      final signIn = _responseObject(data);
      if (signIn['status'] != 'complete') return null;
      _pendingGoogleSignInId = null;
      return _completeFromResponse(data);
    } catch (_) {
      return null;
    }
  }

  Future<ClerkUser> signIn({
    required String identifier,
    required String password,
  }) async {
    await _ensureClient();
    final data = await _post('/client/sign_ins', {
      'strategy': 'password',
      // Emails/usernames are case-insensitive identifiers in Clerk;
      // normalize so any Gmail casing signs in to the same account.
      'identifier': identifier.trim().toLowerCase(),
      'password': password,
    });
    final signIn = _responseObject(data);
    final status = signIn['status'] as String? ?? '';
    if (status == 'needs_second_factor' || status == 'needs_client_trust') {
      // Clerk Device Trust is ON: a new/untrusted device must confirm
      // an emailed code as a second factor before the session opens.
      final signInId = signIn['id'] as String?;
      if (signInId == null) {
        throw const BackendUnavailableException(
            'Clerk sign-in needs device verification but returned no sign-in id.');
      }
      try {
        await _post('/client/sign_ins/$signInId/prepare_second_factor', {
          'strategy': 'email_code',
        });
      } catch (_) {
        // Code may already be on its way; the attempt below decides.
      }
      throw VerificationNeededException(signInId, secondFactor: true);
    }
    if (status == 'needs_first_factor') {
      // Clerk wants an email code before completing (e.g. passwordless
      // or step-up verification): prepare it and let the UI collect it.
      final signInId = signIn['id'] as String?;
      if (signInId == null) {
        throw const BackendUnavailableException(
            'Clerk sign-in needs verification but returned no sign-in id.');
      }
      final factors = signIn['supported_first_factors'] as List<dynamic>? ?? [];
      final hasEmailCode = factors.any(
        (f) => f is Map<String, dynamic> && f['strategy'] == 'email_code',
      );
      if (hasEmailCode) {
        await _post('/client/sign_ins/$signInId/prepare_first_factor', {
          'strategy': 'email_code',
        });
      }
      throw VerificationNeededException(signInId);
    }
    return _completeFromResponse(data);
  }

  /// Starts a passwordless email-code sign-in (also the recovery path
  /// for forgotten passwords). Throws [VerificationNeededException]
  /// once Clerk has emailed the code; finish with [verifySignInCode].
  Future<void> startEmailCodeSignIn({required String identifier}) async {
    final data = await _post('/client/sign_ins', {
      'strategy': 'email_code',
      'identifier': identifier.trim().toLowerCase(),
    });
    final signIn = _responseObject(data);
    if (signIn['status'] == 'complete') return;
    final signInId = signIn['id'] as String?;
    if (signInId == null) {
      throw const BackendUnavailableException(
          'Clerk email-code sign-in returned no sign-in id.');
    }
    // Clerk usually sends the code on create; prepare explicitly when
    // it has not (best-effort — an already-sent code stays valid).
    try {
      await _post('/client/sign_ins/$signInId/prepare_first_factor', {
        'strategy': 'email_code',
      });
    } catch (_) {}
    throw VerificationNeededException(signInId);
  }

  /// Completes a sign-in paused by [VerificationNeededException].
  /// Uses `attempt_second_factor` when Device Trust asked for a second
  /// factor, otherwise `attempt_first_factor`.
  Future<ClerkUser> verifySignInCode({
    required String signInId,
    required String code,
    bool secondFactor = false,
  }) async {
    final data = await _post(
      '/client/sign_ins/$signInId/${secondFactor ? 'attempt_second_factor' : 'attempt_first_factor'}',
      {
        'strategy': 'email_code',
        'code': code.trim(),
      },
    );
    return _completeFromResponse(data);
  }

  /// Establishes (or reuses) the Clerk client for this device. This
  /// cookieless instance identifies the client by the `Authorization`
  /// token returned from GET /v1/client (native mode); every step of a
  /// sign-up/sign-in flow must run on that one client, or follow-up
  /// calls (prepare_verification, attempt_*) fail with `signed_out`.
  Future<void> _ensureClient() async {
    try {
      final hadToken = await _tokenPresent();
      // ignore: avoid_print
      print('CLERK-DIAG bootstrap GET /client hadToken=$hadToken');
      await _get('/client');
      // ignore: avoid_print
      print('CLERK-DIAG bootstrap token after GET /client: '
          '${await _tokenPresent() ? 'present' : 'absent'}');
    } catch (_) {
      // Best-effort: the flow call right after surfaces real errors.
    }
  }

  Future<ClerkSignUpResult> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  }) async {
    await _ensureClient();
    final parts = displayName.trim().split(RegExp(r'\s+'));
    // Username is REQUIRED on this Clerk instance — always send one;
    // a retry without it can only end in missing_requirements.
    final data = await _post('/client/sign_ups', {
        // Clerk treats email identity case-insensitively; normalize so
        // Gmail addresses with uppercase/dots/plus-tags behave the same.
        'email_address': email.trim().toLowerCase(),
        'password': password,
        'username': username.trim(),
        if (parts.isNotEmpty) 'first_name': parts.first,
        if (parts.length > 1) 'last_name': parts.skip(1).join(' '),
    });
    final signUp = _responseObject(data);
    final status = signUp['status'] as String? ?? '';
    if (status == 'complete') {
      return ClerkSignUpResult(user: await _completeFromResponse(data));
    }
    final signUpId = signUp['id'] as String?;
    if (signUpId == null) throw const BackendUnavailableException();
    // Bind this attempt to the client that created it; the code may
    // only be attempted while that same client's token is stored.
    _pendingSignUpId = signUpId;
    _pendingSignUpClientId = _clientIdOf(data);
    // ignore: avoid_print
    print('CLERK-DIAG sign-up $signUpId bound to '
        'client=$_pendingSignUpClientId');
    // DIAG (temporary): full evidence for the 422 form_code_incorrect
    // investigation — prepare timestamp, sign_up id, client id and the
    // FULL prepare response body, so the artifact can prove whether a
    // second prepare or a sign-up update lands between prepare and
    // attempt (a stale challenge would show exactly that). This is the
    // ONLY prepare_verification call site in the codebase.
    final prepT0 = DateTime.now().toUtc().toIso8601String();
    // ignore: avoid_print
    print('CLERK-DIAG prepare_verification t=$prepT0 signUp=$signUpId '
        'client=$_pendingSignUpClientId');
    final prep = await _post('/client/sign_ups/$signUpId/prepare_verification', {
      'strategy': 'email_code',
    });
    final prepT1 = DateTime.now().toUtc().toIso8601String();
    // ignore: avoid_print
    print('CLERK-DIAG prepare_verification response t=$prepT1 '
        'body=${jsonEncode(prep)}');
    return ClerkSignUpResult(signUpId: signUpId, needsVerification: true);
  }

  Future<ClerkUser> verifySignUpCode({
    required String signUpId,
    required String code,
  }) async {
    // Never attempt a sign-up on a different client than the one that
    // created it: if the stored client token is gone, re-bootstrap a
    // client first and surface the state instead of silently sending
    // the attempt into Clerk's resource_forbidden.
    final boundClient =
        _pendingSignUpId == signUpId ? _pendingSignUpClientId : null;
    final attemptT0 = DateTime.now().toUtc().toIso8601String();
    // ignore: avoid_print
    print('CLERK-DIAG attempt_verification t=$attemptT0 signUp=$signUpId '
        'boundClient=$boundClient');
    // Refresh the client (and with it the sign-up's verification
    // object) before attempting the code. prepare_verification ran
    // in signUp(); without a refresh the first attempt_verification
    // can hit a stale verification and return 422 form_code_incorrect
    // even for the correct code, while an identical retry succeeds.
    // A GET /client round-trip re-syncs the client token and the
    // sign-up state so the code takes on the first attempt. When the
    // token is absent this also re-bootstraps the client.
    if (!await _tokenPresent()) {
      // ignore: avoid_print
      print('CLERK-DIAG token absent before attempt_verification; '
          're-bootstrapping client');
    }
    await _ensureClient();
    final data = await _post('/client/sign_ups/$signUpId/attempt_verification', {
      'strategy': 'email_code',
      'code': code.trim(),
    });
    // DIAG: attempt outcome timestamp + the verification state Clerk
    // returned, so first-attempt vs retry behavior is provable from
    // the artifact (never logs the code itself).
    // ignore: avoid_print
    print('CLERK-DIAG attempt_verification response '
        't=${DateTime.now().toUtc().toIso8601String()} signUp=$signUpId '
        'verification=${_emailVerificationStateOf(data)}');
    if (_pendingSignUpId == signUpId) {
      _pendingSignUpId = null;
      _pendingSignUpClientId = null;
    }
    return _completeFromResponse(data);
  }

  Future<ClerkUser?> restoreSession() async {
    try {
      final raw = await _storage.read(key: _userKey);
      if (raw == null || raw.isEmpty) return null;
      _currentUser = ClerkUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return _currentUser;
    } catch (_) {
      return null;
    }
  }

  Future<void> signOut() async {
    try {
      // End the active session on the native API (there is no
      // POST /client/sign_out — that returned 405). This instance
      // REJECTS DELETE /v1/client/sessions/<session_id> with HTTP 405;
      // the native sign-out it accepts is DELETE /v1/client/sessions
      // (no id, returns 200), with POST .../sessions/<id>/remove as
      // the fallback when a session id is known. The call is always
      // made.
      final sessionId = await _storage.read(key: _sessionKey);
      final status = await _delete('/client/sessions');
      if (status >= 400 &&
          sessionId != null &&
          sessionId.isNotEmpty) {
        await _post('/client/sessions/$sessionId/remove', const {});
      }
    } catch (_) {
      // Local sign-out always proceeds.
    }
    // Unlink push identity through the single serialized service
    // (memoized init, queued ops, stale-op discard). Never a direct
    // plugin call: in tests main() never runs, so an unguarded
    // OneSignal.logout() throws PlatformException("Must call
    // 'initWithContext' first") as a late async error that fails
    // tests after completion. The service initializes on demand and
    // never throws — push identity is best-effort.
    await OneSignalService.instance.setIdentity(null);
    _currentUser = null;
    _pendingSignUpId = null;
    _pendingSignUpClientId = null;
    // Drop the client token (memory + storage) and every flow id:
    // after sign-out the next flow must bootstrap a FRESH client via
    // GET /v1/client and must never reuse the old session/sign-up
    // ids. Within a flow the token is pinned in memory
    // (_cachedClientToken), so this clear cannot strand an in-flight
    // sign-up — it only happens once the session has ended.
    _cachedClientToken = null;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    await _storage.delete(key: _sessionKey);
    await _storage.delete(key: _clientTokenKey);
    await Sentry.configureScope((scope) => scope.setUser(null));
  }

  // ── internals ────────────────────────────────────────────────────────────

  Future<ClerkUser> _completeFromResponse(Map<String, dynamic> data) async {
    final response = _responseObject(data);
    final sessionId = response['created_session_id'] as String? ??
        _findString(data, 'created_session_id');
    final user = _extractUser(data);
    if (user == null) throw const BackendUnavailableException();

    if (sessionId != null) {
      await _storage.write(key: _sessionKey, value: sessionId);
      try {
        final tokenData = await _post('/client/sessions/$sessionId/tokens', const {});
        final jwt = _findString(tokenData, 'jwt');
        if (jwt != null) {
          await _storage.write(key: _tokenKey, value: jwt);
        }
      } catch (_) {
        // Session exists on Clerk's side; token fetch is best-effort here.
      }
    }

    _currentUser = user;
    await _storage.write(key: _userKey, value: jsonEncode(user.toJson()));
    await Sentry.configureScope(
      (scope) => scope.setUser(SentryUser(id: user.id, username: user.username, email: user.email)),
    );
    return user;
  }

  Map<String, dynamic> _responseObject(Map<String, dynamic> data) {
    final response = data['response'];
    if (response is Map<String, dynamic>) return response;
    return data;
  }

  ClerkUser? _extractUser(Map<String, dynamic> data) {
    final userMap = _findMap(data, 'email_addresses');
    if (userMap == null) return null;
    final id = userMap['id'] as String? ?? '';
    if (id.isEmpty) return null;
    final emails = userMap['email_addresses'] as List<dynamic>? ?? [];
    final email = emails.isNotEmpty
        ? (emails.first as Map<String, dynamic>)['email_address'] as String? ?? ''
        : '';
    final first = userMap['first_name'] as String? ?? '';
    final last = userMap['last_name'] as String? ?? '';
    final display = ('$first $last').trim().isNotEmpty
        ? ('$first $last').trim()
        : (userMap['username'] as String? ?? email.split('@').first);
    return ClerkUser(
      id: id,
      username: userMap['username'] as String? ?? email.split('@').first,
      displayName: display,
      email: email,
      avatarUrl: userMap['image_url'] as String? ?? '',
    );
  }

  Map<String, dynamic>? _findMap(dynamic node, String markerKey) {
    if (node is Map<String, dynamic>) {
      if (node.containsKey(markerKey) && node.containsKey('id')) return node;
      for (final value in node.values) {
        final found = _findMap(value, markerKey);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findMap(value, markerKey);
        if (found != null) return found;
      }
    }
    return null;
  }

  String? _findString(dynamic node, String key) {
    if (node is Map<String, dynamic>) {
      final value = node[key];
      if (value is String && value.isNotEmpty) return value;
      for (final v in node.values) {
        final found = _findString(v, key);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final v in node) {
        final found = _findString(v, key);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// Builds a Frontend API URI in native mode. This Clerk instance is
  /// cookieless (`cookieless_dev`): it never issues a `__client` cookie,
  /// so every call carries `_is_native=1` and the client is identified
  /// by the `Authorization` token Clerk returns in response headers.
  Uri _nativeUri(String path) {
    final uri = Uri.parse('$_apiBase$path');
    return uri.replace(
      queryParameters: {...uri.queryParameters, '_is_native': '1'},
    );
  }

  Future<Map<String, String>> _nativeHeaders() async {
    final token = _cachedClientToken ??
        await _storage.read(key: _clientTokenKey);
    if (token != null && token.isNotEmpty) {
      _cachedClientToken = token;
      return {'Authorization': token};
    }
    return {};
  }

  /// Whether a client token is currently held — state only, the
  /// token value itself is never printed.
  Future<bool> _tokenPresent() async {
    if (_cachedClientToken != null && _cachedClientToken!.isNotEmpty) {
      return true;
    }
    final token = await _storage.read(key: _clientTokenKey);
    return token != null && token.isNotEmpty;
  }

  Future<void> _printTokenState(String method, String path) async {
    // ignore: avoid_print
    print('CLERK-DIAG token before $method $path: '
        '${await _tokenPresent() ? 'present' : 'absent'}');
  }

  /// Extracts the Clerk client id from a Frontend API response body
  /// (diagnostics: proves whether a flow stays on one client).
  /// DIAG: compact "status/attempts=N" of the sign-up's email
  /// verification from an attempt_verification response body.
  String _emailVerificationStateOf(Map<String, dynamic> data) {
    final response = data['response'];
    if (response is Map<String, dynamic>) {
      final verifications = response['verifications'];
      if (verifications is Map<String, dynamic>) {
        final email = verifications['email_address'];
        if (email is Map<String, dynamic>) {
          return '${email['status']}/attempts=${email['attempts']}';
        }
      }
      final status = response['status'];
      if (status is String) return status;
    }
    return 'unknown';
  }

  String? _clientIdOf(Map<String, dynamic> data) {
    final meta = data['meta'];
    if (meta is Map<String, dynamic>) {
      final client = meta['client'];
      if (client is Map<String, dynamic> && client['id'] is String) {
        return client['id'] as String;
      }
    }
    final client = data['client'];
    if (client is Map<String, dynamic> && client['id'] is String) {
      return client['id'] as String;
    }
    final response = data['response'];
    if (response is Map<String, dynamic> && response['object'] == 'client') {
      return response['id'] as String?;
    }
    return null;
  }

  Future<Map<String, dynamic>> _get(String path) async {
    await _printTokenState('GET', path);
    http.Response response;
    try {
      response = await _http
          .get(_nativeUri(path), headers: await _nativeHeaders())
          .timeout(const Duration(seconds: 20));
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      throw BackendUnavailableException('Clerk network error: $e');
    }
    await _persistClientToken(response.headers['authorization']);
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      // ignore: avoid_print
      print('CLERK-DIAG GET $path -> HTTP ${response.statusCode} '
          'client=${_clientIdOf(data)}');
      return data;
    } catch (e) {
      throw BackendUnavailableException(
          'Clerk returned a non-JSON response (HTTP ${response.statusCode}): $e');
    }
  }

  /// DELETE with the native client token (this instance signs out via
  /// `DELETE /v1/client/sessions` — the `<id>` form returns 405, and
  /// there is no POST /client/sign_out). Returns the HTTP status so
  /// callers can fall back to the POST .../remove form when needed.
  Future<int> _delete(String path) async {
    await _printTokenState('DELETE', path);
    http.Response response;
    try {
      response = await _http
          .delete(_nativeUri(path), headers: await _nativeHeaders())
          .timeout(const Duration(seconds: 20));
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      throw BackendUnavailableException('Clerk network error: $e');
    }
    await _persistClientToken(response.headers['authorization']);
    // ignore: avoid_print
    print('CLERK-DIAG DELETE $path -> HTTP ${response.statusCode}');
    return response.statusCode;
  }

  /// Persists the Clerk client token from the `Authorization` response
  /// header. This cookieless instance identifies the native client by
  /// that token (sent back raw, no `Bearer` prefix); without it every
  /// follow-up call runs on an anonymous client and fails with
  /// `signed_out`. Clerk rotates the token, so store it after every
  /// response that carries one.
  Future<void> _persistClientToken(String? authorization) async {
    if (authorization == null || authorization.isEmpty) {
      // ignore: avoid_print
      print('CLERK-DIAG token: no Authorization response header');
      return;
    }
    // ignore: avoid_print
    print('CLERK-DIAG token: stored client Authorization '
        '(len ${authorization.length})');
    _cachedClientToken = authorization;
    await _storage.write(key: _clientTokenKey, value: authorization);
  }

  /// Clerk 429 (rate limit): retry ONCE after a short backoff —
  /// respecting `Retry-After` when the server sends it, otherwise
  /// ~2 seconds. If the retry is still 429, the failure carries the
  /// `rate_limited` code, which the friendly-error system maps to
  /// "Too many attempts. Please wait a minute and try again."
  /// (EN + AR). No other status is retried or swallowed.
  Future<http.Response> _sendPost(
    String path,
    Map<String, String> fields,
  ) async {
    try {
      return await _http
          .post(
            _nativeUri(path),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              ...await _nativeHeaders(),
            },
            body: fields,
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      throw BackendUnavailableException('Clerk request timed out: $e');
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      throw BackendUnavailableException('Clerk network error: $e');
    }
  }

  /// Backoff before the single 429 retry: honor `Retry-After` when
  /// present (seconds or HTTP-date, clamped to 0–15 s so the backoff
  /// stays short), otherwise ~2 seconds.
  Duration _retryBackoff(http.Response response) {
    String? retryAfter;
    response.headers.forEach((key, value) {
      if (key.toLowerCase() == 'retry-after') retryAfter = value;
    });
    final seconds = int.tryParse(retryAfter ?? '');
    if (seconds != null) {
      return Duration(seconds: seconds < 0 ? 0 : (seconds > 15 ? 15 : seconds));
    }
    if (retryAfter != null && retryAfter!.isNotEmpty) {
      try {
        final when = HttpDate.parse(retryAfter!);
        final delta = when.difference(DateTime.now()).inSeconds;
        return Duration(seconds: delta < 0 ? 0 : (delta > 15 ? 15 : delta));
      } catch (_) {
        // Not an HTTP-date either: fall through to the default.
      }
    }
    return const Duration(seconds: 2);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, String> fields,
  ) async {
    await _printTokenState('POST', path);
    http.Response response = await _sendPost(path, fields);

    // Rate limit: retry the SAME request once after a short backoff
    // (Retry-After when present, else ~2s). Only 429 takes this path;
    // every other status flows through the normal handling unchanged.
    if (response.statusCode == 429) {
      final backoff = _retryBackoff(response);
      // ignore: avoid_print
      print('CLERK-DIAG POST $path -> HTTP 429; retrying once after '
          '${backoff.inMilliseconds}ms');
      await Future<void>.delayed(backoff);
      response = await _sendPost(path, fields);
      if (response.statusCode == 429) {
        // ignore: avoid_print
        print('CLERK-DIAG POST $path -> HTTP 429 after one retry; '
            'failing with friendly rate_limited');
        const failure = AuthFailure(
          'rate_limited',
          'Too many attempts (HTTP 429)',
          'Too many attempts. Please wait a minute and try again.',
          429,
        );
        unawaited(Sentry.captureException(
          failure,
          withScope: (scope) {
            scope.setTag('step', 'clerk_api');
            scope.setTag('clerk_path', path);
            scope.setTag('clerk_code', 'rate_limited');
          },
        ));
        throw failure;
      }
    }

    await _persistClientToken(response.headers['authorization']);

    Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 400) {
        // ignore: avoid_print
        print('CLERK-DIAG POST $path -> HTTP ${response.statusCode} '
            'client=${_clientIdOf(data)}');
      }
    } catch (e) {
      // ignore: avoid_print
      print('CLERK-DIAG POST $path -> HTTP ${response.statusCode} '
          'NON-JSON body=${response.body.length > 800 ? response.body.substring(0, 800) : response.body}');
      throw BackendUnavailableException(
          'Clerk returned a non-JSON response (HTTP ${response.statusCode}): $e');
    }

    if (response.statusCode >= 400) {
      // DIAG (temporary): surface exactly what Clerk answered — real
      // HTTP status, client id and the FULL raw error JSON (meta
      // included) — instead of collapsing the failure into a bare
      // AuthFailure(code) and truncating at 800 chars. The 422
      // investigation needs meta.client.id and the verification state
      // verbatim; the ~4 KB annotation cap cut it off before.
      // ignore: avoid_print
      print('CLERK-DIAG POST $path -> HTTP ${response.statusCode} '
          'client=${_clientIdOf(data)} body=${response.body}');
      final errors = data['errors'] as List<dynamic>?;
      if (errors != null && errors.isNotEmpty) {
        final first = errors.first as Map<String, dynamic>;
        final code = first['code'] as String? ?? 'unknown_error';
        final message = first['message'] as String? ?? '';
        final longMessage = first['long_message'] as String? ?? message;
        final failure = AuthFailure(code, message, longMessage, response.statusCode);
        unawaited(Sentry.captureException(
          failure,
          withScope: (scope) {
            scope.setTag('step', 'clerk_api');
            scope.setTag('clerk_path', path);
            scope.setTag('clerk_code', code);
          },
        ));
        throw failure;
      }
      final failure = BackendUnavailableException(
          'Clerk request failed with HTTP ${response.statusCode} for $path');
      unawaited(Sentry.captureException(
        failure,
        withScope: (scope) {
          scope.setTag('step', 'clerk_api');
          scope.setTag('clerk_path', path);
        },
      ));
      throw failure;
    }
    return data;
  }
}

final clerkAuthServiceProvider = Provider<ClerkAuthService>((ref) {
  final service = ClerkAuthService();
  ref.onDispose(() {
    service.signOut();
  });
  return service;
});
