import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/router/app_router.dart';
import '../../core/security/security_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/home_widget_service.dart';
import '../ai/gemini_chat_screen.dart';
import '../appearance/appearance_screen.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import 'settings_ui.dart';
import '../../core/config/giphy_key.dart';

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
          subtitle: tr(context, ar: 'بدّل أو أضف حسابًا محليًا آخر', en: 'Switch or add another local account'),
          onTap: () => AccountSwitcherSheet.show(context),
        ),
        SettingsLabel(tr(context, ar: 'مفاتيح', en: 'Keys')),
        SettingsRow(
          title: tr(context, ar: 'مفتاح GIPHY المجاني', en: 'GIPHY free API key'),
          subtitle: tr(context, ar: 'يفعّل البحث عن الصور المتحركة في استوديو الملصقات', en: 'Enables GIF search in the sticker and GIF studio'),
          onTap: () async {
            // Shows the built-in key as already set, so the field is never
            // empty on a fresh install.
            final existing =
                resolveGiphyKey(await db.settingsDao.getString(kGiphyKeySetting));
            if (!context.mounted) return;
            await _editKeyDialog(
              context,
              title: tr(context, ar: 'مفتاح GIPHY', en: 'GIPHY API key'),
              current: existing,
              onSave: (v) => db.settingsDao.setString(kGiphyKeySetting, v),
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
        label: tr(context, ar: 'المفتاح (يُحفظ على الجهاز فقط)', en: 'API key (stored on this device only)'),
      ),
    ),
    actions: [
      SettingsDialogAction(label: tr(context, ar: 'إلغاء', en: 'Cancel'), onPressed: () => Navigator.of(context).pop()),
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

class SettingsPrivacyPage extends ConsumerStatefulWidget {
  const SettingsPrivacyPage({super.key});

  @override
  ConsumerState<SettingsPrivacyPage> createState() => _SettingsPrivacyPageState();
}

class _SettingsPrivacyPageState extends ConsumerState<SettingsPrivacyPage> {
  bool _readReceipts = true;
  bool _showLastSeen = true;
  bool _showProfilePhoto = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dao = ref.read(appDatabaseProvider).settingsDao;
    final receipts = await dao.getString(readReceiptsKey);
    final lastSeen = await dao.getString(showLastSeenKey);
    final photo = await dao.getString(showProfilePhotoKey);
    if (!mounted) return;
    setState(() {
      _readReceipts = readReceiptsEnabled(receipts);
      _showLastSeen = privacyFlagEnabled(lastSeen);
      _showProfilePhoto = privacyFlagEnabled(photo);
    });
    // The profile row is the truth; the stored values above only cover the
    // moment before the server answers, and being offline.
    final remote = await ref.read(supabaseServiceProvider).readProfilePrivacy();
    if (!mounted || remote == null) return;
    setState(() {
      _showLastSeen = remote['show_last_seen'] ?? _showLastSeen;
      _showProfilePhoto = remote['show_profile_photo'] ?? _showProfilePhoto;
    });
    await _rememberSwitches();
  }

  Future<void> _rememberSwitches() async {
    final dao = ref.read(appDatabaseProvider).settingsDao;
    await dao.setString(showLastSeenKey, '$_showLastSeen');
    await dao.setString(showProfilePhotoKey, '$_showProfilePhoto');
  }

  Future<void> _setReadReceipts(bool value) async {
    setState(() => _readReceipts = value);
    await ref
        .read(appDatabaseProvider)
        .settingsDao
        .setString(readReceiptsKey, '$value');
  }

  /// Flips one of the two switches, writes the choice to the profile row, and
  /// puts it back when the server did not take it.
  ///
  /// The database is what enforces both (the view masks last seen and the
  /// photo for everyone but the owner, and the avatar storage policy refuses
  /// the file), so a switch that only looks off would be a lie on screen.
  Future<void> _setPrivacy({bool? lastSeen, bool? photo}) async {
    final beforeLastSeen = _showLastSeen;
    final beforePhoto = _showProfilePhoto;
    setState(() {
      if (lastSeen != null) _showLastSeen = lastSeen;
      if (photo != null) _showProfilePhoto = photo;
    });
    final saved = await ref
        .read(supabaseServiceProvider)
        .setProfilePrivacy(showLastSeen: lastSeen, showProfilePhoto: photo);
    if (!mounted) return;
    if (!saved) {
      setState(() {
        _showLastSeen = beforeLastSeen;
        _showProfilePhoto = beforePhoto;
      });
      showSettingsToast(
        context,
        tr(
          context,
          ar: 'محتاجين اتصال عشان نحفظ الإعداد ده',
          en: 'A connection is needed to save this setting',
        ),
      );
      return;
    }
    await _rememberSwitches();
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.read(appDatabaseProvider);
    return SettingsPage(
      title: tr(context, ar: 'الخصوصية', en: 'Privacy'),
      children: [
        SettingsRow(
          title: tr(context, ar: 'إشعارات القراءة', en: 'Read receipts'),
          subtitle: tr(
            context,
            ar: 'لما تقفلها، اللي بتراسله مش هيعرف إنك قريت الرسالة',
            en: 'When off, people you message will not see that you read it',
          ),
          trailing: Switch(
            value: _readReceipts,
            onChanged: _setReadReceipts,
          ),
        ),
        SettingsRow(
          title: tr(context, ar: 'آخر ظهور', en: 'Last seen'),
          subtitle: tr(
            context,
            ar: 'لما تقفلها، محدش هيعرف آخر مرة كنت متصل فيها',
            en: 'When off, nobody sees when you were last online',
          ),
          trailing: Switch(
            value: _showLastSeen,
            onChanged: (value) => _setPrivacy(lastSeen: value),
          ),
        ),
        SettingsRow(
          title: tr(context, ar: 'صورة البروفايل', en: 'Profile photo'),
          subtitle: tr(
            context,
            ar: 'لما تقفلها، صورتك مش هتظهر لأي حد تاني',
            en: 'When off, your photo is not shown to anyone else',
          ),
          trailing: Switch(
            value: _showProfilePhoto,
            onChanged: (value) => _setPrivacy(photo: value),
          ),
        ),
        SettingsRow(
          title: tr(context, ar: 'الأصدقاء المقرّبون', en: 'Close friends'),
          subtitle: tr(context, ar: 'من يرى الملاحظات الخاصة وقصص الـ ٢٤ ساعة', en: 'Who sees private notes and 24 hour stories'),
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

Future<void> _openCloseFriends(BuildContext context, AppDatabase db, LocalAccount me) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: EditorialTokens.of(context).paper,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) {
      final t = EditorialTokens.of(ctx);
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scroll) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsLabel(tr(ctx, ar: 'الأصدقاء المقرّبون', en: 'Close friends')),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(EditorialTokens.rowPaddingH, 0, EditorialTokens.rowPaddingH, 14),
              child: Text(
                tr(ctx, ar: 'الأصدقاء المحددون يرون ملاحظاتك الخاصة وقصص الـ ٢٤ ساعة.', en: 'Selected friends can see your close friends notes and 24 hour stories.'),
                style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.4, color: t.inkFaint),
              ),
            ),
            const SettingsHairline(),
            Expanded(
              child: StreamBuilder<List<Contact>>(
                stream: db.contactsDao.watchContacts(me.uid),
                builder: (_, snap) {
                  final contacts = snap.data ?? const <Contact>[];
                  if (contacts.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(EditorialTokens.rowPaddingH),
                      child: Text(
                        tr(ctx, ar: 'أضف جهات اتصال أولًا بالبحث عن @اسم_المستخدم.', en: 'Add contacts first by searching @usernames.'),
                        style: TextStyle(fontSize: EditorialTokens.previewSize, color: t.inkFaint),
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
                        subtitle: '@${c.username}',
                        value: c.isCloseFriend,
                        onChanged: (v) => db.contactsDao.setCloseFriend(me.uid, c.peerUid, v),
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
  ConsumerState<SettingsSecurityPage> createState() => _SettingsSecurityPageState();
}

class _SettingsSecurityPageState extends ConsumerState<SettingsSecurityPage> {
  bool _hasPin = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  String? _totpSecret;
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
    if (!mounted) return;
    setState(() {
      _me = me;
      _hasPin = hasPin;
      _biometricAvailable = bioAvail;
      _biometricEnabled = bioEn;
      _totpSecret = totp;
    });
  }

  Future<void> _configurePin() async {
    final sec = ref.read(securityServiceProvider);
    final ctrl = TextEditingController();
    await showSettingsDialog<void>(
      context,
      title: tr(context, ar: 'رمز القفل الرئيسي', en: 'App master PIN or password'),
      content: TextField(
        controller: ctrl,
        obscureText: true,
        decoration: settingsFieldDecoration(
          context,
          label: tr(context, ar: 'رمز أو كلمة مرور جديدة (٤ أحرف على الأقل)', en: 'New PIN or password (at least 4 characters)'),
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
        SettingsDialogAction(label: tr(context, ar: 'إلغاء', en: 'Cancel'), onPressed: () => Navigator.of(context).pop()),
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

  Future<void> _setupTotp(LocalAccount me) async {
    final sec = ref.read(securityServiceProvider);
    final newSecret = sec.generateTotpSecret();
    final uri = sec.buildOtpAuthUri(secret: newSecret, accountLabel: me.email.isNotEmpty ? me.email : me.username);
    final codeCtrl = TextEditingController();
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final t = EditorialTokens.of(ctx);
          return AlertDialog(
            backgroundColor: t.paper,
            elevation: 0,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity), width: EditorialTokens.dividerThickness),
            ),
            title: Text(
              tr(ctx, ar: 'تفعيل التحقق بخطوتين', en: 'Two-step verification'),
              style: TextStyle(fontSize: EditorialTokens.nameSize, fontWeight: FontWeight.w500, letterSpacing: EditorialTokens.nameTracking, color: t.ink),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(ctx, ar: 'امسح الرمز في Google Authenticator أو Authy ثم أدخل الرمز المكوّن من ٦ أرقام:', en: 'Scan this code in Google Authenticator or Authy, then enter the 6-digit code:'),
                    style: TextStyle(fontSize: EditorialTokens.previewSize, height: 1.4, color: t.ink),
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
                  SelectableText(newSecret, style: TextStyle(fontSize: EditorialTokens.timeSize, letterSpacing: EditorialTokens.timeTracking, fontWeight: FontWeight.w500, color: t.inkFaint)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    decoration: settingsFieldDecoration(ctx, label: tr(ctx, ar: 'الرمز المكوّن من ٦ أرقام', en: '6-digit code'), error: err),
                  ),
                ],
              ),
            ),
            actions: [
              SettingsDialogAction(label: tr(ctx, ar: 'إلغاء', en: 'Cancel'), onPressed: () => Navigator.of(ctx).pop()),
              SettingsDialogAction(
                label: tr(ctx, ar: 'تفعيل', en: 'Enable'),
                onPressed: () async {
                  if (sec.verifyTotpCode(newSecret, codeCtrl.text)) {
                    await sec.saveTotpSecret(me.uid, newSecret);
                    await _load();
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  } else {
                    setDialogState(() => err = tr(ctx, ar: 'الرمز غير صحيح', en: 'Invalid code'));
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
          title: tr(context, ar: 'رمز القفل الرئيسي', en: 'App master PIN or password'),
          subtitle: _hasPin
              ? tr(context, ar: 'مفعّل، يحمي التطبيق والمحادثات المقفلة', en: 'On, protects the app and locked chats')
              : tr(context, ar: 'متوقف', en: 'Off'),
          onTap: _configurePin,
        ),
        if (_biometricAvailable && _hasPin)
          SettingsSwitchRow(
            title: tr(context, ar: 'الفتح بالبصمة', en: 'Biometric unlock'),
            subtitle: tr(context, ar: 'بصمة الإصبع أو الوجه', en: 'Fingerprint or face'),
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
          onTap: _totpSecret == null && me != null ? () => _setupTotp(me) : null,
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
          subtitle: tr(context, ar: 'السمة وودجات الشاشة الرئيسية', en: 'Theme and home screen widgets'),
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
    final db = ref.read(appDatabaseProvider);
    final mode = ref.watch(themeModeProvider);
    final ar = isArabic(context);

    Widget themeRow(ThemeMode m, String arText, String enText) => SettingsRow(
          title: ar ? arText : enText,
          onTap: () {
            ref.read(themeModeProvider.notifier).state = m;
            db.settingsDao.setString('theme_mode', m.name);
          },
          trailing: mode == m ? Icon(Icons.check, color: EditorialTokens.of(context).accent, size: 22) : const SizedBox(width: 22),
        );

    return SettingsPage(
      title: tr(context, ar: 'المظهر', en: 'Appearance'),
      eyebrow: tr(context, ar: 'المحادثات', en: 'CHATS'),
      children: [
        SettingsRow(
          icon: Icons.palette_outlined,
          title: tr(context, ar: 'تخصيص المحادثة', en: 'Chat customisation'),
          subtitle: tr(
            context,
            ar: 'الخلفية، حجم الخط، شكل الفقاعة، لون التمييز',
            en: 'Wallpaper, text size, bubble shape, accent',
          ),
          onTap: () => _push(context, const AppearanceScreen()),
        ),
        SettingsLabel(tr(context, ar: 'السمة', en: 'Theme')),
        // Dark Trust is the whole identity: light() and dark() build the same
        // scheme, so a "Light" row would promise a look the app does not have.
        // Only the choices that do something are offered.
        themeRow(ThemeMode.system, 'حسب النظام', 'System'),
        themeRow(ThemeMode.dark, 'داكن', 'Dark'),
        SettingsLabel(tr(context, ar: 'الشاشة الرئيسية', en: 'Home screen')),
        SettingsRow(
          title: tr(context, ar: 'مزامنة الودجات الآن', en: 'Sync widgets now'),
          subtitle: tr(context, ar: 'تحدّث المحادثات المثبتة والملاحظات والسلاسل', en: 'Updates pinned chats, live notes and streaks'),
          onTap: () async {
            await ref.read(homeWidgetServiceProvider).syncAllWidgets();
            if (context.mounted) showSettingsToast(context, tr(context, ar: 'تم تحديث الودجات', en: 'Widgets updated'));
          },
        ),
      ],
    );
  }
}


// ---------------------------------------------------------- Notifications

class SettingsNotificationsPage extends ConsumerStatefulWidget {
  const SettingsNotificationsPage({super.key});

  @override
  ConsumerState<SettingsNotificationsPage> createState() => _SettingsNotificationsPageState();
}

class _SettingsNotificationsPageState extends ConsumerState<SettingsNotificationsPage> {
  bool _muteCalls = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dao = ref.read(appDatabaseProvider).settingsDao;
    final c = (await dao.getString('mute_calls')) == 'true';
    if (!mounted) return;
    setState(() {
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
        SettingsLabel(tr(context, ar: 'المكالمات', en: 'Calls')),
        SettingsSwitchRow(
          title: tr(context, ar: 'كتم كل المكالمات الواردة', en: 'Mute all incoming calls'),
          subtitle: tr(context, ar: 'نوافذ المكالمات تبقى صامتة', en: 'Incoming call popups stay silent'),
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
  ConsumerState<SettingsStoragePage> createState() => _SettingsStoragePageState();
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
    if (mounted) showSettingsToast(context, tr(context, ar: 'تم مسح ذاكرة الوسائط المؤقتة', en: 'Temporary media cache cleared'));
  }

  Future<void> _exportBackup() async {
    final docs = await getApplicationDocumentsDirectory();
    final file = File(p.join(docs.path, 'chat_pro_v41.sqlite'));
    if (!await file.exists()) return;
    await Share.shareXFiles([XFile(file.path)], text: 'Chat Pro local SQLite backup');
  }

  @override
  Widget build(BuildContext context) {
    final size = _sizeLabel;
    final quota = _quota;
    return SettingsPage(
      title: tr(context, ar: 'التخزين والبيانات', en: 'Storage and data'),
      children: [
        SettingsRow(
          title: tr(context, ar: 'المساحة المستخدمة على الجهاز', en: 'Used on this device'),
          subtitle: quota == null
              ? null
              : tr(context, ar: 'عمليات Spark اليوم: ${quota['writes']} كتابة / ${quota['reads']} قراءة', en: 'Spark operations today: ${quota['writes']} writes / ${quota['reads']} reads'),
          meta: size,
        ),
        SettingsRow(
          title: tr(context, ar: 'مسح ذاكرة الوسائط المؤقتة', en: 'Clear temporary media cache'),
          onTap: _clearCache,
        ),
        SettingsRow(
          title: tr(context, ar: 'تصدير نسخة SQLite احتياطية (غير مشفّرة)', en: 'Export local SQLite backup (not encrypted)'),
          onTap: _exportBackup,
        ),
        SettingsLabel(tr(context, ar: 'النقل', en: 'Migration')),
        SettingsRow(
          title: tr(context, ar: 'النقل عبر Wi-Fi أو QR واستيراد واتساب', en: 'Wi-Fi or QR migration, WhatsApp importer'),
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
    final accent = EditorialTokens.of(context).accent;

    Widget row(String code, String label) => SettingsRow(
          title: label,
          onTap: () {
            ref.read(localeProvider.notifier).state = Locale(code);
            db.settingsDao.setString('locale_code', code);
          },
          trailing: current == code ? Icon(Icons.check, color: accent, size: 22) : const SizedBox(width: 22),
        );

    return SettingsPage(
      title: tr(context, ar: 'لغة التطبيق', en: 'App language'),
      children: [
        row('en', 'English'),
        row('ar', 'العربية'),
        SettingsNote(tr(context, ar: 'العربية تقلب اتجاه الواجهة من اليمين إلى اليسار تلقائيًا.', en: 'Arabic switches the layout to right to left automatically.')),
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
          title: tr(context, ar: 'المساعد المدمج', en: 'Built-in assistant'),
          subtitle: tr(
            context,
            ar: 'مساعد مثبّت في المحادثات ("ابحث أو اسأل أي شيء"). مفتاح الواجهة موجود على الخادم فقط، وليس في التطبيق.',
            en: 'Assistant pinned in Chats ("Search or ask anything"). The API key lives only on the server, never in the app.',
          ),
          onTap: () => _push(context, const GeminiChatScreen()),
        ),
      ],
    );
  }
}
