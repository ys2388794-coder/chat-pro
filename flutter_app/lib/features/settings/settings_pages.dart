import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/db/app_database.dart';
import '../../core/glass/glass_settings.dart';
import '../../core/glass/glass_tier.dart';
import '../../core/network/relay_repository.dart';
import '../../core/router/app_router.dart';
import '../../core/security/security_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/dark_trust_type.dart';
import '../../core/widgets/home_widget_service.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import 'settings_ui.dart';

/// The Settings sub-pages, one per section of the index.
///
/// Every control here existed in the single-page Settings screen and keeps its
/// logic, keys and services; only the surface changed. Nothing here shows a
/// count, a size or a name that is not read from the app at that moment.

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

// ---------------------------------------------------------------- Account

class SettingsAccountPage extends ConsumerWidget {
  const SettingsAccountPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(appDatabaseProvider);
    return SettingsPage(
      title: tr(context, ar: 'الحساب', en: 'Account'),
      children: [
        SettingsRow(
          title: tr(context, ar: 'تبديل الحساب', en: 'Switch account'),
          subtitle: tr(
            context,
            ar: 'بدّل أو أضف حسابًا محليًا آخر',
            en: 'Switch or add another local account',
          ),
          onTap: () => AccountSwitcherSheet.show(context),
        ),
        SettingsLabel(tr(context, ar: 'مفاتيح', en: 'Keys')),
        SettingsRow(
          title: tr(
            context,
            ar: 'مفتاح GIPHY المجاني',
            en: 'GIPHY free API key',
          ),
          subtitle: tr(
            context,
            ar: 'يفعّل البحث عن الصور المتحركة في استوديو الملصقات',
            en: 'Enables GIF search in the sticker and GIF studio',
          ),
          onTap: () async {
            final existing =
                await db.settingsDao.getString('byo_giphy_key') ?? '';
            if (!context.mounted) return;
            await _editKeyDialog(
              context,
              title: tr(context, ar: 'مفتاح GIPHY', en: 'GIPHY API key'),
              current: existing,
              onSave: (v) => db.settingsDao.setString('byo_giphy_key', v),
            );
          },
        ),
      ],
    );
  }
}

Future<void> _editKeyDialog(
  BuildContext context, {
  required String title,
  required String current,
  required Future<void> Function(String) onSave,
}) async {
  final ctrl = TextEditingController(text: current);
  await showSettingsDialog<void>(
    context,
    title: title,
    content: TextField(
      controller: ctrl,
      obscureText: true,
      decoration: settingsFieldDecoration(
        context,
        label: tr(
          context,
          ar: 'المفتاح (يُحفظ على الجهاز فقط)',
          en: 'API key (stored on this device only)',
        ),
      ),
    ),
    actions: [
      SettingsDialogAction(
        label: tr(context, ar: 'إلغاء', en: 'Cancel'),
        onPressed: () => Navigator.of(context).pop(),
      ),
      SettingsDialogAction(
        label: tr(context, ar: 'حفظ', en: 'Save'),
        onPressed: () async {
          await onSave(ctrl.text.trim());
          if (context.mounted) Navigator.of(context).pop();
        },
      ),
    ],
  );
  ctrl.dispose();
}

// ---------------------------------------------------------------- Privacy

class SettingsPrivacyPage extends ConsumerWidget {
  const SettingsPrivacyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(appDatabaseProvider);
    return SettingsPage(
      title: tr(context, ar: 'الخصوصية', en: 'Privacy'),
      children: [
        SettingsRow(
          title: tr(context, ar: 'الأصدقاء المقرّبون', en: 'Close friends'),
          subtitle: tr(
            context,
            ar: 'من يرى الملاحظات الخاصة وقصص الـ ٢٤ ساعة',
            en: 'Who sees private notes and 24 hour stories',
          ),
          onTap: () async {
            final me = await db.accountsDao.getActiveAccount();
            if (me == null || !context.mounted) return;
            await _openCloseFriends(context, db, me);
          },
        ),
      ],
    );
  }
}

