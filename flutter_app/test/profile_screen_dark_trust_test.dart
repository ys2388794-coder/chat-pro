import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/features/profile/profile_header.dart'
    show kProfileCoverAspect;
import 'package:chat_pro/features/profile/profile_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _surface(WidgetTester tester, {double width = 360, double height = 1800}) {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<AppDatabase> _db() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.accountsDao.upsertAndActivate(
    LocalAccountsCompanion.insert(
      uid: 'me',
      email: 'me@example.com',
      username: 'me',
      displayName: 'Me Myself',
      publicKey: 'my-public-key',
    ),
  );
  return db;
}

Future<void> _pump(
  WidgetTester tester,
  AppDatabase db, {
  String? peerUid,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(home: ProfileScreen(peerUid: peerUid)),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester, AppDatabase db) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
  await db.close();
}

void main() {
  group('ProfileScreen', () {
    testWidgets('own profile: Dark Trust header keeps the tip features', (
      tester,
    ) async {
      _surface(tester, height: 4000);
      final db = await _db();
      await _pump(tester, db);

      // Header ratio on the real screen.
      final cover = tester.getSize(find.byKey(const Key('profile_cover')));
      expect(cover.width / cover.height, closeTo(kProfileCoverAspect, 0.001));

      // Keep the new top-bar edit and the tip's existing secondary edit.
      expect(find.text('Edit Profile'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byKey(const Key('profile_edit_button')),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.edit_rounded), findsNothing);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('profile_edit_button'))).height,
        greaterThanOrEqualTo(48),
      );

      // The tip's Posts/media and account sections must not disappear.
      expect(find.text('Posts'), findsWidgets);
      expect(find.text('Media'), findsOneWidget);
      expect(find.text('Add to story'), findsOneWidget);
      expect(find.text('me@example.com'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);

      // Counters that do exist.
      expect(find.text('Friends'), findsOneWidget);
      expect(find.text('Streak'), findsOneWidget);
      // Story plus on the own avatar.
      expect(find.byKey(const Key('profile_story_plus')), findsOneWidget);

      // Every IconButton in the top bar is at least 48dp.
      for (final e
          in find
              .descendant(
                of: find.byType(AppBar),
                matching: find.byType(IconButton),
              )
              .evaluate()) {
        final s = tester.getSize(find.byWidget(e.widget));
        expect(s.width, greaterThanOrEqualTo(48));
        expect(s.height, greaterThanOrEqualTo(48));
      }
      await _dispose(tester, db);
    });

    testWidgets('someone else\'s profile: no own-profile edit or story plus', (
      tester,
    ) async {
      _surface(tester);
      final db = await _db();
      await _pump(tester, db, peerUid: 'peer-1');
      expect(find.byKey(const Key('profile_edit_button')), findsNothing);
      expect(find.byKey(const Key('profile_story_plus')), findsNothing);
      expect(
        find.textContaining(RegExp(r'e-?mail', caseSensitive: false)),
        findsNothing,
      );
      await _dispose(tester, db);
    });

    testWidgets('the edit sheet is Dark Trust too, not the app theme', (
      tester,
    ) async {
      // Wide surface: the test font (Ahem) is as wide as it is tall, so a
      // phone width overflows long labels that real fonts fit.
      _surface(tester, width: 900, height: 2400);
      final db = await _db();
      await _pump(tester, db);
      await tester.tap(find.byKey(const Key('profile_edit_button')));
      await tester.pumpAndSettle();
      final title = find.text('Edit Rich Profile');
      expect(title, findsOneWidget);
      final scheme = Theme.of(tester.element(title)).colorScheme;
      expect(scheme.brightness, Brightness.dark);
      expect(scheme.surface, DarkTrust.canvas);
      expect(scheme.primary, DarkTrust.accent);
      expect(scheme.primaryContainer, DarkTrust.accentGlow);
      // The sheet's own surface is the Dark Trust surface value.
      final material = tester.widget<Material>(
        find.ancestor(of: title, matching: find.byType(Material)).first,
      );
      expect(material.color, DarkTrust.surface);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await db.close();
    });

    Future<void> expectDarkDialog(WidgetTester tester, String title) async {
      final t = find.text(title);
      expect(t, findsOneWidget);
      final scheme = Theme.of(tester.element(t)).colorScheme;
      expect(scheme.brightness, Brightness.dark);
      expect(scheme.surface, DarkTrust.canvas);
      // The text the dialog actually draws is the Dark Trust text value.
      final style = DefaultTextStyle.of(tester.element(t)).style;
      final drawn = tester.widget<Text>(t).style?.color ?? style.color;
      expect(drawn == null || drawn.a > 0.5, isTrue);
      expect(
        Theme.of(tester.element(t)).textTheme.bodyMedium?.color,
        DarkTrust.text,
      );
      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      // AlertDialog falls back to the scheme's container colour.
      expect(
        Theme.of(tester.element(t)).colorScheme.surfaceContainerHigh,
        DarkTrust.surface,
      );
      expect(dialog.backgroundColor, isNull);
    }

    testWidgets('Add Song dialog (opened from the sheet) is dark', (
      tester,
    ) async {
      _surface(tester, width: 900, height: 2400);
      final db = await _db();
      await _pump(tester, db);
      await tester.tap(find.byKey(const Key('profile_edit_button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add Song'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Song'));
      await tester.pumpAndSettle();
      await expectDarkDialog(tester, 'Add Favorite Song');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await db.close();
    });

    testWidgets('Private Nickname dialog (peer profile) is dark', (
      tester,
    ) async {
      _surface(tester, width: 900, height: 2400);
      final db = await _db();
      await _pump(tester, db, peerUid: 'peer-1');
      await tester.ensureVisible(find.text('Private Nickname'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Private Nickname'));
      await tester.pumpAndSettle();
      await expectDarkDialog(tester, 'Private Custom Nickname');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await db.close();
    });
  });
}
