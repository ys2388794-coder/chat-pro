import 'dart:async';

/// Raised when the backend (Clerk / Supabase / storage) cannot be reached
/// or is not configured yet. [reason] carries the exact underlying cause
/// (network exception, missing config, HTTP failure) and is shown to the
/// user verbatim — there is intentionally no generic catch-all message.
class BackendUnavailableException implements Exception {
  const BackendUnavailableException([this.reason = '']);

  final String reason;

  @override
  String toString() =>
      reason.isEmpty ? 'BackendUnavailableException' : reason;
}

/// Raised when Clerk asks for an extra verification step
/// (`needs_first_factor` / `email_code`) during sign-in.
class VerificationNeededException implements Exception {
  const VerificationNeededException(
    this.flowId, {
    this.isSignIn = true,
    this.secondFactor = false,
  });

  /// Clerk sign-in (or sign-up) id to continue.
  final String flowId;
  final bool isSignIn;

  /// True when Clerk wants a *second* factor (Device Trust /
  /// `needs_second_factor` / `needs_client_trust`) rather than a first
  /// factor — completion uses `attempt_second_factor`.
  final bool secondFactor;

  @override
  String toString() => 'VerificationNeededException($flowId)';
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

/// A structured auth/backend failure. When it originates from the Clerk
/// API, [clerkMessage] holds the exact `errors[0].long_message` (or
/// `message`) and [httpStatus] the HTTP status — both are displayed to
/// the user verbatim so failures are crystal clear.
class AuthFailure implements Exception {
  const AuthFailure(this.code,
      [this.detail = '', this.clerkMessage, this.httpStatus, this.paramName]);

  final String code;
  final String detail;
  final String? clerkMessage;
  final int? httpStatus;

  /// Clerk `meta.param_name`: which form field the error is about.
  final String? paramName;

