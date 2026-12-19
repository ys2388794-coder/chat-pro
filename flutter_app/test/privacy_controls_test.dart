import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/router/app_router.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/core/theme/editorial_tokens.dart';
import 'package:chat_pro/features/settings/settings_pages.dart';
import 'package:chat_pro/features/settings/settings_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the two privacy reads and writes the way the server would, and
/// remembers what the screen asked for.
class _FakeSupabase extends SupabaseService {
  bool lastSeen = true;
  bool photo = true;
  bool acceptWrites = true;
  final List<Map<String, bool?>> writes = <Map<String, bool?>>[];

  @override
  Future<Map<String, bool>?> readProfilePrivacy() async => <String, bool>{
        'show_last_seen': lastSeen,
        'show_profile_photo': photo,
      };

  @override
  Future<bool> setProfilePrivacy({
    bool? showLastSeen,
    bool? showProfilePhoto,
  }) async {
    writes.add(<String, bool?>{
      'show_last_seen': showLastSeen,
      'show_profile_photo': showProfilePhoto,
    });
    if (!acceptWrites) return false;
    if (showLastSeen != null) lastSeen = showLastSeen;
    if (showProfilePhoto != null) photo = showProfilePhoto;
    return true;
  }
}

void main() {
  late AppDatabase db;
  late _FakeSupabase supabase;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    supabase = _FakeSupabase();
  });

  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {String lang = 'en'}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          supabaseServiceProvider.overrideWithValue(supabase),
          localeProvider.overrideWith((_) => Locale(lang)),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            extensions: [EditorialTokens.light],
          ),
          locale: Locale(lang),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [...GlobalMaterialLocalizations.delegates],
          home: const SettingsPrivacyPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder switchIn(String title) => find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(SettingsRow),
        ),
        matching: find.byType(Switch),
      );

  test('a privacy flag is on unless the row says otherwise', () {
    expect(privacyFlagEnabled(null), isTrue);
    expect(privacyFlagEnabled(''), isTrue);
    expect(privacyFlagEnabled('true'), isTrue);
    expect(privacyFlagEnabled('false'), isFalse);
  });

  testWidgets('both switches show what the profile row holds', (tester) async {
    supabase
      ..lastSeen = false
      ..photo = false;
    await pump(tester);

    expect(tester.widget<Switch>(switchIn('Last seen')).value, isFalse);
    expect(tester.widget<Switch>(switchIn('Profile photo')).value, isFalse);
    expect(supabase.writes, isEmpty);

    // The last known answer is kept for the next launch, offline included.
    expect(
      privacyFlagEnabled(await db.settingsDao.getString(showLastSeenKey)),
      isFalse,
    );
    expect(
      privacyFlagEnabled(await db.settingsDao.getString(showProfilePhotoKey)),
      isFalse,
    );
  });

  testWidgets('turning last seen off writes that switch only', (tester) async {
    await pump(tester);

    await tester.tap(switchIn('Last seen'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.widget<Switch>(switchIn('Last seen')).value, isFalse);
    expect(tester.widget<Switch>(switchIn('Profile photo')).value, isTrue);
    expect(supabase.writes, [
      {'show_last_seen': false, 'show_profile_photo': null},
    ]);
    expect(
      privacyFlagEnabled(await db.settingsDao.getString(showLastSeenKey)),
      isFalse,
    );
    expect(
      privacyFlagEnabled(await db.settingsDao.getString(showProfilePhotoKey)),
      isTrue,
    );
  });

  testWidgets('turning the photo off writes that switch only', (tester) async {
    await pump(tester);

    await tester.tap(switchIn('Profile photo'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.widget<Switch>(switchIn('Profile photo')).value, isFalse);
    expect(tester.widget<Switch>(switchIn('Last seen')).value, isTrue);
    expect(supabase.writes, [
      {'show_last_seen': null, 'show_profile_photo': false},
    ]);
  });

  testWidgets('a switch the server refused goes back and says why',
      (tester) async {
    supabase.acceptWrites = false;
    await pump(tester);

    await tester.tap(switchIn('Last seen'));
    await tester.pump(const Duration(milliseconds: 300));

    // The database enforces these, so the screen must not show a state the
    // row does not hold.
    expect(tester.widget<Switch>(switchIn('Last seen')).value, isTrue);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(supabase.writes, [
      {'show_last_seen': false, 'show_profile_photo': null},
    ]);
    expect(
      privacyFlagEnabled(await db.settingsDao.getString(showLastSeenKey)),
      isTrue,
    );
  });

  testWidgets('the Arabic page labels the two switches', (tester) async {
    await pump(tester, lang: 'ar');

    expect(find.text('آخر ظهور'), findsOneWidget);
    expect(find.text('صورة البروفايل'), findsOneWidget);
    expect(find.text('لما تقفلها، محدش هيعرف آخر مرة كنت متصل فيها'), findsOneWidget);
  });
}
