import 'dart:async';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/firebase/firebase_bootstrap.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('friendlyErrorMessage', () {
    test('maps [core/no-app] to the cloud-unavailable message, never raw', () {
      final en = friendlyErrorMessage(
        Exception('[core/no-app] No Firebase App has been created'),
        isArabic: false,
      );
      final ar = friendlyErrorMessage(
        const CloudUnavailableException(),
        isArabic: true,
      );
      expect(en, contains('Cloud service is currently unavailable'));
      expect(en, isNot(contains('[core/no-app]')));
      expect(ar, contains('الخدمة السحابية'));
    });

    test('maps Google ApiException: 10 to the configuration message', () {
      final msg = friendlyErrorMessage(
        PlatformException(
          code: 'sign_in_failed',
          message: 'com.google.android.gms.common.api.ApiException: 10',
        ),
        isArabic: false,
      );
      expect(msg, contains('Google Sign-In is currently being configured'));
      expect(msg, isNot(contains('ApiException')));
    });

    test('maps permission-denied to offline-mode entry message', () {
      final msg = friendlyErrorMessage(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
        isArabic: false,
      );
      expect(msg, contains('Entering offline mode'));
      expect(
        isPermissionDeniedError(
          FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
        ),
        isTrue,
      );
    });

    test('maps credential and registration codes to everyday language', () {
      expect(
        friendlyErrorMessage(
          FirebaseException(plugin: 'firebase_auth', code: 'invalid-credential'),
          isArabic: false,
        ),
        contains('Incorrect email or password'),
      );
      expect(
        friendlyErrorMessage(
          FirebaseException(plugin: 'firebase_auth', code: 'email-already-in-use'),
          isArabic: true,
        ),
        contains('مسجل بالفعل'),
      );
    });

    test('maps timeouts to cloud-unavailable and unknowns to a calm generic', () {
      expect(
        friendlyErrorMessage(TimeoutException('slow'), isArabic: false),
        contains('currently unavailable'),
      );
      final generic = friendlyErrorMessage(StateError('weird internals'), isArabic: false);
      expect(generic, contains('Something went wrong'));
      expect(generic, isNot(contains('Bad state')));
    });
  });
}
