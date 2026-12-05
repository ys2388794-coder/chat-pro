import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_router.dart';
import '../settings/settings_ui.dart';

/// What the app encrypts, and what it does not.
///
/// One page, stated plainly, because the alternative is a lock icon that
/// implies more than the app does. Every line here is something the build
/// either does or does not do today.
class EncryptionSettingsPage extends ConsumerWidget {
  const EncryptionSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ar = ref.watch(localeProvider)?.languageCode == 'ar';
    return SettingsPage(
      title: ar ? 'التشفير' : 'Encryption',
      children: [
        SettingsLabel(ar ? 'المشفّر' : 'Encrypted'),
        SettingsNote(
          ar
              ? 'الرسايل النصية في المحادثات الفردية بتتشفّر على الجهاز قبل ما تترفع. السيرفر بيخزن نص مشفّر ما يقدرش يقراه.'
              : 'Text messages in one-to-one chats are encrypted on this device before they are uploaded. The server stores ciphertext it cannot read.',
        ),
        SettingsLabel(ar ? 'غير المشفّر' : 'Not encrypted'),
        SettingsNote(
          ar
              ? 'الرسايل القديمة اللي اتبعتت قبل التحديث ده. محادثات الجروبات. المرفقات والتعليقات عليها: الصور والرسايل الصوتية متخزنة على السيرفر بدون تشفير، واللي اتبعت قبل كده ممكن السيرفر يقراه.'
              : 'Messages sent before this version. Group chats. Attachments and their captions: photos and voice notes are stored on the server unencrypted, and the server can read the ones already sent.',
        ),
        SettingsLabel(ar ? 'المفتاح على الجهاز ده بس' : 'This device holds the key'),
        SettingsNote(
          ar
              ? 'مفيش نسخة احتياطية للمفاتيح ومفيش مزامنة على أجهزة تانية. لو ضاع الجهاز أو عملت تثبيت جديد، الرسايل المشفّرة مش هينفع ترجع.'
              : 'There is no key backup and no sync to another device. If this device is lost or the app is reinstalled, encrypted history cannot be recovered.',
        ),
        SettingsLabel(ar ? 'التحقق' : 'Verification'),
        SettingsNote(
          ar
              ? 'افتح محادثة فردية، اضغط على الدرع فوق، وقارن رقم الأمان مع الطرف التاني. لو الأرقام متطابقة يبقى مفيش مفتاح اتبدّل في النص.'
              : 'Open a one-to-one chat, tap the shield in the top bar, and compare the security number with the other person. Matching digits mean no key was swapped in the middle.',
        ),
      ],
    );
  }
}