  @override
  String toString() => 'AuthFailure($code)';
}

/// Translates any auth/backend failure into a polite, everyday message in
/// English or Arabic. Raw exception class names, developer error codes,
/// and stack traces are never returned from this function.
String friendlyErrorMessage(Object error, {required bool isArabic}) {
  if (error is UserFacingException) return error.messageFor(isArabic);

  // Backend failures: offline/timeout gets a friendly message, anything
  // else carries its exact reason — no generic catch-all.
  if (error is BackendUnavailableException) {
    final reason = error.reason;
    final lower = reason.toLowerCase();
    if (lower.contains('socket') ||
        lower.contains('failed host lookup') ||
        lower.contains('network') ||
        lower.contains('connection')) {
      return isArabic
          ? 'أنت غير متصل بالإنترنت. تحقق من الاتصال وحاول مرة أخرى.'
          : 'You appear to be offline. Check your connection and try again.';
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return isArabic
          ? 'انتهت مهلة الاتصال بالخادم. حاول مرة أخرى.'
          : 'The connection to the server timed out. Please try again.';
    }
    return reason.isNotEmpty
        ? reason
        : 'Backend is not configured for this build (missing CLERK_PUBLISHABLE_KEY / SUPABASE_URL / SUPABASE_ANON_KEY).';
  }
  if (error is TimeoutException) {
    return isArabic
        ? 'انتهت مهلة الاتصال بالخادم. حاول مرة أخرى.'
        : 'The connection to the server timed out. Please try again.';
  }

  final code = error is AuthFailure ? error.code.toLowerCase() : '';
  final text = ('${error.toString()} '
          '${error is AuthFailure ? error.detail : ''} '
          '${error is AuthFailure ? (error.clerkMessage ?? '') : ''}')
      .toLowerCase();

  bool has(String needle) => code.contains(needle) || text.contains(needle);

  // Service not configured: say exactly what is missing.
  if (has('backendunavailable') ||
      has('service_not_configured') ||
      has('assistant_not_configured') ||
      has('not_configured')) {
    return 'Backend is not configured for this build (missing CLERK_PUBLISHABLE_KEY / SUPABASE_URL / SUPABASE_ANON_KEY).';
  }

  // Google sign-in via Clerk is still being set up on the server.
  if (has('oauth') && (has('not_configured') || has('not enabled') || has('disabled'))) {
    return isArabic
        ? 'تسجيل الدخول عبر جوجل غير مفعّل حالياً، يمكنك الدخول بالبريد الإلكتروني وكلمة المرور.'
        : 'Google Sign-In is currently being configured. Please sign in with Email and password.';
  }

  // Errors about the username field are never email errors: decide them
  // from Clerk's own code / param_name before any loose text matching.
  final isUsernameField = error is AuthFailure &&
      (error.paramName == 'username' || code.startsWith('form_username'));
  if (isUsernameField) {
    if (code == 'form_identifier_exists') {
      return isArabic
          ? 'اسم المستخدم هذا مستخدم بالفعل. اختر اسماً آخر.'
          : 'That username is already taken. Please choose another one.';
    }
    final detail = (error as AuthFailure).clerkMessage ?? error.detail;
    return detail.isNotEmpty
        ? '$detail (username)'
        : (isArabic
            ? 'اسم المستخدم غير مقبول.'
            : 'That username was not accepted.');
  }

  // A stale active session is not "email already registered".
  if (code == 'session_exists') {
    return isArabic
        ? 'تعذّر إكمال الطلب بسبب جلسة سابقة. حاول مرة أخرى.'
        : 'A previous sign-in was still open. Please try again.';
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
      has('already registered')) {
    return isArabic
        ? 'هذا البريد مسجل بالفعل، اضغط على تسجيل الدخول بالأسفل.'
        : "This email is already registered. Please tap 'Sign In' below.";
  }

  // Clerk: password appeared in a data breach (compromised-password
  // rejection is enabled) — must choose a different one.
  if (has('form_password_pwned') ||
      has('pwned') ||
      has('breached') ||
      has('compromised') ||
      has('data breach')) {
    return isArabic
        ? 'كلمة المرور هذه ظهرت في تسريب بيانات سابق ولا يمكن استخدامها. اختر كلمة مرور مختلفة تماماً.'
        : 'This password appeared in a known data breach and cannot be used. Please choose a completely different password.';
  }

  // Clerk: password below the minimum length (8 on this instance).
  if (has('form_password_length_too_short')) {
    return isArabic
        ? 'كلمة المرور قصيرة جداً — يجب أن تكون 8 أحرف على الأقل.'
        : 'Password is too short — it must be at least 8 characters.';
  }

  // Clerk: verification code expired.
  if (has('form_code_expired') || has('code') && has('expired') || has('verification') && has('expired')) {
    return isArabic
        ? 'انتهت صلاحية رمز التحقق. اطلب رمزاً جديداً وحاول مرة أخرى.'
        : 'That verification code has expired. Request a new code and try again.';
  }

  // Clerk: rate limited (HTTP 429 / too many attempts).
  if (has('too_many') || has('rate_limit') || has('rate limit') || has('429')) {
    return isArabic
        ? 'محاولات كثيرة جداً. انتظر قليلاً ثم حاول مرة أخرى.'
        : 'Too many attempts. Please wait a moment and try again.';
  }

  if (has('form_param_format_invalid') ||
      has('form_email') ||
      has('invalid-email') ||
      has('invalid_email')) {
    return isArabic
        ? 'من فضلك أدخل بريداً إلكترونياً صحيحاً.'
        : 'Please enter a valid email address.';
  }

  if (has('weak-password') || has('password') && has('short')) {
    return isArabic
        ? 'كلمة المرور ضعيفة، اختر كلمة أطول وآمنة.'
        : 'This password is too weak. Please choose a stronger one.';
  }

  if (has('form_username_invalid')) {
    return isArabic
        ? 'اسم المستخدم غير صالح. استخدم حروفاً وأرقاماً فقط (3-24 حرفاً).'
        : 'That username is not valid. Use letters and numbers only (3–24 characters).';
  }

  if (has('form_code_incorrect') || has('verification') && has('incorrect')) {
    return isArabic
        ? 'رمز التحقق غير صحيح. تحقق من بريدك وحاول مجدداً.'
        : 'That verification code is incorrect. Check your email and try again.';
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

  // Unmapped Clerk API errors are shown verbatim, with the HTTP status.
  if (error is AuthFailure &&
      error.clerkMessage != null &&
      error.clerkMessage!.isNotEmpty) {
    final status = error.httpStatus;
    return status == null
        ? error.clerkMessage!
        : '${error.clerkMessage} (HTTP $status)';
  }

  // Anything else: surface the exact exception so the failure is clear.
  return error.toString();
}
