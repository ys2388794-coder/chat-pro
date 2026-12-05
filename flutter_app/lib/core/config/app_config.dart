/// Compile-time configuration injected via `--dart-define` in CI
/// (GitHub Secrets). No secrets are ever hardcoded in source or bundled
/// as plain text beyond these public client identifiers.
class AppConfig {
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

  /// Google *web* OAuth client id (public identifier). It is the
  /// `serverClientId` of native Google sign-in and must be the same client
  /// that is enabled in Supabase -> Auth -> Providers -> Google.
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// The email-code sign-in path. Off by default: it needs custom SMTP,
  /// which needs a domain. Build with `--dart-define=EMAIL_CODE_ENABLED=true`.
  static const emailCodeEnabled =
      bool.fromEnvironment('EMAIL_CODE_ENABLED', defaultValue: false);

  /// The deep link Supabase Auth sends the browser back to. This exact
  /// string lives in three places and they must never drift: here, the
  /// intent-filter in the generated AndroidManifest (added by
  /// .github/workflows/build_apk.yml), and Authentication -> URL
  /// Configuration -> Redirect URLs in the project.
  static const oauthRedirectUrl = 'chatpro://login-callback';

  static bool get isOneSignalConfigured => oneSignalAppId.isNotEmpty;

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get isSentryConfigured => sentryDsn.isNotEmpty;
}
