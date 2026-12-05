import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/dark_trust_type.dart';
import '../../core/theme/editorial_tokens.dart';
import '../profile/profile_screen.dart';
import 'settings_pages.dart';
import '../security/encryption_settings_page.dart';
import 'settings_ui.dart';

/// The Settings index, shaped like WhatsApp's: one row per section, each
/// opening its own page.
///
/// Order: Account, Privacy, Security, Profile, Chats, Notifications, Storage
/// and data, App language. The glass controls live under Chats, then
/// Appearance, where the app keeps them. The sub-pages are in
/// `settings_pages.dart`.
///
/// No eyebrow above the title and no "Help and feedback" row: the first told a
/// person which app they had already opened, and the second opened a page whose
/// only content was a row about Gemini that did nothing.

/// Display title size for the index. The shared header defaults to the chat
/// list's 56; a section list at 56 shouts, so the index asks for 34 - the same
/// size the community page uses.
const double _kIndexTitleSize = 34;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);
    final locale = ref.watch(localeProvider)?.languageCode ?? 'en';
    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, snap) {
        final me = snap.data;
        return SettingsPage(
          showBack: Navigator.of(context).canPop(),
          bottomPadding: EditorialTokens.listBottomPadding,
          eyebrow: '',
          title: tr(context, ar: 'الإعدادات', en: 'Settings'),
          titleSize: _kIndexTitleSize,
          children: [
            SettingsRow(
              icon: Icons.person_outlined,
              title: tr(context, ar: 'الحساب', en: 'Account'),
              subtitle: tr(
                context,
                ar: 'تبديل الحساب، مفاتيح الخدمات',
                en: 'Switch account, service keys',
              ),
              onTap: () => _push(context, const SettingsAccountPage()),
            ),
            SettingsRow(
              icon: Icons.lock_outlined,
              title: tr(context, ar: 'الخصوصية', en: 'Privacy'),
              subtitle: tr(
                context,
                ar: 'الأصدقاء المقرّبون',
                en: 'Close friends',
              ),
              onTap: () => _push(context, const SettingsPrivacyPage()),
            ),
            SettingsRow(
              icon: Icons.enhanced_encryption_outlined,
              title: tr(context, ar: 'التشفير', en: 'Encryption'),
              subtitle: tr(
                context,
                ar: 'إيه المشفّر وإيه لأ',
                en: 'What is and is not encrypted',
              ),
              onTap: () => _push(context, const EncryptionSettingsPage()),
            ),
            SettingsRow(
              icon: Icons.shield_outlined,
              title: tr(context, ar: 'الأمان', en: 'Security'),
              subtitle: tr(
                context,
                ar: 'رمز القفل، البصمة، التحقق بخطوتين',
                en: 'Master PIN, biometrics, two-step verification',
              ),
              onTap: () => _push(context, const SettingsSecurityPage()),
            ),
            SettingsRow(
              icon: Icons.badge_outlined,
              title: tr(context, ar: 'الملف الشخصي', en: 'Profile'),
              subtitle: me == null
                  ? null
                  : '${me.displayName} · ${bidiIsolate('@${me.username}')}',
              onTap: () => _push(context, const ProfileScreen()),
            ),
            SettingsRow(
              icon: Icons.chat_bubble_outlined,
              title: tr(context, ar: 'المحادثات', en: 'Chats'),
              subtitle: tr(
                context,
                ar: 'المظهر، الزجاج، الودجات',
                en: 'Appearance, glass, widgets',
              ),
              onTap: () => _push(context, const SettingsChatsPage()),
            ),
            SettingsRow(
              icon: Icons.notifications_outlined,
              title: tr(context, ar: 'الإشعارات', en: 'Notifications'),
              subtitle: tr(context, ar: 'المكالمات', en: 'Calls'),
              onTap: () => _push(context, const SettingsNotificationsPage()),
            ),
            SettingsRow(
              icon: Icons.storage_outlined,
              title: tr(
                context,
                ar: 'التخزين والبيانات',
                en: 'Storage and data',
              ),
              subtitle: tr(
                context,
                ar: 'الذاكرة المؤقتة، النسخ الاحتياطي، النقل، استيراد واتساب',
                en: 'Cache, backup, migration, WhatsApp import',
              ),
              onTap: () => _push(context, const SettingsStoragePage()),
            ),
            SettingsRow(
              icon: Icons.language_outlined,
              title: tr(context, ar: 'لغة التطبيق', en: 'App language'),
              meta: locale == 'ar' ? 'العربية' : 'English',
              onTap: () => _push(context, const SettingsLanguagePage()),
            ),
          ],
        );
      },
    );
  }
}
