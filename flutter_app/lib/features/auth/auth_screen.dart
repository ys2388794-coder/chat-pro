import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app_links/app_links.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/config/app_config.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/security/security_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import 'clerk_auth_service.dart';

/// Sign-in / sign-up powered exclusively by Clerk (Email+Password, with
/// Google OAuth handled by Clerk's hosted flow). An internet connection is
/// required — there is no offline bypass. Every error shown here is a
/// polite bilingual message; developer codes never reach the screen.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.isAddingAnotherAccount = false});

  final bool isAddingAnotherAccount;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  bool _isRegister = false;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;
  String? _notice;

  static const _avatars = ['🦊', '🐼', '🐯', '🦄', '🦉', '🐧', '🦁', '🤖', '🧑‍🚀', '🥷'];
  String _selectedAvatar = '🦊';

  bool get _isArabic => mounted && Localizations.localeOf(context).languageCode == 'ar';

  bool _googlePending = false;

  StreamSubscription<Uri>? _deepLinkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _deepLinkSub = AppLinks().uriLinkStream.listen(
      (uri) => unawaited(_handleDeepLink(uri)),
      onError: (_) {},
    );
    unawaited(() async {
      try {
        final initial = await AppLinks().getInitialLink();
        if (initial != null) await _handleDeepLink(initial);
      } catch (_) {}
    }());
  }

  /// Handles the `chatpro://oauth-callback` return from Google sign-in:
  /// completes the Clerk sign-in and syncs the user to Supabase
  /// `public.profiles` (via [_completeSignIn]).
  Future<void> _handleDeepLink(Uri uri) async {
    if (uri.scheme != 'chatpro' || uri.host != 'oauth-callback') return;
    if (_busy) return;
    _googlePending = false;
    setState(() => _busy = true);
    try {
      final clerk = ref.read(clerkAuthServiceProvider);
      final user = await clerk.completeGoogleOAuthFromUri(uri);
      if (user != null) {
        await _completeSignIn(user);
        return;
      }
      if (mounted) {
        setState(() => _notice = _isArabic
            ? 'أكمل تسجيل الدخول عبر جوجل في المتصفح، ثم عُد هنا وسجّل بنفس الحساب.'
            : 'Finish Google sign-in in the browser, then return here and sign in with the same account.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _googlePending && !_busy) {
      _googlePending = false;
      unawaited(_tryFinishGoogleSignIn());
    }
  }

  Future<void> _tryFinishGoogleSignIn() async {
    setState(() => _busy = true);
    try {
      final user = await ref.read(clerkAuthServiceProvider).tryCompleteGoogleSignIn();
      if (user != null) {
        await _completeSignIn(user);
        return;
      }
      if (mounted) {
        setState(() => _notice = _isArabic
            ? 'أكمل تسجيل الدخول عبر جوجل في المتصفح، ثم عُد هنا وسجّل بنفس الحساب.'
            : 'Finish Google sign-in in the browser, then return here and sign in with the same account.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object error) => friendlyErrorMessage(error, isArabic: _isArabic);

  @override
  void dispose() {
    unawaited(_deepLinkSub?.cancel() ?? Future<void>.value());
    WidgetsBinding.instance.removeObserver(this);
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _totpCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _completeSignIn(ClerkUser user) async {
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
        await ref.read(clerkAuthServiceProvider).signOut();
        throw const UserFacingException(
          english: 'Two-factor verification was cancelled or the code was incorrect.',
          arabic: 'تم إلغاء التحقق بخطوتين أو أن الرمز غير صحيح.',
        );
      }
    }

    final pubKey = await e2ee.ensureIdentity();
    final handle = user.username
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final truncated = handle.length > 24 ? handle.substring(0, 24) : handle;
    final finalHandle = truncated.length < 3 ? '${truncated}123' : truncated;
    final displayName = user.displayName.isNotEmpty ? user.displayName : finalHandle;
    final avatar = user.avatarUrl.isNotEmpty ? user.avatarUrl : _selectedAvatar;

    // Sync the Clerk profile into Supabase (required — no offline bypass).
    // The server guarantees a unique, discoverable username; adopt whatever
    // final handle it stored (it may add a suffix on collision).
    // Link this device to the Clerk user so OneSignal can push incoming
    // messages, friend requests and calls while the app is closed.
    try {
      if (AppConfig.isOneSignalConfigured) OneSignal.login(user.id);
    } catch (_) {}
    final syncedHandle = await supabase.syncClerkProfile(
      userId: user.id,
      username: finalHandle,
      displayName: displayName,
      email: user.email,
      avatarUrl: avatar,
      identityKey: pubKey,
    );

    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion(
        uid: Value(user.id),
        email: Value(user.email),
        username: Value(syncedHandle),
        displayName: Value(displayName),
        avatar: Value(avatar),
        publicKey: Value(pubKey),
      ),
    );
    await db.settingsDao.setString('auth_provider', 'clerk');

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

  Future<void> _submitEmailAuth() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });

    try {
      final clerk = ref.read(clerkAuthServiceProvider);
      ClerkUser user;

      if (_isRegister) {
        final desiredUser = _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
        // Friendly heads-up if the handle is taken in our directory; Clerk
        // remains the source of truth and validates again server-side.
        try {
          final available = await ref.read(relayRepositoryProvider).isUsernameAvailable(desiredUser);
          if (!available) {
            throw UserFacingException(
              english: 'Username @$desiredUser is already taken. Please choose another one.',
              arabic: 'اسم المستخدم @$desiredUser مستخدم بالفعل. اختر اسماً آخر.',
            );
          }
        } on UserFacingException {
          rethrow;
        } catch (error) {
          debugPrint('Username directory check skipped: $error');
        }

        final result = await clerk.signUp(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          username: desiredUser,
          displayName: _displayNameCtrl.text.trim(),
        );
        if (result.needsVerification && result.signUpId != null) {
          if (!mounted) return;
          final code = await _promptVerificationCode();
          if (code == null || code.isEmpty) {
            throw UserFacingException(
              english: 'Email verification was cancelled. You can request a new code by trying again.',
              arabic: 'تم إلغاء التحقق من البريد. يمكنك طلب رمز جديد بالمحاولة مرة أخرى.',
            );
          }
          user = await clerk.verifySignUpCode(signUpId: result.signUpId!, code: code);
        } else if (result.user != null) {
          user = result.user!;
        } else {
          throw const BackendUnavailableException();
        }
      } else {
        try {
          user = await clerk.signIn(
            identifier: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
          );
        } on VerificationNeededException catch (v) {
          // Clerk asked for an email code (needs_first_factor).
          if (!mounted) return;
          final code = await _promptVerificationCode();
          if (code == null || code.isEmpty) {
            throw UserFacingException(
              english: 'Email verification was cancelled. You can request a new code by trying again.',
              arabic: 'تم إلغاء التحقق من البريد. يمكنك طلب رمز جديد بالمحاولة مرة أخرى.',
            );
          }
          user = await clerk.verifySignInCode(signInId: v.flowId, code: code);
        }
      }

      await _completeSignIn(user);
    } catch (e) {
      if (mounted) {
        setState(() {
          final text = e.toString().toLowerCase();
          if (_isRegister && (text.contains('identifier_exists') || text.contains('already'))) {
            _isRegister = false;
          }
          _error = _friendly(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final clerk = ref.read(clerkAuthServiceProvider);
      // Prefer the direct Google consent flow (Clerk OAuth strategy);
      // fall back to Clerk's hosted sign-in page when unavailable.
      Uri target = clerk.accountPortalSignInUri;
      try {
        target = await clerk.startGoogleOAuth() ?? target;
      } catch (_) {}
      final launched = await launchUrl(
        target,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) throw const BackendUnavailableException();
      _googlePending = true;
      if (mounted) {
        setState(() => _notice = _isArabic
            ? 'أكمل تسجيل الدخول عبر جوجل في المتصفح، ثم عُد هنا وسجّل بنفس الحساب.'
            : 'Finish Google sign-in in the browser, then return here and sign in with the same account.');
      }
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
            padding: const EdgeInsets.all(20),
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
                      Icon(Icons.lock_person_rounded, size: 48, color: theme.colorScheme.primary),
                      const SizedBox(height: 12),
                      Text(
                        'Chat Pro',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isArabic
                            ? 'تشفير طرف لطرف · تسجيل آمن عبر Clerk'
                            : 'End-to-End Encrypted · Secure sign-in by Clerk',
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
                        decoration: InputDecoration(
                          labelText: _isArabic ? 'البريد الإلكتروني' : 'Email Address',
                          prefixIcon: const Icon(Icons.email_outlined),
                        ),
                        validator: (v) => (v == null || !v.contains('@'))
                            ? (_isArabic ? 'أدخل بريداً صحيحاً' : 'Enter a valid email')
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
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
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.onErrorContainer, fontSize: 13),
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
                          child: Text(
                            _notice!,
                            style: TextStyle(color: theme.colorScheme.onPrimaryContainer, fontSize: 13),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _busy ? null : _submitEmailAuth,
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_isRegister
                                ? (_isArabic ? 'إنشاء حساب مشفر' : 'Create Encrypted Account')
                                : (_isArabic ? 'تسجيل الدخول' : 'Sign In')),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _signInWithGoogle,
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 26),
                        label: Text(_isArabic ? 'المتابعة عبر جوجل' : 'Continue with Google'),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _isRegister = !_isRegister;
                                  _error = null;
                                  _notice = null;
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
