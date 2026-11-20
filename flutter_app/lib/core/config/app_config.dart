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

  static bool get isOneSignalConfigured => oneSignalAppId.isNotEmpty;

  static bool get isClerkConfigured => clerkPublishableKey.isNotEmpty;
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get isSentryConfigured => sentryDsn.isNotEmpty;

  /// Derives the Clerk Frontend API origin from the publishable key:
  /// `pk_test_<base64("clerk.example.com$")>` -> `https://clerk.example.com`.
  static String get clerkFrontendApi {
    final encoded = clerkPublishableKey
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
}
