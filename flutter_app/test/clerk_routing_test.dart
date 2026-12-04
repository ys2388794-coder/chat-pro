import 'package:chat_pro/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression tests for the Clerk Frontend API vs Account Portal host
/// routing bug observed on build-81:
///  - API calls must go to `https://<name>.clerk.accounts.dev/v1/...`
///    (the bare origin 404s — FAPI is mounted under `/v1`).
///  - Browser flows must go to `https://<name>.accounts.dev/sign-in`
///    (the `.clerk.accounts.dev` host serves only the API and 404s in
///    a browser).
void main() {
  group('Clerk host routing', () {
    // Real-shaped development publishable key for
    // easy-monitor-6539.clerk.accounts.dev
    // (base64 of "easy-monitor-6539.clerk.accounts.dev$").
    const publishableKey =
        'pk_test_ZWFzeS1tb25pdG9yLTY1MzkuY2xlcmsuYWNjb3VudHMuZGV2JA';

    test('derives the Frontend API origin from the publishable key', () {
      expect(
        AppConfig.frontendApiFromPublishableKey(publishableKey),
        'https://easy-monitor-6539.clerk.accounts.dev',
      );
    });

    test('API calls are routed under /v1 on the Frontend API host', () {
      final apiBase = AppConfig.frontendApiV1FromPublishableKey(publishableKey);
      expect(apiBase, 'https://easy-monitor-6539.clerk.accounts.dev/v1');
      // Endpoints used by ClerkAuthService:
      expect('$apiBase/client/sign_ins',
          'https://easy-monitor-6539.clerk.accounts.dev/v1/client/sign_ins');
      expect('$apiBase/client/sign_ups',
          'https://easy-monitor-6539.clerk.accounts.dev/v1/client/sign_ups');
    });

    test('browser sign-in goes to the Account Portal host, never the API host', () {
      final url = AppConfig.accountPortalSignInUrlFromPublishableKey(publishableKey);
      expect(
        url,
        'https://easy-monitor-6539.accounts.dev/sign-in?redirect_url=chatpro://oauth-callback',
      );
      expect(url, isNot(contains('.clerk.accounts.dev')));
    });

    test('empty or malformed keys yield empty routes (safe fallback)', () {
      expect(AppConfig.frontendApiFromPublishableKey(''), '');
      expect(AppConfig.frontendApiV1FromPublishableKey(''), '');
      expect(AppConfig.accountPortalSignInUrlFromPublishableKey(''), '');
      expect(AppConfig.frontendApiFromPublishableKey('pk_test_!!!'), '');
    });
  });
}
