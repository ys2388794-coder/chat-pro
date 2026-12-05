import 'package:flutter/widgets.dart';

import 'dark_trust.dart';

/// The Dark Trust type scale, and the small helpers that keep Arabic correct.
///
/// Weights stop at w500 because that is the heaviest face the app bundles for
/// Inter and Noto Sans Arabic (pubspec.yaml). Asking for w600 or w700 makes the
/// engine synthesise a fake bold, which smears Arabic and looks off on Latin.
/// Hierarchy comes from size and from [DarkTrust] alpha steps instead.
///
/// Arabic never gets letter spacing. Tracking pulls cursive letters apart and
/// breaks the joins, so [DarkTrustType] drops it whenever the text is Arabic and
/// adds a little line height, because Noto Sans Arabic has tall ascenders.
class DarkTrustType {
  const DarkTrustType._();

  static const double displaySize = 32;
  static const double titleSize = 20;
  static const double bodySize = 16;
  static const double secondarySize = 14;
  static const double captionSize = 12;

  static TextStyle _make(
    bool ar, {
    required double size,
    required FontWeight weight,
    required double height,
    double tracking = 0,
    Color color = DarkTrust.text,
  }) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    height: ar ? height + 0.15 : height,
    letterSpacing: ar ? 0 : tracking,
    color: color,
  );

  /// Page title.
  static TextStyle display(
    bool ar, {
    double? size,
    Color color = DarkTrust.text,
  }) => _make(
    ar,
    size: size ?? displaySize,
    weight: FontWeight.w500,
    height: 1.15,
    tracking: -0.6,
    color: color,
  );

  /// Row titles, dialog titles, section headers.
  static TextStyle title(bool ar, {Color color = DarkTrust.text}) => _make(
    ar,
    size: titleSize,
    weight: FontWeight.w500,
    height: 1.25,
    tracking: -0.2,
    color: color,
  );

  /// Row titles inside a list and body copy.
  static TextStyle body(
    bool ar, {
    FontWeight weight = FontWeight.w400,
    Color color = DarkTrust.text,
  }) => _make(ar, size: bodySize, weight: weight, height: 1.4, color: color);

  /// Subtitles, notes and values.
  static TextStyle secondary(
    bool ar, {
    Color color = DarkTrust.textSecondary,
  }) => _make(
    ar,
    size: secondarySize,
    weight: FontWeight.w400,
    height: 1.4,
    color: color,
  );

  /// Section labels, meta text, button labels.
  static TextStyle caption(bool ar, {Color color = DarkTrust.textTertiary}) =>
      _make(
        ar,
        size: captionSize,
        weight: FontWeight.w500,
        height: 1.3,
        tracking: 0.4,
        color: color,
      );
}

/// True when the ambient text direction is right to left.
bool isRtl(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl;

/// Whether the active locale is Arabic.
bool isArabicLocale(BuildContext context) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

/// Arabic-Indic digits for Arabic UI, Western digits otherwise.
///
/// One switch for the whole app: flip [kArabicIndicDigits] if Western digits
/// are preferred in Arabic. Only call this on numbers the app produces (sizes,
/// counts, rates). Never run it over a username, a phone number, a security
/// code or a message, where the digits are data.
const bool kArabicIndicDigits = true;

String localizeDigits(BuildContext context, String input) {
  if (!kArabicIndicDigits || !isArabicLocale(context)) return input;
  const western = '0123456789';
  final out = StringBuffer();
  for (final unit in input.runes) {
    final i = western.indexOf(String.fromCharCode(unit));
    out.write(
      i >= 0 ? String.fromCharCode(0x0660 + i) : String.fromCharCode(unit),
    );
  }
  // Decimal point becomes the Arabic decimal separator.
  return out.toString().replaceAllMapped(
    RegExp('([\u0660-\u0669])\\.([\u0660-\u0669])'),
    (m) => '${m[1]}\u066B${m[2]}',
  );
}

/// Wraps text that must keep its own direction (a username, an email, a file
/// name) so it does not reorder the Arabic around it. Left-to-right isolate.
String bidiIsolate(String s) => '\u2066$s\u2069';
