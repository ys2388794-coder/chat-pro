import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';

import '../firebase/firebase_bootstrap.dart';

/// An error whose message is already written for everyday users.
/// The UI picks the English or Arabic text based on the active locale.
class UserFacingException implements Exception {
  const UserFacingException({required this.english, required this.arabic});

  final String english;
  final String arabic;

  String messageFor(bool isArabic) => isArabic ? arabic : english;

  @override
  String toString() => english;
}

/// Whether [error] means the cloud profile sync was refused
/// (`permission-denied`). In that case the account itself is valid and the
/// app should keep going in offline/local mode instead of scaring the user.
bool isPermissionDeniedError(Object error) {
  final text = _searchableText(error);
  return text.contains('permission-denied') || text.contains('permission_denied');
}

/// Translates any auth/cloud failure into a polite, everyday message.
///
/// Raw exception class names, bracketed Firebase codes such as
/// `[core/no-app]`, and stack traces are never returned from this function.
String friendlyErrorMessage(Object error, {required bool isArabic}) {
  if (error is UserFacingException) return error.messageFor(isArabic);
  if (error is CloudUnavailableException || error is TimeoutException) {
    return _cloudUnavailable(isArabic);
  }

  final text = _searchableText(error);

  // [core/no-app] and friends: Firebase never started on this device.
  if (text.contains('no-app') ||
      text.contains('no firebase app') ||
      text.contains('cloudunavailable')) {
    return _cloudUnavailable(isArabic);
  }

  // Google Sign-In not wired up yet, e.g. ApiException: 10 (SHA-1 not in
  // Firebase Console) or a developer/sign-in configuration error.
  if (text.contains('apiexception: 10') ||
      text.contains('apiexception:10') ||
      text.contains('sign_in_failed') ||
      text.contains('developer_error') ||
      text.contains('developer-error') ||
      text.contains('sign-in-failed')) {
    return isArabic
        ? 'تسجيل الدخول عبر جوجل غير مفعّل حالياً، يمكنك الدخول بالبريد الإلكتروني أو بحساب محلي.'
        : 'Google Sign-In is currently being configured. Please sign in with Email or use a Local Account.';
  }

  // Account exists but Firestore profile sync is restricted by rules.
  if (isPermissionDeniedError(error)) {
    return isArabic
        ? 'تم التحقق من الحساب، جاري الدخول...'
        : 'Account created, but profile sync is restricted. Entering offline mode...';
  }

  if (text.contains('invalid-credential') ||
      text.contains('wrong-password') ||
      text.contains('user-not-found') ||
      text.contains('invalid-login-credentials')) {
    return isArabic
        ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة.'
        : 'Incorrect email or password. Please try again.';
  }

  if (text.contains('email-already-in-use')) {
    return isArabic
        ? 'هذا البريد مسجل بالفعل، اضغط على تسجيل الدخول بالأسفل.'
        : "This email is already registered. Please tap 'Sign In' below.";
  }

  if (text.contains('invalid-email')) {
    return isArabic
        ? 'من فضلك أدخل بريداً إلكترونياً صحيحاً.'
        : 'Please enter a valid email address.';
  }

  if (text.contains('weak-password')) {
    return isArabic
        ? 'كلمة المرور ضعيفة، اختر كلمة أطول من 6 أحرف.'
        : 'This password is too weak. Please choose a longer one.';
  }

  if (text.contains('user-disabled')) {
    return isArabic
        ? 'تم تعطيل هذا الحساب حالياً. تواصل مع الدعم إن احتجت مساعدة.'
        : 'This account has been disabled. Please contact support for help.';
  }

  if (text.contains('too-many-requests')) {
    return isArabic
        ? 'محاولات كثيرة جداً. انتظر قليلاً ثم حاول مرة أخرى.'
        : 'Too many attempts. Please wait a moment and try again.';
  }

  if (text.contains('operation-not-allowed') ||
      text.contains('admin-restricted-operation')) {
    return isArabic
        ? 'طريقة الدخول هذه غير مفعّلة حالياً. جرّب البريد الإلكتروني أو الحساب المحلي.'
        : 'This sign-in method is not enabled yet. Please try Email or a Local Account.';
  }

  if (text.contains('account-exists-with-different-credential')) {
    return isArabic
        ? 'هذا البريد مسجل بطريقة دخول مختلفة. سجّل بنفس الطريقة السابقة.'
        : 'This email is registered with a different sign-in method. Please use the original method.';
  }

  if (text.contains('network-request-failed') ||
      text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('network')) {
    return isArabic
        ? 'تعذّر الاتصال بالإنترنت. تأكد من اتصالك وحاول مرة أخرى، أو استخدم الدخول المحلي.'
        : 'Connection problem. Please check your internet and try again, or use a Local Account.';
  }

  if (text.contains('timeout')) {
    return _cloudUnavailable(isArabic);
  }

  return isArabic
      ? 'حدث خطأ غير متوقع. حاول مرة أخرى، أو استخدم الدخول بحساب محلي.'
      : 'Something went wrong. Please try again, or continue with a Local Account.';
}

String _cloudUnavailable(bool isArabic) => isArabic
    ? 'تعذّر الاتصال بالخدمة السحابية حالياً. تأكد من الإنترنت أو استخدم الدخول المحلي.'
    : 'Cloud service is currently unavailable. Please check your connection or use Local Account mode.';

/// Flattens an error into lowercase searchable text (codes included) without
/// ever exposing that text to the user.
String _searchableText(Object error) {
  final parts = <String>[error.toString()];
  if (error is FirebaseAuthException) {
    parts.addAll([error.code, error.message ?? '']);
  } else if (error is FirebaseException) {
    parts.addAll([error.plugin, error.code, error.message ?? '']);
  } else if (error is PlatformException) {
    parts.addAll([error.code, error.message ?? '', error.details?.toString() ?? '']);
  }
  return parts.join(' ').toLowerCase();
}
