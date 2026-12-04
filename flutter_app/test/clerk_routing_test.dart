import 'package:chat_pro/core/auth/user_friendly_error.dart';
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

    test('REST base for this instance is the /v1 Frontend API', () {
      expect(
        AppConfig.frontendApiV1FromPublishableKey(publishableKey),
        'https://easy-monitor-6539.clerk.accounts.dev/v1',
      );
    });

    test('empty or malformed keys yield empty routes (safe fallback)', () {
      expect(AppConfig.frontendApiFromPublishableKey(''), '');
      expect(AppConfig.frontendApiV1FromPublishableKey(''), '');
      expect(AppConfig.accountPortalSignInUrlFromPublishableKey(''), '');
      expect(AppConfig.frontendApiFromPublishableKey('pk_test_!!!'), '');
    });
  });

  group('friendly auth/network error mapping (EN + AR)', () {
    String en(Object e) => friendlyErrorMessage(e, isArabic: false);
    String ar(Object e) => friendlyErrorMessage(e, isArabic: true);

    test('short password (Clerk minimum 8)', () {
      const e = AuthFailure('form_password_length_too_short');
      expect(en(e), contains('at least 8 characters'));
      expect(ar(e), contains('8 أحرف على الأقل'));
    });

    test('breached / compromised password is rejected with guidance', () {
      const e = AuthFailure(
        'form_password_pwned',
        'Password has been pwned.',
        'This password has appeared in a data breach.',
        422,
      );
      expect(en(e), contains('data breach'));
      expect(en(e), contains('different password'));
      expect(ar(e), contains('تسريب بيانات'));
    });

    test('email already used', () {
      const e = AuthFailure('form_identifier_exists');
      expect(en(e), contains('already registered'));
      expect(ar(e), contains('مسجل بالفعل'));
    });

    test('wrong verification code', () {
      const e = AuthFailure('form_code_incorrect');
      expect(en(e), contains('incorrect'));
      expect(ar(e), contains('غير صحيح'));
    });

    test('expired verification code', () {
      const e = AuthFailure('form_code_expired');
      expect(en(e), contains('expired'));
      expect(ar(e), contains('انتهت صلاحية'));
    });

    test('offline / network failure', () {
      const e = BackendUnavailableException(
          'Clerk network error: SocketException: failed host lookup');
      expect(en(e), contains('offline'));
      expect(ar(e), contains('غير متصل'));
    });

    test('rate limits', () {
      const e = AuthFailure('too_many_requests');
      expect(en(e), contains('Too many attempts'));
      expect(en(e), contains('wait a minute'));
      expect(ar(e), contains('محاولات كثيرة'));
      expect(ar(e), contains('دقيقة'));
    });

    test('Clerk 429 after one retry maps to the wait-a-minute message', () {
      // Exactly what ClerkAuthService throws when a 429 persists after
      // the single automatic retry (rate_limited + HTTP 429).
      const e = AuthFailure(
        'rate_limited',
        'Too many attempts (HTTP 429)',
        'Too many attempts. Please wait a minute and try again.',
        429,
      );
      expect(en(e), contains('Too many attempts'));
      expect(en(e), contains('wait a minute'));
      expect(ar(e), contains('محاولات كثيرة'));
      expect(ar(e), contains('دقيقة'));
      expect(e.httpStatus, 429);
    });

    test('429 detail text also matches the rate-limit branch', () {
      // Belt-and-braces: even if Clerk itself returns a 429-shaped
      // code through the normal error path, the mapping still hits.
      const e = AuthFailure('too_many_attempts', '', null, 429);
      expect(en(e), contains('Too many attempts'));
      expect(ar(e), contains('محاولات كثيرة'));
    });

    test('unmapped Clerk errors stay verbatim with HTTP status', () {
      const e = AuthFailure('brand_new_code', 'x', 'Clerk long message.', 400);
      expect(en(e), 'Clerk long message. (HTTP 400)');
    });
  });
}
