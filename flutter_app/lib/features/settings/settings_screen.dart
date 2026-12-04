import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/editorial_tokens.dart';
import '../profile/profile_screen.dart';
import 'settings_pages.dart';
import 'settings_ui.dart';

/// The Settings index, shaped like WhatsApp's: one row per section, each
/// opening its own page.
///
/// Order, from the design document: Account, Privacy, Security, Profile,
/// Chats, Notifications, Storage and data, App language, Help and feedback.
/// The glass controls live under Chats, then Appearance, where the app keeps
/// them. The sub-pages are in `settings_pages.dart`.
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
          eyebrow: tr(context, ar: 'شات برو', en: 'CHAT PRO'),
          title: tr(context, ar: 'الإعدادات', en: 'Settings'),
          children: [
            SettingsRow(
              title: tr(context, ar: 'الحساب', en: 'Account'),
              subtitle: tr(context, ar: 'تبديل الحساب، مفاتيح الخدمات', en: 'Switch account, service keys'),
              onTap: () => _push(context, const SettingsAccountPage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'الخصوصية', en: 'Privacy'),
              subtitle: tr(context, ar: 'الأصدقاء المقرّبون', en: 'Close friends'),
              onTap: () => _push(context, const SettingsPrivacyPage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'الأمان', en: 'Security'),
              subtitle: tr(context, ar: 'رمز القفل، البصمة، التحقق بخطوتين', en: 'Master PIN, biometrics, two-step verification'),
              onTap: () => _push(context, const SettingsSecurityPage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'الملف الشخصي', en: 'Profile'),
              subtitle: me == null ? null : '${me.displayName} · @${me.username}',
              onTap: () => _push(context, const ProfileScreen()),
            ),
            SettingsRow(
              title: tr(context, ar: 'المحادثات', en: 'Chats'),
              subtitle: tr(context, ar: 'المظهر، الزجاج، الودجات', en: 'Appearance, glass, widgets'),
              onTap: () => _push(context, const SettingsChatsPage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'الإشعارات', en: 'Notifications'),
              subtitle: tr(context, ar: 'الرسائل، الملاحظات، المكالمات، النغمة', en: 'Messages, notes, calls, ringtone'),
              onTap: () => _push(context, const SettingsNotificationsPage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'التخزين والبيانات', en: 'Storage and data'),
              subtitle: tr(context, ar: 'الذاكرة المؤقتة، النسخ الاحتياطي، النقل، استيراد واتساب', en: 'Cache, backup, migration, WhatsApp import'),
              onTap: () => _push(context, const SettingsStoragePage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'لغة التطبيق', en: 'App language'),
              meta: locale == 'ar' ? 'العربية' : 'English',
              onTap: () => _push(context, const SettingsLanguagePage()),
            ),
            SettingsRow(
              title: tr(context, ar: 'المساعدة والملاحظات', en: 'Help and feedback'),
              onTap: () => _push(context, const SettingsHelpPage()),
            ),
          ],
        );
      },
    );
  }
}
