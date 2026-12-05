// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appName => 'شات برو';

  @override
  String get chats => 'المحادثات';

  @override
  String get statusAndFeed => 'القصص';

  @override
  String get groupsAndCommunities => 'المجتمعات';

  @override
  String get aiHub => 'الذكاء الاصطناعي';

  @override
  String get profile => 'الملف الشخصي';

  @override
  String get search => 'ابحث عن @مستخدم أو محادثة...';

  @override
  String get yourNote => 'ملاحظتك';

  @override
  String get notePlaceholder => 'ملاحظة...';

  @override
  String get newNote => 'ملاحظة جديدة (24 ساعة)';

  @override
  String get leaveNewNote => 'اترك ملاحظة جديدة';

  @override
  String get deleteNote => 'حذف الملاحظة';

  @override
  String get sharedWithMutual => 'مُشارك مع الأصدقاء المتبادلين';

  @override
  String get sharedWithCloseFriends => 'مُشارك مع الأصدقاء المقربين';

  @override
  String replyToUser(String username) {
    return 'الرد على @$username...';
  }

  @override
  String get pinned => 'المثبتة';

  @override
  String get starred => 'المميزة بنجمة';

  @override
  String get lockedChats => 'المحادثات المقفلة';

  @override
  String get typeMessage => 'رسالة مشفرة...';

  @override
  String get continueWithGoogle => 'المتابعة باستخدام جوجل';

  @override
  String get settings => 'الإعدادات';

  @override
  String get closeFriends => 'الأصدقاء المقربون';

  @override
  String get mutualContacts => 'جهات الاتصال المتبادلة';

  @override
  String get scheduleMessage => 'جدولة رسالة';

  @override
  String get viewOnce => 'عرض لمرة واحدة';

  @override
  String get viewTwice => 'عرض لمرتين';

  @override
  String get liveLocation => 'الموقع المباشر';

  @override
  String get screenShare => 'مشاركة الشاشة مباشرة';

  @override
  String get importWhatsApp => 'استيراد محادثة واتساب .txt';

  @override
  String get deviceMigration => 'نقل البيانات بين الأجهزة';
}
