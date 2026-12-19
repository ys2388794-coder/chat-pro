import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/config/app_config.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/push/one_signal_service.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/security/security_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import 'password_reset_screen.dart';
import 'supabase_auth_service.dart';
import '../../core/theme/dark_trust.dart';

/// Sign-in / sign-up on Supabase Auth (email + password, and native Google
/// sign-in with no browser). An internet connection is
/// required — there is no offline bypass. Every error shown here is a
/// polite bilingual message; developer codes never reach the screen.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.isAddingAnotherAccount = false});

  final bool isAddingAnotherAccount;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  StreamSubscription<AuthUser>? _oauthSub;
  bool _isRegister = false;
  bool _busy = false;
  String? _busyAction; // email | google | code
  bool _obscurePassword = true;
  String? _error;
  String? _notice;

  static const _avatars = ['🦊', '🐼', '🐯', '🦄', '🦉', '🐧', '🦁', '🤖', '🧑‍🚀', '🥷'];
  String _selectedAvatar = '🦊';

  bool get _isArabic => mounted && Localizations.localeOf(context).languageCode == 'ar';

  String _friendly(Object error) => friendlyErrorMessage(error, isArabic: _isArabic);

  @override
  void initState() {
    super.initState();
    // The browser round trip finishes outside this app. supabase_flutter
    // receives the deep link and stores the session; the service hands it to
    // us here so the same post-auth path the email and native paths use runs
    // for it too, instead of leaving a signed-in user on the sign-in screen.
    _oauthSub = ref.read(authServiceProvider).oauthSessions.listen((user) async {
      if (!mounted) return;
      setState(() {
        _busy = true;
        _busyAction = 'google';
        _error = null;
        _notice = null;
      });
      try {
        await _completeSignIn(user);
      } catch (e) {
        if (mounted) setState(() => _error = _friendly(e));
      } finally {
        if (mounted) {
          setState(() {
            _busy = false;
            _busyAction = null;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _oauthSub?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _totpCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  /// A profile is finished when it has both a handle and a display name.
  /// Anything less - a fresh Google account, or a trigger handle nobody chose
  /// - opens the setup step before the user reaches the inbox, and the handle
  /// can be changed there rather than lived with.
  bool _profileIsComplete(AuthUser user) =>
      user.username.isNotEmpty && user.displayName.isNotEmpty;

  Future<AuthUser> _ensureProfile(AuthUser user) async {
    if (_profileIsComplete(user)) return user;
    final chosen = await _promptProfileSetup(user);
    if (chosen == null) {
      throw const UserFacingException(
        english: 'Finish your profile to continue.',
        arabic: 'أكمل ملفك الشخصي للمتابعة.',
      );
    }
    if (chosen.username != user.username) {
      final problem = await ref.read(authServiceProvider).claimUsername(chosen.username);
      if (problem != null) {
        throw UserFacingException(
          english: problem == 'username_taken'
              ? 'That username is taken. Try another one.'
              : 'That username is not valid. Use 3-24 letters, numbers, dots or underscores.',
          arabic: problem == 'username_taken'
              ? 'اسم المستخدم محجوز. جرّب اسماً آخر.'
              : 'اسم المستخدم غير صالح. استخدم من 3 إلى 24 حرفاً أو رقماً أو نقطة أو شرطة سفلية.',
        );
      }
    }
    return AuthUser(
      id: user.id,
      username: chosen.username,
      displayName: chosen.displayName.isEmpty ? chosen.username : chosen.displayName,
      email: user.email,
      avatarUrl: user.avatarUrl,
    );
  }

  Future<({String username, String displayName})?> _promptProfileSetup(
    AuthUser user,
  ) async {
    _usernameCtrl.text = user.username;
    _displayNameCtrl.text = user.displayName;
    return showDialog<({String username, String displayName})>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        String? dialogErr;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(_isArabic ? 'أكمل ملفك' : 'Finish your profile'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isArabic
                      ? 'تم تسجيل الدخول. أكمل اسم المستخدم والاسم الظاهر للبدء.'
                      : 'You are signed in. Finish your username and display name to get started.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _usernameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixText: '@',
                    labelText: 'username',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _displayNameCtrl,
                  decoration: InputDecoration(
                    labelText: _isArabic ? 'الاسم الظاهر (اختياري)' : 'Display name (optional)',
                  ),
                ),
                if (dialogErr != null) ...[
                  const SizedBox(height: 12),
                  Text(dialogErr!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ],
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () {
                  final handle =
                      _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
                  if (!SupabaseAuthService.usernameRule.hasMatch(handle)) {
                    setDialogState(() => dialogErr = _isArabic
                        ? 'استخدم من 3 إلى 24 حرفاً أو رقماً أو نقطة أو شرطة سفلية.'
                        : 'Use 3-24 letters, numbers, dots or underscores.');
                    return;
                  }
                  Navigator.of(ctx).pop(
                    (username: handle, displayName: _displayNameCtrl.text.trim()),
                  );
                },
                child: Text(_isArabic ? 'متابعة' : 'Continue'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _completeSignIn(AuthUser rawUser) async {
    final user = await _ensureProfile(rawUser);
    final db = ref.read(appDatabaseProvider);
    final e2ee = ref.read(e2eeServiceProvider);
    final relay = ref.read(relayRepositoryProvider);
    final p2p = ref.read(webRtcP2pServiceProvider);
    final security = ref.read(securityServiceProvider);
    final supabase = ref.read(supabaseServiceProvider);

    // Optional offline TOTP 2FA configured on this device.
    final totpSecret = await security.getTotpSecret(user.id);
    if (totpSecret != null && totpSecret.isNotEmpty) {
      if (!mounted) return;
      final verified = await _promptTotpDialog(totpSecret);
      if (!verified) {
        await ref.read(authServiceProvider).signOut();
        throw const UserFacingException(
          english: 'Two-factor verification was cancelled or the code was incorrect.',
          arabic: 'تم إلغاء التحقق بخطوتين أو أن الرمز غير صحيح.',
        );
      }
    }

    final pubKey = await e2ee.ensureIdentity();
    // The profile row and its unique username were created by the
    // database trigger when the account was created; adopt them as-is.
    final finalHandle = user.username;
    final displayName = user.displayName.isNotEmpty ? user.displayName : finalHandle;
    final avatar = user.avatarUrl.isNotEmpty ? user.avatarUrl : _selectedAvatar;

    // Link this device to the user so OneSignal can push incoming
    // messages, friend requests and calls while the app is closed,
    // through the single serialized service (never a direct plugin call).
    unawaited(OneSignalService.instance.setIdentity(user.id));
    await supabase.updateMyProfile(
      displayName: displayName,
      avatarUrl: avatar,
      identityKey: pubKey,
    );

    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion(
        uid: Value(user.id),
        email: Value(user.email),
        username: Value(finalHandle),
        displayName: Value(displayName),
        avatar: Value(avatar),
        publicKey: Value(pubKey),
      ),
    );
    await db.settingsDao.setString('auth_provider', 'supabase');

    try {
      relay.startInboxListener(user.id);
      p2p.startSignaling(user.id);
    } catch (error) {
      debugPrint('Realtime listeners will retry later: $error');
    }

    if (mounted && widget.isAddingAnotherAccount) {
      Navigator.of(context).pop(true);
    }
  }

  Future<bool> _promptTotpDialog(String secret) async {
    final security = ref.read(securityServiceProvider);
    _totpCtrl.clear();
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        String? dialogErr;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(_isArabic ? 'التحقق بخطوتين' : 'Two-Factor Authentication'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_isArabic
                    ? 'أدخل الرمز المكوّن من 6 أرقام من تطبيق المصادقة.'
                    : 'Enter the 6-digit code from your Authenticator app.'),
                const SizedBox(height: 16),
                TextField(
                  controller: _totpCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(hintText: '000000', errorText: dialogErr),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (security.verifyTotpCode(secret, _totpCtrl.text)) {
                    Navigator.of(ctx).pop(true);
                  } else {
                    setDialogState(() => dialogErr =
                        _isArabic ? 'الرمز غير صحيح' : 'Invalid 6-digit code');
                  }
                },
                child: Text(_isArabic ? 'تحقق' : 'Verify'),
              ),
            ],
          ),
        );
      },
    );
    return result ?? false;
  }

  Future<String?> _promptVerificationCode() async {
    _codeCtrl.clear();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(_isArabic ? 'تحقق من بريدك' : 'Check your email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_isArabic
                ? 'أرسلنا رمز تحقق إلى بريدك الإلكتروني. أدخله لإتمام إنشاء الحساب.'
                : 'We sent a verification code to your email. Enter it to finish creating your account.'),
            const SizedBox(height: 16),
            TextField(
              controller: _codeCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
              decoration: const InputDecoration(hintText: '000000'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_codeCtrl.text.trim()),
            child: Text(_isArabic ? 'تأكيد' : 'Verify'),
          ),
        ],
      ),
    );
  }

  void _openForgotPassword() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForgotPasswordScreen(
          initialEmail: _emailCtrl.text.trim(),
        ),
      ),
    );
  }

  Future<void> _submitEmailAuth() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _busyAction = 'email';
      _error = null;
      _notice = null;
    });

    try {
      final auth = ref.read(authServiceProvider);
      AuthUser user;

      if (_isRegister) {
        final desiredUser = _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
        final result = await auth.signUp(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          username: desiredUser,
          displayName: _displayNameCtrl.text.trim(),
          avatar: _selectedAvatar,
        );
        if (result.needsVerification) {
          // Only when the project still has email confirmation on.
          if (!mounted) return;
          final code = await _promptVerificationCode();
          if (code == null || code.isEmpty) {
            throw UserFacingException(
              english: 'Email verification was cancelled. You can request a new code by trying again.',
              arabic: 'تم إلغاء التحقق من البريد. يمكنك طلب رمز جديد بالمحاولة مرة أخرى.',
            );
          }
          user = await auth.verify(
            email: _emailCtrl.text.trim(),
            code: code,
            signUp: true,
          );
        } else if (result.user != null) {
          user = result.user!;
        } else {
          throw const BackendUnavailableException();
        }
      } else {
        user = await auth.signIn(
          identifier: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
      }

      await _completeSignIn(user);
    } catch (e) {
      if (mounted) {
        setState(() {
          final text = e.toString().toLowerCase();
          if (_isRegister &&
              e is AuthFailure &&
              (e.code == 'user_already_exists' || e.code == 'email_exists')) {
            _isRegister = false;
          } else if (_isRegister && text.contains('already registered')) {
            _isRegister = false;
          }
          _error = _friendly(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  /// Passwordless sign-in via email code. Hidden unless the build sets
  /// EMAIL_CODE_ENABLED (it needs working email delivery).
  Future<void> _signInWithEmailCode() async {
    final identifier = _emailCtrl.text.trim();
    if (!identifier.contains('@')) {
      setState(() => _error = _isArabic
          ? 'أدخل بريدك الإلكتروني أولاً لتصلك رمز تسجيل الدخول.'
          : 'Enter your email above first so we can send you a sign-in code.');
      return;
    }
    setState(() {
      _busy = true;
      _busyAction = 'code';
      _error = null;
      _notice = null;
    });
    try {
      final auth = ref.read(authServiceProvider);
      await auth.startEmailCode(identifier: identifier);
      if (!mounted) return;
      final code = await _promptVerificationCode();
      if (code == null || code.isEmpty) return;
      final user = await auth.verify(email: identifier, code: code);
      await _completeSignIn(user);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  /// Google sign-in through the system browser. It opens the page and
  /// returns; the session arrives on [SupabaseAuthService.oauthSessions] and
  /// is finished by the listener in initState.
  Future<void> _continueWithGoogleInBrowser() async {
    setState(() {
      _busy = true;
      _busyAction = 'google';
      _error = null;
      _notice = _isArabic
          ? 'أكمل تسجيل الدخول في المتصفح ثم ارجع إلى التطبيق.'
          : 'Finish signing in in the browser, then come back to the app.';
    });
    try {
      await ref.read(authServiceProvider).signInWithOAuthBrowser();
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  /// DEAD CODE: native Google sign-in, no longer reachable from the UI. The
  /// browser path above replaced it. Kept so its removal is a separate,
  /// reviewable change.
  // ignore: unused_element
  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _busyAction = 'google';
      _error = null;
      _notice = null;
    });
    try {
      // Native Google chooser, then the ID token goes straight to
      // Supabase: no browser tab, no redirect, no callback handoff.
      final user = await ref.read(authServiceProvider).signInWithGoogle();
      if (user == null) return; // chooser dismissed: not an error
      await _completeSignIn(user);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: widget.isAddingAnotherAccount
          ? AppBar(title: Text(_isArabic ? 'إضافة حساب' : 'Add Account'))
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: FlatSurfaceCard(
                padding: const EdgeInsets.all(24),
                radius: 20,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [DarkTrust.accentGlow, DarkTrust.accent],
                            ),
                          ),
                          child: const Icon(Icons.lock_person_rounded, size: 34, color: DarkTrust.text),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Chat Pro',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isArabic
                            ? 'تسجيل دخول آمن'
                            : 'Secure sign-in',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 24),
                      if (_isRegister) ...[
                        SizedBox(
                          height: 48,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _avatars.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final av = _avatars[i];
                              final selected = av == _selectedAvatar;
                              return GestureDetector(
                                onTap: () => setState(() => _selectedAvatar = av),
                                child: Container(
                                  width: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? theme.colorScheme.primaryContainer
                                        : theme.colorScheme.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(12),
                                    border: selected
                                        ? Border.all(color: theme.colorScheme.primary, width: 2)
                                        : null,
                                  ),
                                  child: Text(av, style: const TextStyle(fontSize: 22)),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _usernameCtrl,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.username],
                          decoration: InputDecoration(
                            labelText: _isArabic ? 'اسم مستخدم فريد @' : 'Unique @username',
                            prefixIcon: const Icon(Icons.alternate_email_rounded),
                          ),
                          validator: (v) {
                            final clean = (v ?? '').trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
                            if (!RegExp(r'^[a-z0-9_.]{3,24}$').hasMatch(clean)) {
                              return _isArabic
                                  ? '3-24 حرفاً: حروف صغيرة وأرقام و _ أو .'
                                  : '3-24 chars: lowercase letters, numbers, _ or .';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _displayNameCtrl,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                          decoration: InputDecoration(
                            labelText: _isArabic ? 'الاسم الظاهر' : 'Display Name',
                            prefixIcon: const Icon(Icons.badge_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? (_isArabic ? 'أدخل الاسم الظاهر' : 'Enter a display name')
                              : null,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: InputDecoration(
                          labelText: _isArabic ? 'البريد الإلكتروني' : 'Email Address',
                          prefixIcon: const Icon(Icons.email_outlined),
                        ),
                        validator: (v) {
                          final value = (v ?? '').trim();
                          final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
                          return valid
                              ? null
                              : (_isArabic ? 'أدخل بريداً صحيحاً' : 'Enter a valid email');
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: [
                          _isRegister ? AutofillHints.newPassword : AutofillHints.password,
                        ],
                        onFieldSubmitted: (_) {
                          if (!_busy) _submitEmailAuth();
                        },
                        onChanged: (_) {
                          if (_isRegister) setState(() {});
                        },
                        decoration: InputDecoration(
                          labelText: _isArabic ? 'كلمة المرور' : 'Password',
                          prefixIcon: const Icon(Icons.password_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 8)
                            ? (_isArabic ? '8 أحرف على الأقل' : 'Minimum 8 characters')
                            : null,
                      ),
                      if (!_isRegister)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: _busy ? null : _openForgotPassword,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, DarkTrust.minTapTarget),
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              _isArabic ? 'نسيت كلمة السر؟' : 'Forgot your password?',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      if (_isRegister) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              _passwordCtrl.text.length >= 8
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 15,
                              color: _passwordCtrl.text.length >= 8
                                  ? DarkTrust.accent
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _isArabic
                                    ? '8 أحرف على الأقل · تجنّب كلمات المرور الشائعة أو المسرّبة'
                                    : 'At least 8 characters · avoid common or breached passwords',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Semantics(
                            liveRegion: true,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.error_outline_rounded,
                                    size: 18, color: theme.colorScheme.onErrorContainer),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: TextStyle(color: theme.colorScheme.onErrorContainer, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_notice != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Semantics(
                            liveRegion: true,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.info_outline_rounded,
                                    size: 18, color: theme.colorScheme.onPrimaryContainer),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _notice!,
                                    style: TextStyle(color: theme.colorScheme.onPrimaryContainer, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _busy ? null : _submitEmailAuth,
                        child: _busy && _busyAction == 'email'
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_isRegister
                                ? (_isArabic ? 'إنشاء حساب' : 'Create Account')
                                : (_isArabic ? 'تسجيل الدخول' : 'Sign In')),
                      ),
                      const SizedBox(height: 10),
                      if (AppConfig.googleSignInEnabled)
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _continueWithGoogleInBrowser,
                        icon: _busy && _busyAction == 'google'
                            ? const SizedBox(
                                height: 20, width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: const Text(
                                  'G',
                                  style: TextStyle(
                                    color: Color(0xFF4285F4),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                        label: Text(_isArabic ? 'المتابعة عبر جوجل' : 'Continue with Google'),
                      ),
                      if (!_isRegister && AppConfig.emailCodeEnabled) ...[
                        const SizedBox(height: 4),
                        TextButton.icon(
                          onPressed: _busy ? null : _signInWithEmailCode,
                          icon: _busy && _busyAction == 'code'
                              ? const SizedBox(
                                  height: 16, width: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.mark_email_read_outlined, size: 18),
                          label: Text(_isArabic
                              ? 'تسجيل الدخول برمز عبر البريد (نسيت كلمة المرور؟)'
                              : 'Sign in with an email code (forgot password?)'),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _isRegister = !_isRegister;
                                  _error = null;
                                  _notice = null;
                                  _formKey.currentState?.reset();
                                }),
                        child: Text(
                          _isRegister
                              ? (_isArabic ? 'لديك حساب بالفعل؟ سجّل الدخول' : 'Already have an account? Sign In')
                              : (_isArabic ? 'جديد في Chat Pro؟ أنشئ حساباً' : 'New to Chat Pro? Create an Account'),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isArabic
                            ? 'تحتاج إلى اتصال بالإنترنت لإنشاء حساب ومزامنة رسائلك.'
                            : 'An internet connection is required to create an account and sync your messages.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
