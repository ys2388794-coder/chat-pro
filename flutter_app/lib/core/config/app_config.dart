import 'dart:convert';

/// Compile-time configuration injected via `--dart-define` in CI
/// (GitHub Secrets). No secrets are ever hardcoded in source or bundled
/// as plain text beyond these public client identifiers.
class AppConfig {
  /// Clerk publishable key (public client identifier, safe to ship).
  static const clerkPublishableKey =
      String.fromEnvironment('CLERK_PUBLISHABLE_KEY');

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Sentry DSN (public client identifier, safe to ship).
  static const sentryDsn = String.fromEnvironment('SENTRY_DSN');

  /// OneSignal app id (public client identifier, safe to ship). Push is
  /// disabled gracefully when this is empty.
  static const oneSignalAppId = String.fromEnvironment('ONESIGNAL_APP_ID');

  /// Kill switch for the Google button: build with
  /// `--dart-define=GOOGLE_SIGNIN_ENABLED=false` to hide it.
  static const googleSignInEnabled =
      bool.fromEnvironment('GOOGLE_SIGNIN_ENABLED', defaultValue: true);

  static bool get isOneSignalConfigured => oneSignalAppId.isNotEmpty;

  static bool get isClerkConfigured => clerkPublishableKey.isNotEmpty;
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get isSentryConfigured => sentryDsn.isNotEmpty;

  /// Derives the Clerk Frontend API *origin* from the publishable key:
  /// `pk_test_<base64("clerk.example.com$")>` -> `https://clerk.example.com`.
  static String get clerkFrontendApi =>
      frontendApiFromPublishableKey(clerkPublishableKey);

  /// Pure form of [clerkFrontendApi] (testable without env defines).
  static String frontendApiFromPublishableKey(String publishableKey) {
    final encoded = publishableKey
        .replaceFirst(RegExp(r'^pk_(test|live)_'), '')
        .trim();
    if (encoded.isEmpty) return '';
    try {
      var normalized = encoded;
      while (normalized.length % 4 != 0) {
        normalized += '=';
      }
      final decoded = utf8.decode(base64.decode(normalized)).replaceAll('\$', '');
      return 'https://$decoded';
    } catch (_) {
      return '';
    }
  }

  /// The Clerk Frontend API base: FAPI endpoints are mounted under
  /// `/v1` on the Frontend API host (`https://<host>/v1/client/...`).
  /// Calling the bare origin (`https://<host>/client/...`) returns 404.
  static String frontendApiV1FromPublishableKey(String publishableKey) {
    final origin = frontendApiFromPublishableKey(publishableKey);
    return origin.isEmpty ? '' : '$origin/v1';
  }

  /// The browser-facing Account Portal sign-in URL. The Frontend API
  /// host (`<name>.clerk.accounts.dev`) serves only the API and 404s in
  /// a browser; the Account Portal lives at `<name>.accounts.dev`.
  static String accountPortalSignInUrlFromPublishableKey(String publishableKey) {
    final origin = frontendApiFromPublishableKey(publishableKey);
    if (origin.isEmpty) return '';
    final host = Uri.parse(origin)
        .host
        .replaceFirst('.clerk.accounts.dev', '.accounts.dev');
    return 'https://$host/sign-in?redirect_url=chatpro://oauth-callback';
  }
}
