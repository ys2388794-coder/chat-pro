import 'dart:async';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('friendlyErrorMessage', () {
    test('backend-unavailable shows its exact reason, never a catch-all', () {
      final withReason = friendlyErrorMessage(
        const BackendUnavailableException(
          'Auth network error: SocketException: failed host lookup',
        ),
        isArabic: false,
      );
      // Network failures map to the friendly offline message (EN/AR).
      expect(withReason, contains('offline'));
      expect(
        withReason,
        isNot(contains('Cloud service is currently unavailable')),
      );

      final bare = friendlyErrorMessage(
        const BackendUnavailableException(),
        isArabic: false,
      );
      expect(bare, contains('not configured'));
      expect(bare, isNot(contains('Cloud service is currently unavailable')));
    });

    test('unmapped Auth API error is shown verbatim with HTTP status', () {
      final msg = friendlyErrorMessage(
        const AuthFailure(
          'some_unmapped_error',
          'Something odd.',
          'Auth said something unusual.',
          422,
        ),
        isArabic: false,
      );
      expect(msg, 'Auth said something unusual. (HTTP 422)');
    });

    test('known Auth codes map to friendly messages even with API text', () {
      final msg = friendlyErrorMessage(
        const AuthFailure(
          'form_password_incorrect',
          'Password is incorrect.',
          'Your password was incorrect. Please try again.',
          422,
        ),
        isArabic: false,
      );
      expect(msg, contains('Incorrect email or password'));
    });

    test('maps Auth wrong-password code when no API message is attached', () {
      final msg = friendlyErrorMessage(
        const AuthFailure('form_password_incorrect'),
        isArabic: false,
      );
      expect(msg, contains('Incorrect email or password'));
      expect(msg, isNot(contains('form_password_incorrect')));
    });

    test('maps Auth duplicate identifier to sign-in guidance (AR)', () {
      final msg = friendlyErrorMessage(
        const AuthFailure('form_identifier_exists'),
        isArabic: true,
      );
      expect(msg, contains('مسجل بالفعل'));
    });

    test('unknown errors surface the exact exception text', () {
      expect(
        friendlyErrorMessage(TimeoutException('slow'), isArabic: false),
        contains('timed out'),
      );
      final generic = friendlyErrorMessage(
        StateError('weird internals'),
        isArabic: false,
      );
      expect(generic, contains('weird internals'));
      expect(generic, isNot(contains('Something went wrong')));
    });

    test('UserFacingException passes through per-locale', () {
      const e = UserFacingException(english: 'Hello', arabic: 'مرحباً');
      expect(friendlyErrorMessage(e, isArabic: false), 'Hello');
      expect(friendlyErrorMessage(e, isArabic: true), 'مرحباً');
    });
  });

  test('a release build never shows a technical reason or an env-var name', () {
    final previous = showTechnicalErrors;
    showTechnicalErrors = false;
    addTearDown(() => showTechnicalErrors = previous);

    final backend = friendlyErrorMessage(
      const BackendUnavailableException(
        'Supabase fetchMessages failed: SocketException',
      ),
      isArabic: false,
    );
    expect(backend, isNot(contains('SocketException')));
    expect(backend, isNot(contains('SUPABASE_URL')));

    final unknown = friendlyErrorMessage(
      StateError('type Null is not a subtype'),
      isArabic: false,
    );
    expect(unknown, isNot(contains('StateError')));
    expect(unknown, isNot(contains('subtype')));

    final arabic = friendlyErrorMessage(StateError('boom'), isArabic: true);
    expect(arabic, 'حصلت مشكلة غير متوقعة. حاول مرة أخرى.');
  });
}
