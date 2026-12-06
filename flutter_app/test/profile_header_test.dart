import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/profile/profile_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _surface(WidgetTester tester, {double width = 360, double height = 1800}) {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _header({String? avatar, VoidCallback? onStoryTap}) => MaterialApp(
      home: Scaffold(
        backgroundColor: DarkTrust.canvas,
        body: SingleChildScrollView(
          child: ProfileHeader(
            displayName: 'Sam',
            username: 'sam',
            avatar: avatar,
            onStoryTap: onStoryTap,
          ),
        ),
      ),
    );

void main() {
  group('ProfileHeader', () {
    testWidgets('cover keeps the reference 311:260 ratio at several widths', (tester) async {
      for (final w in [320.0, 360.0, 412.0]) {
        _surface(tester, width: w);
        await tester.pumpWidget(_header(avatar: '🦊'));
        final size = tester.getSize(find.byKey(const Key('profile_cover')));
        expect(size.width, closeTo(w, 0.01));
        expect(size.width / size.height, closeTo(kProfileCoverAspect, 0.001));
        expect(kProfileCoverAspect, closeTo(311 / 260, 1e-9));
      }
    });

    testWidgets('avatar tile overlaps the cover bottom by the reference amount', (tester) async {
      _surface(tester);
      await tester.pumpWidget(_header(avatar: '🦊'));
      final cover = tester.getRect(find.byKey(const Key('profile_cover')));
      final avatar = tester.getRect(find.byKey(const Key('profile_avatar')));
      expect(avatar.size, const Size(kProfileAvatarSize, kProfileAvatarSize));
      expect(cover.bottom - avatar.top, closeTo(kProfileAvatarOverlap, 0.01));
    });

    testWidgets('unset avatar is a neutral grey tile with a silhouette', (tester) async {
      _surface(tester);
      await tester.pumpWidget(_header(avatar: ''));
      final box = tester.widget<Container>(
        find.descendant(of: find.byKey(const Key('profile_avatar')), matching: find.byType(Container)).first,
      );
      final deco = box.decoration! as BoxDecoration;
      final c = deco.color!;
      // Grey: the three channels differ by no more than the canvas tint.
      expect((c.r - c.g).abs() < 0.08 && (c.g - c.b).abs() < 0.12, isTrue);
      expect(c, isNot(DarkTrust.accent));
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    });

    testWidgets('story plus is small, shown only when set, and has a 48dp target', (tester) async {
      _surface(tester);
      await tester.pumpWidget(_header(avatar: '🦊'));
      expect(find.byKey(const Key('profile_story_plus')), findsNothing);

      var taps = 0;
      await tester.pumpWidget(_header(avatar: '🦊', onStoryTap: () => taps++));
      final plus = find.byKey(const Key('profile_story_plus'));
      expect(tester.getSize(plus), const Size(kProfileStoryPlusSize, kProfileStoryPlusSize));
      expect(kProfileStoryPlusSize, lessThan(kProfileAvatarSize / 3));
      final target = tester.getSize(find.ancestor(of: plus, matching: find.byType(GestureDetector)).first);
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      // A tap 20dp off the drawn circle still lands.
      await tester.tapAt(tester.getCenter(plus) + const Offset(-20, 0));
      await tester.tapAt(tester.getCenter(plus) + const Offset(0, 20));
      expect(taps, 2);
    });
  });
}
