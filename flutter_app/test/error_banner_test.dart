import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/widgets/error_banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// He could not read the app's errors on his phone: the thread drew them at
/// 12 px in 55 % ink with no background, and everything else used a floating
/// SnackBar that could sit under the bottom bar. These tests hold the new
/// surface to what makes it readable.
void main() {
  const longArabic =
      'فشل رفع الصورة. ما زالت صورتك السابقة كما هي. حاول مرة أخرى بعد ما تتأكد '
      'إن النت شغالة، ولو المشكلة كملت جرّب تقفل التطبيق وتفتحه تاني.';

  Widget host(Widget child, {double width = 320}) => MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          backgroundColor: const Color(0xFF0A0C10),
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      );

  group('the inline error bar', () {
    testWidgets('draws its text at a readable size on an opaque surface',
        (tester) async {
      await tester.pumpWidget(host(const ErrorBanner(message: 'فشل الإرسال')));

      final text = tester.widget<Text>(find.text('فشل الإرسال'));
      expect(text.style!.fontSize, greaterThanOrEqualTo(ErrorBanner.minFontSize));

      final box = tester.widget<Container>(
        find.ancestor(
          of: find.text('فشل الإرسال'),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = box.decoration! as BoxDecoration;
      // Opaque, not a tint: the text has to stay readable over a wallpaper.
      expect(decoration.color!.a, 1.0);
    });

    testWidgets('wraps a long sentence instead of clipping it', (tester) async {
      await tester.pumpWidget(host(const ErrorBanner(message: longArabic)));

      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(find.text(longArabic));
      expect(text.softWrap, isTrue);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      // It is laid out over more than one line, which is what proves the whole
      // sentence reached the screen.
      final size = tester.getSize(find.text(longArabic));
      expect(size.height, greaterThan(ErrorBanner.minFontSize * 2));
    });

    testWidgets('can be dismissed', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(host(ErrorBanner(
        message: 'فشل الإرسال',
        onDismiss: () => dismissed = true,
      )));
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(dismissed, isTrue);
    });
  });

  group('the app-wide error bar', () {
    testWidgets('shows above the keyboard, not behind it', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppError(context, 'فشل الاتصال'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      final margin = bar.margin! as EdgeInsets;
      // Room for the system bar and the bottom navigation, plus the bar's own
      // 16 px inset, so the text never lands under either.
      expect(margin.bottom, greaterThanOrEqualTo(16));

      final text = tester.widget<Text>(find.text('فشل الاتصال'));
      expect(text.style!.fontSize, greaterThanOrEqualTo(ErrorBanner.minFontSize));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second error replaces the first instead of stacking',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showAppError(context, 'الأول'),
                  child: const Text('one'),
                ),
                ElevatedButton(
                  onPressed: () => showAppError(context, 'التاني'),
                  child: const Text('two'),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.tap(find.text('one'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('two'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('التاني'), findsOneWidget);
      expect(find.text('الأول'), findsNothing);
    });
  });
}