Future<void> _openCloseFriends(
  BuildContext context,
  AppDatabase db,
  LocalAccount me,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DarkTrust.surface,
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scroll) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsLabel(
              tr(ctx, ar: 'الأصدقاء المقرّبون', en: 'Close friends'),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                kSettingsMarginH + 4,
                0,
                kSettingsMarginH + 4,
                14,
              ),
              child: Text(
                tr(
                  ctx,
                  ar: 'الأصدقاء المحددون يرون ملاحظاتك الخاصة وقصص الـ ٢٤ ساعة.',
                  en: 'Selected friends can see your close friends notes and 24 hour stories.',
                ),
                style: DarkTrustType.secondary(isArabic(ctx)),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<Contact>>(
                stream: db.contactsDao.watchContacts(me.uid),
                builder: (_, snap) {
                  final contacts = snap.data ?? const <Contact>[];
                  if (contacts.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(kSettingsMarginH + 4),
                      child: Text(
                        tr(
                          ctx,
                          ar: 'أضف جهات اتصال أولًا بالبحث عن @اسم_المستخدم.',
                          en: 'Add contacts first by searching @usernames.',
                        ),
                        style: DarkTrustType.secondary(isArabic(ctx)),
                      ),
                    );
                  }
                  return ListView.builder(
                    controller: scroll,
                    itemCount: contacts.length,
                    itemBuilder: (_, i) {
                      final c = contacts[i];
                      return SettingsSwitchRow(
                        title: c.privateNickname ?? c.displayName,
                        subtitle: bidiIsolate('@${c.username}'),
                        value: c.isCloseFriend,
                        onChanged: (v) =>
                            db.contactsDao.setCloseFriend(me.uid, c.peerUid, v),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

// --------------------------------------------------------------- Security

class SettingsSecurityPage extends ConsumerStatefulWidget {
  const SettingsSecurityPage({super.key});

  @override
  ConsumerState<SettingsSecurityPage> createState() =>
      _SettingsSecurityPageState();
}

class _SettingsSecurityPageState extends ConsumerState<SettingsSecurityPage> {
  bool _hasPin = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  String? _totpSecret;
  int _recoveryRemaining = 0;
  LocalAccount? _me;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sec = ref.read(securityServiceProvider);
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    final hasPin = await sec.hasMasterPin();
    final bioAvail = await sec.isBiometricAvailable();
    final bioEn = await sec.isBiometricEnabled();
    final totp = me != null ? await sec.getTotpSecret(me.uid) : null;
    final recovery = me != null && totp != null
        ? await sec.totpRecoveryCodesRemaining(me.uid)
        : 0;
    if (!mounted) return;
    setState(() {
      _me = me;
      _hasPin = hasPin;
      _biometricAvailable = bioAvail;
      _biometricEnabled = bioEn;
      _totpSecret = totp;
      _recoveryRemaining = recovery;
    });
  }

  Future<void> _configurePin() async {
    final sec = ref.read(securityServiceProvider);
    final ctrl = TextEditingController();
    await showSettingsDialog<void>(
      context,
      title: tr(
        context,
        ar: 'رمز القفل الرئيسي',
        en: 'App master PIN or password',
      ),
      content: TextField(
        controller: ctrl,
        obscureText: true,
        decoration: settingsFieldDecoration(
          context,
          label: tr(
            context,
            ar: 'رمز أو كلمة مرور جديدة (٤ أحرف على الأقل)',
            en: 'New PIN or password (at least 4 characters)',
          ),
        ),
      ),
      actions: [
        if (_hasPin)
          SettingsDialogAction(
            label: tr(context, ar: 'إزالة القفل', en: 'Remove lock'),
            destructive: true,
            onPressed: () async {
              await sec.clearMasterPin();
              await _load();
              if (mounted) Navigator.of(context).pop();
            },
          ),
        SettingsDialogAction(
          label: tr(context, ar: 'إلغاء', en: 'Cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        SettingsDialogAction(
          label: tr(context, ar: 'حفظ', en: 'Save'),
          onPressed: () async {
            if (ctrl.text.trim().length < 4) return;
            await sec.setMasterPin(ctrl.text.trim());
            await _load();
            if (mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
    ctrl.dispose();
  }

  /// Two-step is only allowed to exist behind an app PIN. The PIN is what
  /// turns it off from the unlock challenge if the authenticator is lost, so
  /// asking for it here is what keeps a lost phone from becoming a locked-out
  /// account.
  Future<bool> _ensurePinBeforeTotp() async {
    final sec = ref.read(securityServiceProvider);
    if (await sec.hasMasterPin()) return true;
    if (!mounted) return false;
    final proceed = await showSettingsDialog<bool>(
      context,
      title: tr(
        context,
        ar: 'أولاً رمز القفل الرئيسي',
        en: 'Set an app PIN first',
      ),
      content: Text(
        tr(
          context,
          ar: 'التحقق بخطوتين يحتاج طريقاً للعودة. رمز القفل الرئيسي يفتح التطبيق ويمكنه إيقاف التحقق بخطوتين إذا فقدت تطبيق المصادقة، لذا اضبطه أولاً.',
          en: 'Two-step verification needs a way back in. The app master PIN unlocks the app and can switch two-step off if you lose the authenticator, so set one first.',
        ),
        style: DarkTrustType.secondary(
          isArabic(context),
          color: DarkTrust.text,
        ),
      ),
      actions: [
        SettingsDialogAction(
          label: tr(context, ar: 'إلغاء', en: 'Cancel'),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        SettingsDialogAction(
          label: tr(context, ar: 'متابعة', en: 'Continue'),
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (proceed != true) return false;
    await _configurePin();
    if (!mounted) return false;
    return sec.hasMasterPin();
  }

  Future<void> _showRecoveryCodes(List<String> codes) async {
    if (!mounted) return;
    await showSettingsDialog<void>(
      context,
      title: tr(context, ar: 'رموز الاستعادة', en: 'Recovery codes'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              context,
              ar: 'احفظ هذه الرموز في مكان آمن. كل رمز يفتح التطبيق مرة واحدة إذا فقدت تطبيق المصادقة. لن تُعرض مرة أخرى.',
              en: 'Save these somewhere safe. Each code opens the app once if you lose the authenticator. They are not shown again.',
            ),
            style: DarkTrustType.secondary(
              isArabic(context),
              color: DarkTrust.text,
            ),
          ),
          const SizedBox(height: 12),
          // Codes are data: always left to right, never reordered by Arabic.
          Directionality(
            textDirection: TextDirection.ltr,
            child: SelectableText(
              codes.join('\n'),
              style: DarkTrustType.body(
                false,
                weight: FontWeight.w500,
              ).copyWith(height: 1.6, letterSpacing: 1),
            ),
          ),
        ],
      ),
      actions: [
        SettingsDialogAction(
          label: tr(context, ar: 'حفظتها', en: 'I saved them'),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Future<void> _setupTotp(LocalAccount me) async {
    final sec = ref.read(securityServiceProvider);
    if (!await _ensurePinBeforeTotp()) return;
    if (!mounted) return;
    final newSecret = sec.generateTotpSecret();
    final uri = sec.buildOtpAuthUri(
      secret: newSecret,
      accountLabel: me.email.isNotEmpty ? me.email : me.username,
    );
    final codeCtrl = TextEditingController();
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final ar = isArabic(ctx);
          return SettingsAlertDialog(
            title: tr(
              ctx,
              ar: 'تفعيل التحقق بخطوتين',
              en: 'Two-step verification',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      ctx,
                      ar: 'امسح الرمز في Google Authenticator أو Authy ثم أدخل الرمز المكوّن من ٦ أرقام:',
                      en: 'Scan this code in Google Authenticator or Authy, then enter the 6-digit code:',
                    ),
                    style: DarkTrustType.secondary(ar, color: DarkTrust.text),
                  ),
                  const SizedBox(height: 14),
                  // A QR code needs a light ground to scan, so it keeps white
                  // in both brightnesses.
                  Container(
                    color: const Color(0xFFFFFFFF),
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(data: uri, size: 160),
                  ),
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      newSecret,
                      style: DarkTrustType.caption(
                        false,
                        color: DarkTrust.textSecondary,
                      ).copyWith(letterSpacing: 1),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    decoration: settingsFieldDecoration(
                      ctx,
                      label: tr(
                        ctx,
                        ar: 'الرمز المكوّن من ٦ أرقام',
                        en: '6-digit code',
                      ),
                      error: err,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              SettingsDialogAction(
                label: tr(ctx, ar: 'إلغاء', en: 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              SettingsDialogAction(
                label: tr(ctx, ar: 'تفعيل', en: 'Enable'),
                onPressed: () async {
                  if (sec.verifyTotpCode(newSecret, codeCtrl.text)) {
                    // Codes first: the secret is not stored until a way back
                    // in exists, so a crash between the two leaves two-step
                    // off rather than a secret with no recovery.
                    final codes = await sec.createTotpRecoveryCodes(me.uid);
                    await sec.saveTotpSecret(me.uid, newSecret);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (!mounted) return;
                    await _load();
                    await _showRecoveryCodes(codes);
                  } else {
                    setDialogState(
                      () => err = tr(
                        ctx,
                        ar: 'الرمز غير صحيح',
                        en: 'Invalid code',
                      ),
                    );
                  }
                },
              ),
            ],
          );
        },
      ),
    );
    codeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    return SettingsPage(
      title: tr(context, ar: 'الأمان', en: 'Security'),
      children: [
        SettingsRow(
          title: tr(
            context,
            ar: 'رمز القفل الرئيسي',
            en: 'App master PIN or password',
          ),
          subtitle: _hasPin
              ? tr(
                  context,
                  ar: 'مفعّل، يحمي التطبيق والمحادثات المقفلة',
                  en: 'On, protects the app and locked chats',
                )
              : tr(context, ar: 'متوقف', en: 'Off'),
          onTap: _configurePin,
        ),
        if (_biometricAvailable && _hasPin)
          SettingsSwitchRow(
            title: tr(context, ar: 'الفتح بالبصمة', en: 'Biometric unlock'),
            subtitle: tr(
              context,
              ar: 'بصمة الإصبع أو الوجه',
              en: 'Fingerprint or face',
            ),
            value: _biometricEnabled,
            onChanged: (v) async {
              await ref.read(securityServiceProvider).setBiometricEnabled(v);
              if (mounted) setState(() => _biometricEnabled = v);
            },
          ),
        SettingsRow(
          title: tr(context, ar: 'التحقق بخطوتين', en: 'Two-step verification'),
          subtitle: _totpSecret != null
              ? tr(context, ar: 'مفعّل (RFC 6238)', en: 'On (RFC 6238)')
              : tr(context, ar: 'غير مُعدّ', en: 'Not set up'),
          onTap: _totpSecret == null && me != null
              ? () => _setupTotp(me)
              : null,
          trailing: _totpSecret != null && me != null
              ? SettingsDialogAction(
                  label: tr(context, ar: 'إيقاف', en: 'Disable'),
                  destructive: true,
                  onPressed: () async {
                    await ref.read(securityServiceProvider).disableTotp(me.uid);
                    await _load();
                  },
                )
              : null,
        ),
        if (_totpSecret != null && me != null)
          SettingsRow(
            title: tr(context, ar: 'رموز الاستعادة', en: 'Recovery codes'),
            subtitle: _recoveryRemaining > 0
                ? tr(
                    context,
                    ar: '$_recoveryRemaining رموز متبقية، كل رمز يعمل مرة واحدة',
                    en: '$_recoveryRemaining left, each works once',
                  )
                : tr(
                    context,
                    ar: 'لا توجد رموز متبقية — أنشئ رموزاً جديدة',
                    en: 'None left — create new codes',
                  ),
            onTap: () async {
              final replace = _recoveryRemaining == 0
                  ? true
                  : await showSettingsDialog<bool>(
                      context,
                      title: tr(
                        context,
                        ar: 'رموز استعادة جديدة',
                        en: 'New recovery codes',
                      ),
                      content: Text(
                        tr(
                          context,
                          ar: 'الرموز الحالية ستتوقف عن العمل فوراً.',
                          en: 'The codes you have now stop working straight away.',
                        ),
                        style: DarkTrustType.secondary(
                          isArabic(context),
                          color: DarkTrust.text,
                        ),
                      ),
                      actions: [
                        SettingsDialogAction(
                          label: tr(context, ar: 'إلغاء', en: 'Cancel'),
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                        SettingsDialogAction(
                          label: tr(context, ar: 'إنشاء', en: 'Create'),
                          onPressed: () => Navigator.of(context).pop(true),
                        ),
                      ],
                    );
              if (replace != true) return;
              final codes = await ref
                  .read(securityServiceProvider)
                  .createTotpRecoveryCodes(me.uid);
              await _load();
              await _showRecoveryCodes(codes);
            },
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Chats

class SettingsChatsPage extends StatelessWidget {
  const SettingsChatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr(context, ar: 'المحادثات', en: 'Chats'),
      children: [
        SettingsRow(
          title: tr(context, ar: 'المظهر', en: 'Appearance'),
          subtitle: tr(
            context,
            ar: 'السمة، الزجاج، ودجات الشاشة الرئيسية',
            en: 'Theme, glass, home screen widgets',
          ),
          onTap: () => _push(context, const SettingsAppearancePage()),
        ),
      ],
    );
  }
}

class SettingsAppearancePage extends ConsumerWidget {
  const SettingsAppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = ref.watch(glassSettingsProvider);
    final ar = isArabic(context);

    return SettingsPage(
      title: tr(context, ar: 'المظهر', en: 'Appearance'),
      eyebrow: tr(context, ar: 'المحادثات', en: 'CHATS'),
      children: [
        SettingsLabel(tr(context, ar: 'المؤثرات', en: 'Effects')),
        SettingsSwitchRow(
          title: tr(
            context,
            ar: 'تقليل المؤثرات البصرية',
            en: 'Reduce visual effects',
          ),
          subtitle: tr(
            context,
            ar: 'أسطح مسطحة بتصميم Material 3، بدون زجاج',
            en: 'Flat Material 3 surfaces, no glass',
          ),
          value: glass.reduceEffects,
          onChanged: (v) => glass.reduceEffects = v,
        ),
        SettingsLabel(tr(context, ar: 'جودة الزجاج', en: 'Glass quality')),
        for (final tier in GlassTier.values)
          SettingsRow(
            title: _tierLabel(tier, ar),
            subtitle: _tierDetail(tier, ar),
            enabled: !glass.reduceEffects,
            onTap: () => glass.setTier(tier),
            trailing: SettingsCheckMark(selected: glass.tier == tier),
          ),
        if (glass.reduceEffects)
          SettingsNote(
            tr(
              context,
              ar: 'الأسطح مسطحة الآن، لذا لا يغيّر اختيار الجودة شيئًا.',
              en: 'Surfaces are flat right now, so the quality choice does not change anything.',
            ),
          ),
        SettingsLabel(tr(context, ar: 'الأداء', en: 'Performance')),
        _GlassDiagnostics(ar: ar),
        SettingsLabel(tr(context, ar: 'الشاشة الرئيسية', en: 'Home screen')),
        SettingsRow(
          title: tr(context, ar: 'مزامنة الودجات الآن', en: 'Sync widgets now'),
          subtitle: tr(
            context,
            ar: 'تحدّث المحادثات المثبتة والملاحظات والسلاسل',
            en: 'Updates pinned chats, live notes and streaks',
          ),
          onTap: () async {
            await ref.read(homeWidgetServiceProvider).syncAllWidgets();
            if (context.mounted)
              showSettingsToast(
                context,
                tr(context, ar: 'تم تحديث الودجات', en: 'Widgets updated'),
              );
          },
        ),
      ],
    );
  }
}

String _tierLabel(GlassTier t, bool ar) => switch (t) {
  GlassTier.full => ar ? 'كاملة' : 'Full',
  GlassTier.reduced => ar ? 'مخفضة' : 'Reduced',
  GlassTier.staticTexture => ar ? 'ثابتة' : 'Static',
};

String _tierDetail(GlassTier t, bool ar) => switch (t) {
  GlassTier.full =>
    ar ? 'كل سطح يقرأ الخلفية' : 'Every surface samples the backdrop',
  GlassTier.reduced =>
    ar
        ? 'زجاج بدون دمج ولا حركة هندسية'
        : 'Glass without the blend group or geometry motion',
  GlassTier.staticTexture =>
    ar
        ? 'نسيج زجاجي جاهز، بدون قراءة الخلفية'
        : 'A baked glass texture, no backdrop sampling',
};

/// Live frame rate and the tier actually in force.
///
/// The value is the package's own estimate (mean frame time over the last 45
/// frames), not a guess, and it comes from the shared monitor the provider
/// owns, so the row never runs a timer of its own.
class _GlassDiagnostics extends ConsumerWidget {
  const _GlassDiagnostics({required this.ar});

  final bool ar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = ref.watch(glassSettingsProvider);
    // The provider owns the monitor's lifecycle (it starts it and stops it on
    // dispose). This row never starts or stops it and runs no timer of its
    // own: it reads the estimate once per build, which is enough for a
    // diagnostic. A periodic Timer here kept pumpAndSettle-based widget tests
    // spinning forever.
    final monitor = ref.watch(glassMonitorProvider);
    final fps = monitor.estimatedFps;
    final refraction = glass.realGlass.value;
    final state = glass.reduceEffects
        ? (ar ? 'مسطح' : 'Flat')
        : _tierLabel(glass.tier, ar);
    final suffix = refraction == false
        ? (ar ? ' · بدون انكسار' : ' · no refraction')
        : '';
    return SettingsRow(
      title: ar ? 'معدل الإطارات' : 'Live frame rate',
      subtitle: localizeDigits(context, '${fps.round()} fps · $state$suffix'),
    );
  }
}

// ---------------------------------------------------------- Notifications

class SettingsNotificationsPage extends ConsumerStatefulWidget {
  const SettingsNotificationsPage({super.key});

  @override
  ConsumerState<SettingsNotificationsPage> createState() =>
      _SettingsNotificationsPageState();
}

class _SettingsNotificationsPageState
    extends ConsumerState<SettingsNotificationsPage> {
  bool _muteMessages = false;
  bool _muteCalls = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dao = ref.read(appDatabaseProvider).settingsDao;
    final m = (await dao.getString('mute_messages')) == 'true';
    final c = (await dao.getString('mute_calls')) == 'true';
    if (!mounted) return;
    setState(() {
      _muteMessages = m;
      _muteCalls = c;
    });
  }

  Future<void> _set(String key, bool v, void Function() apply) async {
    await ref.read(appDatabaseProvider).settingsDao.setString(key, '$v');
    if (mounted) setState(apply);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr(context, ar: 'الإشعارات', en: 'Notifications'),
      children: [
        SettingsLabel(tr(context, ar: 'الرسائل', en: 'Messages')),
        SettingsSwitchRow(
          title: tr(
            context,
            ar: 'كتم كل إشعارات الرسائل',
            en: 'Mute all message notifications',
          ),
          subtitle: tr(
            context,
            ar: 'الرسائل تصل وتُخزَّن، لكنها لا ترفع عدّاد غير المقروء. المحادثات المكتومة وحدها تبقى صامتة أيضاً.',
            en: 'Messages still arrive and are stored, but they do not raise the unread badge. Chats you muted one by one stay silent too.',
          ),
          value: _muteMessages,
          onChanged: (v) => _set('mute_messages', v, () => _muteMessages = v),
        ),
        SettingsLabel(tr(context, ar: 'المكالمات', en: 'Calls')),
        SettingsSwitchRow(
          title: tr(
            context,
            ar: 'كتم كل المكالمات الواردة',
            en: 'Mute all incoming calls',
          ),
          subtitle: tr(
            context,
            ar: 'نوافذ المكالمات تبقى صامتة',
            en: 'Incoming call popups stay silent',
          ),
          value: _muteCalls,
          onChanged: (v) => _set('mute_calls', v, () => _muteCalls = v),
        ),
      ],
    );
  }
}

// ------------------------------------------------------- Storage and data

class SettingsStoragePage extends ConsumerStatefulWidget {
  const SettingsStoragePage({super.key});

  @override
  ConsumerState<SettingsStoragePage> createState() =>
      _SettingsStoragePageState();
}

class _SettingsStoragePageState extends ConsumerState<SettingsStoragePage> {
  String? _sizeLabel;
  Map<String, int>? _quota;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<int> _storageBytes() async {
    final docs = await getApplicationDocumentsDirectory();
    var total = 0;
    if (await docs.exists()) {
      await for (final e in docs.list(recursive: true, followLinks: false)) {
        if (e is File) total += await e.length();
      }
    }
    return total;
  }

  Future<void> _load() async {
    final quota = await ref.read(relayRepositoryProvider).getTodayQuotaUsage();
    final bytes = await _storageBytes();
    if (!mounted) return;
    setState(() {
      _quota = quota;
      _sizeLabel = '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    });
  }

  Future<void> _clearCache() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'received_media'));
    if (await dir.exists()) await dir.delete(recursive: true);
    await _load();
    if (mounted)
      showSettingsToast(
        context,
        tr(
          context,
          ar: 'تم مسح ذاكرة الوسائط المؤقتة',
          en: 'Temporary media cache cleared',
        ),
      );
  }

  Future<void> _exportBackup() async {
    final docs = await getApplicationDocumentsDirectory();
    final file = File(p.join(docs.path, 'chat_pro_v41.sqlite'));
    if (!await file.exists()) return;
    await Share.shareXFiles([
      XFile(file.path),
    ], text: 'Chat Pro local SQLite backup');
  }

  @override
  Widget build(BuildContext context) {
    final size = _sizeLabel;
    final quota = _quota;
    return SettingsPage(
      title: tr(context, ar: 'التخزين والبيانات', en: 'Storage and data'),
      children: [
        SettingsRow(
          title: tr(
            context,
            ar: 'المساحة المستخدمة على الجهاز',
            en: 'Used on this device',
          ),
          subtitle: quota == null
              ? null
              : localizeDigits(
                  context,
                  tr(
                    context,
                    ar: 'عمليات Spark اليوم: ${quota['writes']} كتابة / ${quota['reads']} قراءة',
                    en: 'Spark operations today: ${quota['writes']} writes / ${quota['reads']} reads',
                  ),
                ),
          meta: size == null ? null : localizeDigits(context, size),
        ),
        SettingsRow(
          title: tr(
            context,
            ar: 'مسح ذاكرة الوسائط المؤقتة',
            en: 'Clear temporary media cache',
          ),
          onTap: _clearCache,
        ),
        SettingsRow(
          title: tr(
            context,
            ar: 'تصدير نسخة SQLite احتياطية (غير مشفّرة)',
            en: 'Export local SQLite backup (not encrypted)',
          ),
          onTap: _exportBackup,
        ),
        SettingsLabel(tr(context, ar: 'النقل', en: 'Migration')),
        SettingsRow(
          title: tr(
            context,
            ar: 'النقل عبر Wi-Fi أو QR واستيراد واتساب',
            en: 'Wi-Fi or QR migration, WhatsApp importer',
          ),
          onTap: () => _push(context, const MigrationAndImportScreen()),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- App language

class SettingsLanguagePage extends ConsumerWidget {
  const SettingsLanguagePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(appDatabaseProvider);
    final current = ref.watch(localeProvider)?.languageCode ?? 'en';

    Widget row(String code, String label) => SettingsRow(
      title: label,
      onTap: () {
        ref.read(localeProvider.notifier).state = Locale(code);
        db.settingsDao.setString('locale_code', code);
      },
      trailing: SettingsCheckMark(selected: current == code),
    );

    return SettingsPage(
      title: tr(context, ar: 'لغة التطبيق', en: 'App language'),
      children: [
        row('en', 'English'),
        row('ar', 'العربية'),
        SettingsNote(
          tr(
            context,
            ar: 'العربية تقلب اتجاه الواجهة من اليمين إلى اليسار تلقائيًا.',
            en: 'Arabic switches the layout to right to left automatically.',
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------ Help and feedback

class SettingsHelpPage extends StatelessWidget {
  const SettingsHelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr(context, ar: 'المساعدة والملاحظات', en: 'Help and feedback'),
      children: [
        SettingsLabel(tr(context, ar: 'المساعد', en: 'Assistant')),
        SettingsRow(
          title: 'Google Gemini',
          subtitle: tr(
            context,
            ar: 'مساعد مدمج مثبّت في المحادثات ("ابحث أو اسأل Gemini"). مفتاح الواجهة موجود على الخادم فقط، وليس في التطبيق.',
            en: 'Built-in assistant pinned in Chats ("Search or ask Gemini"). The API key lives only on the server, never in the app.',
          ),
        ),
      ],
    );
  }
}
