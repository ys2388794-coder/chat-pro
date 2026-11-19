import 'package:drift/drift.dart' show Value;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/security/security_service.dart';
import '../../core/theme/app_theme.dart';
import 'auth_service.dart';
import 'local_account_service.dart';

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

  bool _isRegister = false;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;

  static const _avatars = ['🦊', '🐼', '🐯', '🦄', '🦉', '🐧', '🦁', '🤖', '🧑‍🚀', '🥷'];
  String _selectedAvatar = '🦊';

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }

  Future<void> _completePostSignIn(User user, {String? desiredUsername, String? desiredDisplayName}) async {
    final db = ref.read(appDatabaseProvider);
    final e2ee = ref.read(e2eeServiceProvider);
    final relay = ref.read(relayRepositoryProvider);
    final p2p = ref.read(webRtcP2pServiceProvider);
    final security = ref.read(securityServiceProvider);

    // Check offline TOTP 2FA if configured on this device
    final totpSecret = await security.getTotpSecret(user.uid);
    if (totpSecret != null && totpSecret.isNotEmpty) {
      if (!mounted) return;
      final verified = await _promptTotpDialog(totpSecret);
      if (!verified) {
        await signOutFirebaseIfAvailable();
        throw const UserFacingException(
          english: 'Two-factor verification was cancelled or the code was incorrect.',
          arabic: 'تم إلغاء التحقق بخطوتين أو أن الرمز غير صحيح.',
        );
      }
    }

    final pubKey = await e2ee.ensureIdentity();
    final handle = (desiredUsername ?? user.email?.split('@').first ?? 'user_${user.uid.substring(0, 6)}')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final finalHandle = handle.length < 3 ? '${handle}123' : handle.substring(0, handle.length.clamp(3, 24));
    final displayName = (desiredDisplayName?.trim().isNotEmpty == true)
        ? desiredDisplayName!.trim()
        : (user.displayName?.isNotEmpty == true ? user.displayName! : finalHandle);

    // Cloud profile sync is best-effort. If Firestore rules refuse it
    // (permission-denied) or the network is down, the account is still valid:
    // keep going with the encrypted local profile instead of failing sign-in.
    try {
      await relay.publishUserStub(
        uid: user.uid,
        username: finalHandle,
        displayName: displayName,
        identityKey: pubKey,
        avatar: _selectedAvatar,
      );
    } catch (error) {
      debugPrint('Profile cloud sync unavailable; continuing offline: $error');
    }

    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion(
        uid: Value(user.uid),
        email: Value(user.email ?? ''),
        username: Value(finalHandle),
        displayName: Value(displayName),
        avatar: Value(_selectedAvatar),
        publicKey: Value(pubKey),
      ),
    );

    try {
      relay.startInboxListener(user.uid);
      p2p.startSignaling(user.uid);
    } catch (error) {
      debugPrint('Relay listeners unavailable; continuing offline: $error');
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
            title: const Text('Two-Factor Authentication'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Enter the 6-digit code from your Authenticator app.'),
                const SizedBox(height: 16),
                TextField(
                  controller: _totpCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    hintText: '000000',
                    errorText: dialogErr,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (security.verifyTotpCode(secret, _totpCtrl.text)) {
                    Navigator.of(ctx).pop(true);
                  } else {
                    setDialogState(() => dialogErr = 'Invalid 6-digit TOTP code');
                  }
                },
                child: const Text('Verify'),
              ),
            ],
          ),
        );
      },
    );
    return result ?? false;
  }

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  /// The only way errors reach the screen: always friendly, never raw codes.
  String _friendly(Object error) =>
      friendlyErrorMessage(error, isArabic: _isArabic);

  Future<void> _submitEmailAuth() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final authService = ref.read(authServiceProvider);
      UserCredential cred;

      if (_isRegister) {
        final desiredUser = _usernameCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
        // Username availability lives in the cloud; if the cloud cannot be
        // reached we do not block registration — profile sync runs later.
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
          debugPrint('Username availability check skipped (cloud unavailable): $error');
        }
        cred = await authService.registerWithEmail(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
        await cred.user?.updateDisplayName(_displayNameCtrl.text.trim());
        await _completePostSignIn(
          cred.user!,
          desiredUsername: desiredUser,
          desiredDisplayName: _displayNameCtrl.text.trim(),
        );
      } else {
        cred = await authService.signInWithEmail(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
        await _completePostSignIn(cred.user!);
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        // Guide returning users straight to the sign-in form.
        if (e.code == 'email-already-in-use') _isRegister = false;
        _error = _friendly(e);
      });
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final userCred = await ref.read(authServiceProvider).signInWithGoogle();
      if (userCred == null) return; // User closed the Google account picker.
      await _completePostSignIn(userCred.user!);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Local-First entry: creates/re-enters an encrypted on-device profile.
  /// No server, no account, no waiting — the user is inside the app at once.
  Future<void> _continueWithLocalAccount() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final displayName = _displayNameCtrl.text.trim().isNotEmpty
          ? _displayNameCtrl.text.trim()
          : (_emailCtrl.text.contains('@')
              ? _emailCtrl.text.split('@').first.trim()
              : (_isArabic ? 'مستخدم محلي' : 'Local User'));
      final username = _usernameCtrl.text.trim().isNotEmpty
          ? _usernameCtrl.text.trim()
          : displayName;
      await ref.read(localAccountServiceProvider).createOrEnterLocalAccount(
            displayName: displayName,
            username: username,
            avatar: _selectedAvatar,
          );
      if (mounted && widget.isAddingAnotherAccount) {
        Navigator.of(context).pop(true);
      }
      // Otherwise the root gate sees the new active local account and
      // automatically routes into the app.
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
          ? AppBar(title: const Text('Add Account'))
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
                        'End-to-End Encrypted · Local-First · Zero Cloud Storage',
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
                          decoration: const InputDecoration(
                            labelText: 'Unique @username',
                            prefixIcon: Icon(Icons.alternate_email_rounded),
                          ),
                          validator: (v) {
                            final clean = (v ?? '').trim().toLowerCase().replaceAll(RegExp(r'^@'), '');
                            if (!RegExp(r'^[a-z0-9_.]{3,24}$').hasMatch(clean)) {
                              return '3-24 chars: lowercase letters, numbers, _ or .';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _displayNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Display Name',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a display name' : null,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.password_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? 'Minimum 6 characters' : null,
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
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _busy ? null : _submitEmailAuth,
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_isRegister ? 'Create Encrypted Account' : 'Sign In'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _signInWithGoogle,
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 26),
                        label: Text(_isArabic ? 'المتابعة عبر جوجل' : 'Continue with Google'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _continueWithLocalAccount,
                        icon: const Icon(Icons.offline_bolt_rounded, size: 22),
                        label: Text(
                          _isArabic
                              ? 'الدخول بحساب محلي'
                              : 'Continue Offline / Local Account',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _isArabic
                            ? 'الحساب المحلي يعمل فوراً دون إنترنت، وتبقى بياناتك مشفرة على جهازك.'
                            : 'Local Account works instantly with no internet. Your data stays encrypted on this device.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _isRegister = !_isRegister;
                                  _error = null;
                                }),
                        child: Text(
                          _isRegister
                              ? 'Already have an account? Sign In'
                              : 'New to Chat Pro? Create an Account',
                        ),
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
