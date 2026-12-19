import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/app_theme.dart';
import 'supabase_auth_service.dart';

/// The password rule the sign-up form already applies, in one place so the
/// reset screen cannot drift from it.
String? passwordRuleError(String? value, {required bool isArabic}) {
  if (value == null || value.isEmpty) {
    return isArabic ? 'اكتب كلمة السر' : 'Enter a password';
  }
  if (value.length < SupabaseAuthService.minPasswordLength) {
    return isArabic ? '8 أحرف على الأقل' : 'Minimum 8 characters';
  }
  return null;
}

/// The two steps of a forgotten password: ask for the email, then set the new
/// one on the session the emailed link brings back.
///
/// Both steps say what happened in plain words, in the app's language, and
/// neither one reveals whether an address has an account here.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail});

  /// What the person already typed on the sign-in form.
  final String? initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailCtrl = TextEditingController(
    text: widget.initialEmail ?? '',
  );
  bool _busy = false;
  bool _sent = false;
  String _sentTo = '';
  String? _error;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final address = _emailCtrl.text.trim();
    try {
      await ref.read(authServiceProvider).sendPasswordReset(address);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _sent = true;
        _sentTo = address;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyErrorMessage(error, isArabic: _isArabic);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_t('استعادة كلمة السر', 'Reset your password'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: FlatSurfaceCard(
                padding: const EdgeInsets.all(24),
                radius: 20,
                child: _sent ? _sentBody(theme) : _formBody(theme),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _formBody(ThemeData theme) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _hero(Icons.lock_reset_rounded)),
          const SizedBox(height: 14),
          Text(
            _t('نسيت كلمة السر؟', 'Forgot your password?'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _t(
              'اكتب الإيميل اللي سجّلت بيه، وهنبعتلك لينك تغيّر بيه كلمة السر.',
              'Enter the email you signed up with and we will send you a link to change your password.',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            onFieldSubmitted: (_) => _send(),
            decoration: InputDecoration(
              labelText: _t('البريد الإلكتروني', 'Email'),
              prefixIcon: const Icon(Icons.alternate_email_rounded),
            ),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) {
                return _t('اكتب بريدك الإلكتروني', 'Enter your email');
              }
              final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text);
              return valid
                  ? null
                  : _t('أدخل بريداً صحيحاً', 'Enter a valid email');
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ResetErrorBox(message: _error!),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_t('ابعت لينك الاستعادة', 'Send the reset link')),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
            child: Text(_t('رجعت فاكرها؟ سجّل الدخول', 'Remembered it? Sign in')),
          ),
        ],
      ),
    );
  }

  Widget _sentBody(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: DarkTrust.accentGlow,
            ),
            child: const Icon(
              Icons.mark_email_read_rounded,
              size: 32,
              color: DarkTrust.accent,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _t('بص على إيميلك', 'Check your email'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'لو الإيميل ده مسجّل عندنا، اللينك في الطريق دلوقتي. افتح اللينك من الموبايل وهترجع هنا على طول تكتب كلمة السر الجديدة.',
            'If that email has an account here, the link is on its way. Open it on this phone and you will come straight back here to set the new password.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _sentTo,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: DarkTrust.text,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _t(
            'مش لاقيه؟ بص في مجلد الرسائل غير المرغوب فيها، أو استنى دقيقة وابعت تاني.',
            'Not there? Check the spam folder, or wait a minute and send it again.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ResetErrorBox(message: _error!),
        ],
        const SizedBox(height: 18),
        OutlinedButton(
          onPressed: _busy ? null : _send,
          child: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_t('ابعت تاني', 'Send it again')),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          child: Text(_t('رجوع لتسجيل الدخول', 'Back to sign in')),
        ),
      ],
    );
  }

  Widget _hero(IconData icon) {
    return Container(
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
      child: Icon(icon, size: 32, color: DarkTrust.text),
    );
  }
}

/// The return from the emailed link: the same password rule as sign-up, the
/// same friendly failures, and a way out when the link is already spent.
class SetNewPasswordScreen extends ConsumerStatefulWidget {
  const SetNewPasswordScreen({super.key});

  @override
  ConsumerState<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends ConsumerState<SetNewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  bool _done = false;
  bool _expired = false;
  String? _error;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(authServiceProvider);
    try {
      await service.updatePassword(_passwordCtrl.text);
      await service.completeRecovery();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = true;
      });
    } catch (error) {
      if (!mounted) return;
      final expired =
          error is AuthFailure && error.code == 'reset_link_expired';
      setState(() {
        _busy = false;
        _expired = expired;
        _error = friendlyErrorMessage(error, isArabic: _isArabic);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_t('كلمة سر جديدة', 'New password'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: FlatSurfaceCard(
                padding: const EdgeInsets.all(24),
                radius: 20,
                child: _done ? _doneBody(theme) : _formBody(theme),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _formBody(ThemeData theme) {
    final longEnough =
        _passwordCtrl.text.length >= SupabaseAuthService.minPasswordLength;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('اختار كلمة سر جديدة', 'Choose a new password'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _t(
              'اللينك فتح خلاص وحسابك جاهز. اكتب كلمة السر الجديدة وهتدخل على طول.',
              'The link is open and your account is ready. Set the new password and you go straight in.',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _passwordCtrl,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.newPassword],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: _t('كلمة السر الجديدة', 'New password'),
              prefixIcon: const Icon(Icons.password_rounded),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            validator: (value) => passwordRuleError(value, isArabic: _isArabic),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                longEnough
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 15,
                color: longEnough
                    ? DarkTrust.accent
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _t(
                    '8 أحرف على الأقل · تجنّب كلمات المرور الشائعة أو المسرّبة',
                    'At least 8 characters · avoid common or breached passwords',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _confirmCtrl,
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: _t('تأكيد كلمة السر', 'Confirm the password'),
              prefixIcon: const Icon(Icons.lock_outline_rounded),
            ),
            validator: (value) {
              final rule = passwordRuleError(value, isArabic: _isArabic);
              if (rule != null) return rule;
              if (value != _passwordCtrl.text) {
                return _t('الكلمتين مش زي بعض', 'The two passwords do not match');
              }
              return null;
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ResetErrorBox(message: _error!),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_t('احفظ كلمة السر', 'Save the password')),
          ),
          if (_expired) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      ref.read(authServiceProvider).discardRecovery();
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => const ForgotPasswordScreen(),
                        ),
                      );
                    },
              child: Text(_t('ابعت لينك جديد', 'Send a new link')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _doneBody(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: DarkTrust.accentGlow,
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 34,
              color: DarkTrust.accent,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _t('اتغيّرت كلمة السر', 'Password changed'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'تقدر تدخل بكلمة السر الجديدة من أي جهاز. إحنا داخلين بحسابك دلوقتي.',
            'You can sign in with the new password from any device. You are signed in here already.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).popUntil((route) => route.isFirst),
          child: Text(_t('يلا بينا', 'Continue')),
        ),
      ],
    );
  }

}


/// One red box for a failure the screen already worded, used by both steps.
class _ResetErrorBox extends StatelessWidget {
  const _ResetErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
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
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
