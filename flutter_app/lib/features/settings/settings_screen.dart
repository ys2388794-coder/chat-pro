import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widget_service.dart';
import '../../core/widgets/ringtone_tile.dart';
import '../auth/account_switcher.dart';
import '../migration/migration_and_import_screen.dart';
import '../profile/profile_screen.dart';

/// 6-Category Comprehensive Settings Screen:
///  1. Account & Multi-User Switcher
///  2. Privacy, Security (Master PIN, Biometrics, Offline TOTP 2FA) & Close Friends Manager
///  3. Local Storage, Cache Manager, Backup & Device Migration / WhatsApp Importer
///  4. Notifications & Quiet Hours
///  5. Appearance, Language (EN / AR RTL) & Home Screen Widgets
///  6. Multi-Model AI Hub & GIPHY BYO Free API Keys
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _muteAllCalls = false;
  bool _hasPin = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  String? _totpSecret;

  bool _notifyMessages = true;
  bool _notifyNotes = true;
  bool _notifyStreaks = true;

  String _cacheSizeLabel = 'Calculating...';
  Map<String, int> _quotaUsage = {'reads': 0, 'writes': 0, 'deletes': 0};

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final sec = ref.read(securityServiceProvider);
    final db = ref.read(appDatabaseProvider);
    final relay = ref.read(relayRepositoryProvider);
    final active = await db.accountsDao.getActiveAccount();

    final hasPin = await sec.hasMasterPin();
    final bioAvail = await sec.isBiometricAvailable();
    final bioEn = await sec.isBiometricEnabled();
    final totp = active != null ? await sec.getTotpSecret(active.uid) : null;

    final nMsg = (await db.settingsDao.getString('notify_messages')) != 'false';
    final nNotes = (await db.settingsDao.getString('notify_notes')) != 'false';
    final nStreaks = (await db.settingsDao.getString('notify_streaks')) != 'false';
    final muteCalls = (await db.settingsDao.getString('mute_calls')) == 'true';
    final quota = await relay.getTodayQuotaUsage();
    final storageBytes = await _computeLocalStorageBytes();

    if (mounted) {
      setState(() {
        _hasPin = hasPin;
        _biometricAvailable = bioAvail;
        _biometricEnabled = bioEn;
        _totpSecret = totp;
        _notifyMessages = nMsg;
        _notifyNotes = nNotes;
        _notifyStreaks = nStreaks;
        _quotaUsage = quota;
        _cacheSizeLabel = '${(storageBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
      });
    }
  }

  Future<int> _computeLocalStorageBytes() async {
    final docs = await getApplicationDocumentsDirectory();
    var total = 0;
    if (await docs.exists()) {
      await for (final entity in docs.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    }
    return total;
  }

  Future<void> _clearMediaCache() async {
    final docs = await getApplicationDocumentsDirectory();
    final receivedDir = Directory(p.join(docs.path, 'received_media'));
    if (await receivedDir.exists()) {
      await receivedDir.delete(recursive: true);
    }
    await _loadState();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cleared temporary received media cache.')),
      );
    }
  }

  Future<void> _exportSqliteBackup() async {
    final docs = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(docs.path, 'chat_pro_v41.sqlite'));
    if (!await dbFile.exists()) return;
    await Share.shareXFiles([XFile(dbFile.path)], text: 'Chat Pro Local SQLite Backup');
  }

  Future<void> _configureMasterPin() async {
    final sec = ref.read(securityServiceProvider);
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set App Master PIN / Password'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New PIN or Password (min 4 chars)',
          ),
        ),
        actions: [
          if (_hasPin)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () async {
                await sec.clearMasterPin();
                await _loadState();
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Remove Lock'),
            ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().length < 4) return;
              await sec.setMasterPin(ctrl.text.trim());
              await _loadState();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _setupTotp2fa(LocalAccount me) async {
    final sec = ref.read(securityServiceProvider);
    final newSecret = sec.generateTotpSecret();
    final uri = sec.buildOtpAuthUri(secret: newSecret, accountLabel: me.email.isNotEmpty ? me.email : me.username);
    final codeCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        String? err;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Offline TOTP 2FA Setup'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Scan this QR in Google Authenticator / Authy, then enter the 6-digit code:'),
                  const SizedBox(height: 12),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(data: uri, size: 160),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(newSecret, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(labelText: '6-digit code', errorText: err),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (sec.verifyTotpCode(newSecret, codeCtrl.text)) {
                    await sec.saveTotpSecret(me.uid, newSecret);
                    await _loadState();
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  } else {
                    setDialogState(() => err = 'Invalid code');
                  }
                },
                child: const Text('Enable 2FA'),
              ),
            ],
          ),
        );
      },
    );
    codeCtrl.dispose();
  }

  void _openCloseFriendsManager(LocalAccount me) {
    final db = ref.read(appDatabaseProvider);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Close Friends List', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const Text('Selected friends can view your Close Friends Notes & 24h Stories.'),
              const SizedBox(height: 12),
              Expanded(
                child: StreamBuilder<List<Contact>>(
                  stream: db.contactsDao.watchContacts(me.uid),
                  builder: (_, snap) {
                    final contacts = snap.data ?? [];
                    if (contacts.isEmpty) {
                      return const Center(child: Text('Add contacts first by searching @usernames.'));
                    }
                    return ListView.builder(
                      controller: scrollCtrl,
                      itemCount: contacts.length,
                      itemBuilder: (_, i) {
                        final c = contacts[i];
                        return SwitchListTile(
                          secondary: CircleAvatar(child: Text(c.avatar)),
                          title: Text(c.privateNickname ?? c.displayName),
                          subtitle: Text('@${c.username}'),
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
        ),
      ),
    );
  }

  Future<void> _editApiKeyDialog({
    required String title,
    required String currentVal,
    required Future<void> Function(String) onSave,
  }) async {
    final ctrl = TextEditingController(text: currentVal);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'API Key (stored locally on device)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await onSave(ctrl.text.trim());
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save Key'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);
    final currentThemeMode = ref.watch(themeModeProvider);
    final currentLocale = ref.watch(localeProvider);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              // ───────── CATEGORY 1: ACCOUNT & MULTI-USER ─────────
              _SectionHeader(icon: Icons.person_outline_rounded, title: '1. Account & Multi-User'),
              FlatSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Text(me.avatar, style: const TextStyle(fontSize: 20)),
                      ),
                      title: Text(me.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('@${me.username} · ${me.email}'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.switch_account_outlined),
                      title: const Text('Multi-Account Switcher'),
                      subtitle: const Text('Switch or add another local account'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => AccountSwitcherSheet.show(context),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ───────── CATEGORY 2: PRIVACY, SECURITY & CLOSE FRIENDS ─────────
              _SectionHeader(icon: Icons.shield_outlined, title: '2. Privacy, Security & Close Friends'),
              FlatSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.pin_outlined),
                      title: const Text('App Master PIN / Password Lock'),
                      subtitle: Text(_hasPin ? 'Enabled (protects app & locked chats)' : 'Disabled'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _configureMasterPin,
                    ),
                    if (_biometricAvailable && _hasPin) ...[
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.fingerprint_rounded),
                        title: const Text('Biometric Unlock'),
                        subtitle: const Text('Fingerprint / Face ID'),
                        value: _biometricEnabled,
                        onChanged: (v) async {
                          await ref.read(securityServiceProvider).setBiometricEnabled(v);
                          setState(() => _biometricEnabled = v);
                        },
                      ),
                    ],
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.qr_code_2_rounded),
                      title: const Text('Offline TOTP Two-Factor Auth (2FA)'),
                      subtitle: Text(_totpSecret != null ? 'Active (RFC 6238)' : 'Not configured'),
                      trailing: _totpSecret != null
                          ? TextButton(
                              onPressed: () async {
                                await ref.read(securityServiceProvider).disableTotp(me.uid);
                                await _loadState();
                              },
                              child: const Text('Disable'),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _totpSecret == null ? () => _setupTotp2fa(me) : null,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.stars_outlined),
                      title: const Text('Close Friends Manager'),
                      subtitle: const Text('Control who sees private Notes & Stories'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _openCloseFriendsManager(me),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ───────── CATEGORY 3: LOCAL STORAGE, CACHE & MIGRATION ─────────
              _SectionHeader(icon: Icons.storage_outlined, title: '3. Local Storage, Backup & Migration'),
              FlatSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.pie_chart_outline_rounded),
                      title: const Text('On-Device SQLite & Media Footprint'),
                      subtitle: Text(
                        'Used: $_cacheSizeLabel · Spark Ops Today: ${_quotaUsage['writes']}W / ${_quotaUsage['reads']}R',
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_outlined),
                      title: const Text('Clear Temporary Media Cache'),
                      onTap: _clearMediaCache,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.backup_outlined),
                      title: const Text('Export Encrypted Local SQLite Backup'),
                      onTap: _exportSqliteBackup,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.swap_horiz_rounded),
                      title: const Text('Wi-Fi/QR Device Migration & WhatsApp Importer'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const MigrationAndImportScreen()),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ───────── CATEGORY 4: NOTIFICATIONS ─────────
              _SectionHeader(icon: Icons.notifications_none_rounded, title: '4. Notifications'),
              FlatSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Direct & Group Message Alerts'),
                      value: _notifyMessages,
                      onChanged: (v) async {
                        await db.settingsDao.setString('notify_messages', '$v');
                        setState(() => _notifyMessages = v);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('Friends Notes & Replies'),
                      value: _notifyNotes,
                      onChanged: (v) async {
                        await db.settingsDao.setString('notify_notes', '$v');
                        setState(() => _notifyNotes = v);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('Daily Streak Reminders 🔥'),
                      value: _notifyStreaks,
                      onChanged: (v) async {
                        await db.settingsDao.setString('notify_streaks', '$v');
                        setState(() => _notifyStreaks = v);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.phone_disabled_rounded),
                      title: const Text('Mute all incoming calls'),
                      subtitle: const Text('Incoming call popups stay silent'),
                      value: _muteAllCalls,
                      onChanged: (v) async {
                        await db.settingsDao.setString('mute_calls', '$v');
                        setState(() => _muteAllCalls = v);
                      },
                    ),
                    const Divider(height: 1),
                    const RingtoneTile(scope: 'global'),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ───────── CATEGORY 5: APPEARANCE, LANGUAGE & WIDGETS ─────────
              _SectionHeader(icon: Icons.palette_outlined, title: '5. Appearance, Language & Widgets'),
              FlatSurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Material 3 Theme Mode', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('System')),
                        ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                      ],
                      selected: {currentThemeMode},
                      onSelectionChanged: (s) {
                        ref.read(themeModeProvider.notifier).state = s.first;
                        db.settingsDao.setString('theme_mode', s.first.name);
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text('App Language (Automatic RTL for Arabic)', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'en', label: Text('English (LTR)')),
                        ButtonSegment(value: 'ar', label: Text('العربية (RTL)')),
                      ],
                      selected: {currentLocale?.languageCode ?? 'en'},
                      onSelectionChanged: (s) {
                        final code = s.first;
                        ref.read(localeProvider.notifier).state = Locale(code);
                        db.settingsDao.setString('locale_code', code);
                      },
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 20),
                    Consumer(
                      builder: (consumerContext, consumerRef, _) {
                        final glass = consumerRef.watch(glassSettingsProvider);
                        final isArabic =
                            Localizations.localeOf(consumerContext).languageCode == 'ar';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              secondary: const Icon(Icons.blur_on_rounded),
                              title: Text(
                                isArabic
                                    ? 'تقليل المؤثرات البصرية'
                                    : 'Reduce visual effects',
                              ),
                              subtitle: Text(
                                isArabic
                                    ? 'أسطح مسطحة بتصميم Material 3 بدلًا من الزجاج السائل'
                                    : 'Use flat Material 3 surfaces instead of liquid glass',
                              ),
                              value: glass.reduceEffects,
                              onChanged: (v) => glass.reduceEffects = v,
                            ),
                            if (!glass.reduceEffects)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(top: 2, bottom: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        isArabic
                                            ? 'جودة الزجاج السائل (تُخفَّض تلقائيًا للحفاظ على 60 إطارًا/ثانية)'
                                            : 'Liquid glass quality (auto-lowered to protect 60 fps)',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    DropdownButton<GlassTier>(
                                      value: glass.tier,
                                      underline: const SizedBox.shrink(),
                                      isDense: true,
                                      onChanged: (t) {
                                        if (t != null) glass.setTier(t);
                                      },
                                      items: GlassTier.values
                                          .map(
                                            (t) => DropdownMenuItem<GlassTier>(
                                              value: t,
                                              child: Text(
                                                isArabic
                                                    ? switch (t) {
                                                        GlassTier.full => 'كامل',
                                                        GlassTier.reduced => 'مخفّض',
                                                        GlassTier.staticTexture => 'ثابت',
                                                      }
                                                    : t.label,
                                                style: theme.textTheme.labelLarge,
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.widgets_outlined),
                      title: const Text('Sync Home Screen Widgets Now'),
                      subtitle: const Text('Updates Pinned Chats, Live Notes & Streaks widget'),
                      trailing: FilledButton.tonal(
                        onPressed: () async {
                          await ref.read(homeWidgetServiceProvider).syncAllWidgets();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Home screen widgets updated!')),
                            );
                          }
                        },
                        child: const Text('Sync'),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ───────── CATEGORY 6: GEMINI ASSISTANT (SERVER-SIDE KEY) ─────────
              _SectionHeader(icon: Icons.auto_awesome_outlined, title: '6. Gemini Assistant'),
              FlatSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    const ListTile(
                      leading: Icon(Icons.auto_awesome_rounded),
                      title: Text('Google Gemini'),
                      subtitle: Text(
                        'Built-in assistant pinned in Chats ("Search or ask Gemini"). '
                        'The API key lives only on the server — never in the app.',
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.gif_box_outlined),
                      title: const Text('GIPHY Free Beta API Key'),
                      subtitle: const Text('Enables GIF search in Sticker & GIF Studio'),
                      trailing: const Icon(Icons.edit_outlined, size: 18),
                      onTap: () async {
                        final existing = await db.settingsDao.getString('byo_giphy_key') ?? '';
                        await _editApiKeyDialog(
                          title: 'GIPHY Free API Key',
                          currentVal: existing,
                          onSave: (val) => db.settingsDao.setString('byo_giphy_key', val),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}
