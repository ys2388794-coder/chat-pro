import 'dart:async';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('friendlyErrorMessage', () {
    test('maps backend-unavailable to the cloud message, never raw', () {
      final en = friendlyErrorMessage(
        const BackendUnavailableException(),
        isArabic: false,
      );
      final ar = friendlyErrorMessage(
        const BackendUnavailableException(),
        isArabic: true,
      );
      expect(en, contains('unavailable'));
      expect(en, isNot(contains('Exception')));
      expect(ar, contains('تعذّر الاتصال'));
    });

    test('maps Clerk wrong-password code to everyday language', () {
      final msg = friendlyErrorMessage(
        const AuthFailure('form_password_incorrect'),
        isArabic: false,
      );
      expect(msg, contains('Incorrect email or password'));
      expect(msg, isNot(contains('form_password_incorrect')));
    });

    test('maps Clerk duplicate identifier to sign-in guidance (AR)', () {
      final msg = friendlyErrorMessage(
        const AuthFailure('form_identifier_exists'),
        isArabic: true,
      );
      expect(msg, contains('مسجل بالفعل'));
    });

    test('maps timeouts and network errors without leaking internals', () {
      expect(
        friendlyErrorMessage(TimeoutException('slow'), isArabic: false),
        contains('unavailable'),
      );
      final generic = friendlyErrorMessage(StateError('weird internals'), isArabic: false);
      expect(generic, contains('Something went wrong'));
      expect(generic, isNot(contains('Bad state')));
    });

    test('UserFacingException passes through per-locale', () {
      const e = UserFacingException(english: 'Hello', arabic: 'مرحباً');
      expect(friendlyErrorMessage(e, isArabic: false), 'Hello');
      expect(friendlyErrorMessage(e, isArabic: true), 'مرحباً');
    });
  });
}
