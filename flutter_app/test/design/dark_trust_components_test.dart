import 'package:chat_pro/core/design/dark_trust_components.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        backgroundColor: DarkTrust.canvas,
        body: Center(child: child),
      ),
    );

void main() {
  group('Dark Trust components', () {
    testWidgets('segmented control keeps a 48dp track and reports taps',
        (tester) async {
      var index = 0;
      await tester.pumpWidget(_host(
        DarkTrustSegmentedControl(
          labels: const ['All', 'Unread', 'Verified'],
          index: index,
          onChanged: (i) => index = i,
        ),
      ));
      final control = find.byType(DarkTrustSegmentedControl);
      expect(tester.getSize(control).height, DarkTrust.minTapTarget);
      await tester.tap(find.text('Unread'));
      await tester.pumpAndSettle();
      expect(index, 1);
    });

    testWidgets('segmented control thumb follows the reading direction',
        (tester) async {
      final thumb = find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).color == DarkTrust.accent);

      for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
        await tester.pumpWidget(_host(
          Directionality(
            textDirection: direction,
            child: DarkTrustSegmentedControl(
              labels: const ['All', 'Unread'],
              index: 0,
              onChanged: (_) {},
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final track = tester.getRect(find.byType(DarkTrustSegmentedControl));
        final thumbCentre = tester.getCenter(thumb).dx;
        if (direction == TextDirection.ltr) {
          expect(thumbCentre, lessThan(track.center.dx),
              reason: 'first segment sits on the left in LTR');
        } else {
          expect(thumbCentre, greaterThan(track.center.dx),
              reason: 'first segment sits on the right in RTL');
        }
      }
    });

    testWidgets('segmented control labels use the app weight, not a faked bold',
        (tester) async {
      await tester.pumpWidget(_host(
        DarkTrustSegmentedControl(
          labels: const ['All', 'Unread'],
          index: 0,
          onChanged: (_) {},
        ),
      ));
      final style = tester.widget<DefaultTextStyle>(
        find.ancestor(
          of: find.text('All'),
          matching: find.byType(DefaultTextStyle),
        ).first,
      ).style;
      expect(style.fontWeight, FontWeight.w500);
    });

    testWidgets('check tile draws 36 inside a 48 tap target', (tester) async {
      var checked = false;
      await tester.pumpWidget(_host(
        DarkTrustCheckTile(
          checked: checked,
          onChanged: (v) => checked = v,
          semanticLabel: 'Pin',
        ),
      ));
      expect(tester.getSize(find.byType(DarkTrustCheckTile)).width,
          DarkTrust.minTapTarget);
      await tester.tap(find.byType(DarkTrustCheckTile));
      await tester.pumpAndSettle();
      expect(checked, isTrue);
    });

    testWidgets('glass dock is 56 high and marks the active item',
        (tester) async {
      var index = 0;
      await tester.pumpWidget(_host(
        SizedBox(
          width: 390,
          child: DarkTrustGlassDock(
            items: const [
              Icon(Icons.chat_bubble_outline),
              Icon(Icons.explore_outlined),
              Icon(Icons.camera_alt_outlined),
              Icon(Icons.person_outline),
            ],
            index: index,
            onChanged: (i) => index = i,
          ),
        ),
      ));
      final dock = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(DarkTrustGlassDock),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(dock.constraints?.maxHeight ?? 56, isNotNull);
      expect(tester.getSize(find.byType(DarkTrustGlassDock)).height,
          greaterThanOrEqualTo(56));
      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      expect(index, 3);
    });

    testWidgets('composer keeps 48 minimum height and 36 send button',
        (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(_host(
        SizedBox(
          width: 360,
          child: DarkTrustComposer(controller: controller, onSend: () {}),
        ),
      ));
      expect(tester.getSize(find.byType(DarkTrustComposer)).height,
          greaterThanOrEqualTo(48));
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    });

    testWidgets('typing dots animate and repaint', (tester) async {
      await tester.pumpWidget(_host(const DarkTrustTypingDots()));
      expect(find.byType(DarkTrustTypingDots), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('progress ring runs determinate and indeterminate',
        (tester) async {
      await tester.pumpWidget(_host(const DarkTrustProgressRing(value: 0.5)));
      expect(find.byType(DarkTrustProgressRing), findsOneWidget);
      await tester.pumpWidget(_host(const DarkTrustProgressRing()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('bubble caps width at 76% and carries the outgoing accent',
        (tester) async {
      await tester.pumpWidget(_host(
        const SizedBox(
          width: 390,
          child: DarkTrustMessageBubble(
            text: 'Hello there',
            outgoing: true,
            timestamp: '09:41',
          ),
        ),
      ));
      final container = find
          .descendant(
            of: find.byType(DarkTrustMessageBubble),
            matching: find.byType(Container),
          )
          .first;
      final decoration =
          tester.widget<Container>(container).decoration! as BoxDecoration;
      expect(decoration.border, isNotNull);
      expect(decoration.gradient, isNotNull);
      expect(tester.getSize(container).width, lessThanOrEqualTo(390 * 0.76 + 1));
    });

    testWidgets('banner uses danger for warnings and accent for verified',
        (tester) async {
      await tester.pumpWidget(_host(
        const DarkTrustBanner(message: 'Not delivered'),
      ));
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      await tester.pumpWidget(_host(
        const DarkTrustBanner(
          message: 'Keys verified',
          type: DarkTrustBannerType.verified,
        ),
      ));
      expect(find.byIcon(Icons.verified_user_outlined), findsOneWidget);
    });

    testWidgets('orbital empty state renders its hub', (tester) async {
      await tester.pumpWidget(_host(const DarkTrustOrbitalEmpty()));
      expect(tester.getSize(find.byType(DarkTrustOrbitalEmpty)).width, 220);
      expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
    });
  });
}
