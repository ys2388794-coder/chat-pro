import 'dart:async';

/// Raised when the backend (Clerk / Supabase / storage) cannot be reached
/// or is not configured yet. Always translated to a polite message.
class BackendUnavailableException implements Exception {
  const BackendUnavailableException();

  @override
  String toString() => 'Service is currently unavailable.';
}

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

/// A structured auth/backend failure carrying a machine code (Clerk error
/// codes such as `form_password_incorrect`) that [friendlyErrorMessage]
/// translates. The raw code is never shown to users.
class AuthFailure implements Exception {
  const AuthFailure(this.code, [this.detail = '']);

  final String code;
  final String detail;

  @override
  String toString() => 'AuthFailure($code)';
}

/// Translates any auth/backend failure into a polite, everyday message in
/// English or Arabic. Raw exception class names, developer error codes,
/// and stack traces are never returned from this function.
String friendlyErrorMessage(Object error, {required bool isArabic}) {
  if (error is UserFacingException) return error.messageFor(isArabic);
  if (error is BackendUnavailableException || error is TimeoutException) {
    return _cloudUnavailable(isArabic);
  }

  final code = error is AuthFailure ? error.code.toLowerCase() : '';
  final text = '${error.toString()} ${error is AuthFailure ? error.detail : ''}'.toLowerCase();

  bool has(String needle) => code.contains(needle) || text.contains(needle);

  // Service not configured / unreachable.
  if (has('backendunavailable') ||
      has('service_not_configured') ||
      has('assistant_not_configured') ||
      has('not_configured')) {
    return _cloudUnavailable(isArabic);
  }

  // Google sign-in via Clerk is still being set up on the server.
  if (has('oauth') && (has('not_configured') || has('not enabled') || has('disabled'))) {
    return isArabic
        ? 'تسجيل الدخول عبر جوجل غير مفعّل حالياً، يمكنك الدخول بالبريد الإلكتروني وكلمة المرور.'
        : 'Google Sign-In is currently being configured. Please sign in with Email and password.';
  }

  // Clerk: wrong password / unknown account (kept vague on purpose).
  if (has('form_password_incorrect') ||
      has('form_identifier_not_found') ||
      has('invalid-credential') ||
      has('wrong-password')) {
    return isArabic
        ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة.'
        : 'Incorrect email or password. Please try again.';
  }

  // Clerk: identifier already registered.
  if (has('form_identifier_exists') ||
      has('email-already-in-use') ||
      has('already registered') ||
      has('already exists')) {
    return isArabic
        ? 'هذا البريد مسجل بالفعل، اضغط على تسجيل الدخول بالأسفل.'
        : "This email is already registered. Please tap 'Sign In' below.";
  }

  if (has('form_param_format_invalid') ||
      has('form_email') ||
      has('invalid-email') ||
      has('invalid_email')) {
    return isArabic
        ? 'من فضلك أدخل بريداً إلكترونياً صحيحاً.'
        : 'Please enter a valid email address.';
  }

  if (has('form_password_length_too_short') ||
      has('form_password_pwned') ||
      has('weak-password') ||
      has('password') && has('short')) {
    return isArabic
        ? 'كلمة المرور قصيرة أو ضعيفة، اختر كلمة أطول وآمنة.'
        : 'This password is too short or too weak. Please choose a stronger one.';
  }

  if (has('form_username_invalid') || has('username') && has('invalid')) {
    return isArabic
        ? 'اسم المستخدم غير صالح. استخدم حروفاً وأرقاماً فقط (3-24 حرفاً).'
        : 'That username is not valid. Use letters and numbers only (3–24 characters).';
  }

  if (has('form_code_incorrect') || has('verification') && has('incorrect')) {
    return isArabic
        ? 'رمز التحقق غير صحيح. تحقق من بريدك وحاول مجدداً.'
        : 'That verification code is incorrect. Check your email and try again.';
  }

  if (has('too_many') || has('rate_limit') || has('too-many-requests')) {
    return isArabic
        ? 'محاولات كثيرة جداً. انتظر قليلاً ثم حاول مرة أخرى.'
        : 'Too many attempts. Please wait a moment and try again.';
  }

  if (has('session') && (has('expired') || has('invalid') || has('missing'))) {
    return isArabic
        ? 'انتهت جلستك. سجّل الدخول مرة أخرى من فضلك.'
        : 'Your session has expired. Please sign in again.';
  }

  if (has('permission') || has('unauthorized') || has('forbidden')) {
    return isArabic
        ? 'لا يمكن إتمام هذا الإجراء الآن. سجّل الدخول مرة أخرى وحاول لاحقاً.'
        : 'This action could not be completed. Please sign in again and retry.';
  }

  if (has('network') ||
      has('socket') ||
      has('failed host lookup') ||
      has('connection')) {
    return isArabic
        ? 'تعذّر الاتصال بالإنترنت. تأكد من اتصالك وحاول مرة أخرى.'
        : 'Connection problem. Please check your internet and try again.';
  }

  if (has('timeout') || has('timed out')) {
    return _cloudUnavailable(isArabic);
  }

  return isArabic
      ? 'حدث خطأ غير متوقع. حاول مرة أخرى بعد قليل.'
      : 'Something went wrong. Please try again in a moment.';
}

String _cloudUnavailable(bool isArabic) => isArabic
    ? 'تعذّر الاتصال بالخدمة حالياً. تأكد من الإنترنت وحاول مرة أخرى.'
    : 'Cloud service is currently unavailable. Please check your connection and try again.';
