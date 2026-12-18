import 'package:flutter/widgets.dart';

/// One starter prompt: what the row says, and what it puts in the composer.
///
/// Swap the wording here, in one place. Rows never send: they fill the
/// composer so the user can edit before sending.
@immutable
class StarterPrompt {
  const StarterPrompt({required this.en, required this.ar, required this.fillEn, required this.fillAr});
  final String en;
  final String ar;
  final String fillEn;
  final String fillAr;

  String label(bool arabic) => arabic ? ar : en;
  String fill(bool arabic) => arabic ? fillAr : fillEn;
}

/// Real things a person types into a chat: explain, draft, plan, translate.
const List<StarterPrompt> starterPrompts = [
  StarterPrompt(
    en: 'Explain compound interest simply',
    ar: 'اشرح الفائدة المركبة ببساطة',
    fillEn: 'Explain compound interest to me like I am 12, in four sentences.',
    fillAr: 'اشرح لي الفائدة المركبة كأني في الثانية عشرة، في أربع جمل.',
  ),
  StarterPrompt(
    en: 'Draft a message to my landlord',
    ar: 'اكتب رسالة إلى صاحب العقار',
    fillEn: 'Draft a polite message to my landlord asking him to fix the heater this week.',
    fillAr: 'اكتب رسالة مؤدبة إلى صاحب العقار أطلب فيها إصلاح السخان هذا الأسبوع.',
  ),
  StarterPrompt(
    en: 'Plan my week around two deadlines',
    ar: 'رتّب أسبوعي حول موعدين',
    fillEn: 'Plan my week: two deadlines, a gym session every other day, and Friday off.',
    fillAr: 'رتّب أسبوعي: موعدان نهائيان، وتمرين كل يومين، والجمعة إجازة.',
  ),
  StarterPrompt(
    en: 'Translate a message to Arabic',
    ar: 'ترجم رسالة إلى العربية',
    fillEn: 'Translate this to Arabic and keep it formal: the meeting moved to Thursday at ten.',
    fillAr: 'ترجم هذا إلى العربية بأسلوب رسمي: الاجتماع انتقل إلى الخميس الساعة العاشرة.',
  ),
];
