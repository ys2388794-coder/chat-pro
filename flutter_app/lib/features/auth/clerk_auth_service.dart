import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/config/app_config.dart';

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
  static const _cookieKey = 'chatpro_clerk_client_cookie_v1';

  ClerkUser? _currentUser;
  ClerkUser? get currentUser => _currentUser;

  String get _base {
    final base = AppConfig.clerkFrontendApi;
    if (base.isEmpty) throw const BackendUnavailableException();
    return base;
  }

  /// Clerk hosted sign-in page (fallback for Google OAuth via Clerk).
  Uri get hostedSignInUri => Uri.parse('$_base/sign-in');

  String? _pendingGoogleSignInId;

  /// Starts a Google OAuth sign-in through Clerk's Frontend API and
  /// returns the Google consent URL to open in the browser. The sign-in
  /// is bound to this app's Clerk client (persisted cookie), so
  /// [tryCompleteGoogleSignIn] can finish it when the user returns.
  Future<Uri?> startGoogleOAuth() async {
    final data = await _post('/client/sign_ins', {
      'strategy': 'oauth_google',
      'redirect_url': '$_base/v1/oauth_callback',
      'action_complete_redirect_url': '$_base/sign-in',
    });
    final signIn = _responseObject(data);
    _pendingGoogleSignInId = signIn['id'] as String?;
    final url = _findString(data, 'external_verification_redirect_url');
    return url == null ? null : Uri.parse(url);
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
    final data = await _post('/client/sign_ins', {
      'strategy': 'password',
      'identifier': identifier.trim(),
      'password': password,
    });
    return _completeFromResponse(data);
  }

  Future<ClerkSignUpResult> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  }) async {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    final data = await _post('/client/sign_ups', {
      'email_address': email.trim(),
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
    await _post('/client/sign_ups/$signUpId/prepare_verification', {
      'strategy': 'email_code',
    });
    return ClerkSignUpResult(signUpId: signUpId, needsVerification: true);
  }

  Future<ClerkUser> verifySignUpCode({
    required String signUpId,
    required String code,
  }) async {
    final data = await _post('/client/sign_ups/$signUpId/attempt_verification', {
      'strategy': 'email_code',
      'code': code.trim(),
    });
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
      await _post('/client/sign_out', const {});
    } catch (_) {
      // Local sign-out always proceeds.
    }
    try {
      OneSignal.logout();
    } catch (_) {}
    _currentUser = null;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    await _storage.delete(key: _cookieKey);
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

  Future<Map<String, dynamic>> _get(String path) async {
    final cookie = await _storage.read(key: _cookieKey);
    http.Response response;
    try {
      response = await _http.get(
        Uri.parse('$_base$path'),
        headers: {
          if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
        },
      ).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const BackendUnavailableException();
    }
    final setCookie = response.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      await _storage.write(key: _cookieKey, value: setCookie.split(';').first);
    }
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const BackendUnavailableException();
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, String> fields,
  ) async {
    final cookie = await _storage.read(key: _cookieKey);
    http.Response response;
    try {
      response = await _http
          .post(
            Uri.parse('$_base$path'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
            },
            body: fields,
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const BackendUnavailableException();
    } catch (_) {
      throw const BackendUnavailableException();
    }

    final setCookie = response.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      await _storage.write(key: _cookieKey, value: setCookie.split(';').first);
    }

    Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const BackendUnavailableException();
    }

    if (response.statusCode >= 400) {
      final errors = data['errors'] as List<dynamic>?;
      if (errors != null && errors.isNotEmpty) {
        final first = errors.first as Map<String, dynamic>;
        final code = first['code'] as String? ?? 'unknown_error';
        final message = first['message'] as String? ?? '';
        throw AuthFailure(code, message);
      }
      throw const BackendUnavailableException();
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
