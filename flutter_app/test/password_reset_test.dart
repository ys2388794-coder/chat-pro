import 'dart:io';
import 'dart:ui' as ui;

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/features/auth/password_reset_screen.dart';
import 'package:chat_pro/features/auth/supabase_auth_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The forgotten-password flow: the email step, the plain confirmation that
/// never reveals whether an address has an account, the new-password step with
/// the app's own rule, and the four failures a person actually hits.
class _FakeAuth extends SupabaseAuthService {
  _FakeAuth() : super(SupabaseService());

  final List<String> sent = [];
  Object? sendError;
  Object? updateError;
  String? savedPassword;
  bool recoveryCompleted = false;

  @override
  Future<void> sendPasswordReset(String email) async {
    if (sendError != null) throw sendError!;
    sent.add(email);
  }

  @override
  Future<void> updatePassword(String password) async {
    if (updateError != null) throw updateError!;
    savedPassword = password;
  }

  @override
  Future<AuthUser?> completeRecovery() async {
    recoveryCompleted = true;
    return null;
  }

  @override
  bool get recoveryPending => false;

  @override
  Stream<void> get recoverySessions => const Stream<void>.empty();
}

void main() {
  setUpAll(loadRenderFonts);

  late _FakeAuth auth;
  late AppDatabase db;

  setUp(() {
    auth = _FakeAuth();
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async => db.close());

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    GlobalKey? boundary,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final app = ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: screen,
      ),
    );
    await tester.pumpWidget(
      boundary == null ? app : RepaintBoundary(key: boundary, child: app),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    final outDir = Directory(
      '${Directory.systemTemp.path}/chat_pro_reset_renders',
    )..createSync(recursive: true);
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2.75));
    final bytes = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.png),
    );
    File('${outDir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    expect(File('${outDir.path}/$name.png').existsSync(), isTrue);
  }

  testWidgets('the email step asks first and never sends a broken address',
      (tester) async {
    await pump(tester, const ForgotPasswordScreen());

    expect(find.text('نسيت كلمة السر؟'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'not-an-email');
    await tester.tap(find.text('ابعت لينك الاستعادة'));
    await tester.pump();

    expect(find.text('أدخل بريداً صحيحاً'), findsOneWidget);
    expect(auth.sent, isEmpty);
  });

  testWidgets('a real address sends, and the confirmation claims nothing',
      (tester) async {
    await pump(tester, const ForgotPasswordScreen());

    await tester.enterText(find.byType(TextFormField), 'sara@example.com');
    await tester.tap(find.text('ابعت لينك الاستعادة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(auth.sent, ['sara@example.com']);
    expect(find.text('بص على إيميلك'), findsOneWidget);
    expect(find.text('sara@example.com'), findsOneWidget);
    // The one sentence that must never promise the account exists.
    expect(
      find.textContaining('لو الإيميل ده مسجّل عندنا'),
      findsOneWidget,
    );
    expect(find.textContaining('مفيش حساب'), findsNothing);
  });

  testWidgets('an offline send says so and leaves the form usable',
      (tester) async {
    auth.sendError = const BackendUnavailableException('SocketException: failed host lookup');
    await pump(tester, const ForgotPasswordScreen());

    await tester.enterText(find.byType(TextFormField), 'sara@example.com');
    await tester.tap(find.text('ابعت لينك الاستعادة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(
      find.textContaining('غير متصل بالإنترنت'),
      findsOneWidget,
    );
    expect(find.text('ابعت لينك الاستعادة'), findsOneWidget);
  });

  testWidgets('too many attempts is said plainly', (tester) async {
    auth.sendError = const AuthFailure('over_email_send_rate_limit', '', 'rate limited', 429);
    await pump(tester, const ForgotPasswordScreen());

    await tester.enterText(find.byType(TextFormField), 'sara@example.com');
    await tester.tap(find.text('ابعت لينك الاستعادة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.textContaining('محاولات كثيرة'), findsOneWidget);
  });

  testWidgets('the new-password step applies the same rule as sign-up',
      (tester) async {
    await pump(tester, const SetNewPasswordScreen());

    await tester.enterText(find.byType(TextFormField).first, 'short');
    await tester.enterText(find.byType(TextFormField).last, 'short');
    await tester.tap(find.text('احفظ كلمة السر'));
    await tester.pump();

    expect(find.text('8 أحرف على الأقل'), findsWidgets);
    expect(auth.savedPassword, isNull);
  });

  testWidgets('two different passwords are refused before the server is asked',
      (tester) async {
    await pump(tester, const SetNewPasswordScreen());

    await tester.enterText(find.byType(TextFormField).first, 'longenough1');
    await tester.enterText(find.byType(TextFormField).last, 'longenough2');
    await tester.tap(find.text('احفظ كلمة السر'));
    await tester.pump();

    expect(find.text('الكلمتين مش زي بعض'), findsOneWidget);
    expect(auth.savedPassword, isNull);
  });

  testWidgets('a good password is saved and the session continues',
      (tester) async {
    await pump(tester, const SetNewPasswordScreen());

    await tester.enterText(find.byType(TextFormField).first, 'longenough1');
    await tester.enterText(find.byType(TextFormField).last, 'longenough1');
    await tester.tap(find.text('احفظ كلمة السر'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(auth.savedPassword, 'longenough1');
    expect(auth.recoveryCompleted, isTrue);
    expect(find.text('اتغيّرت كلمة السر'), findsOneWidget);
  });

  testWidgets('a spent link offers a new one', (tester) async {
    auth.updateError = const AuthFailure('reset_link_expired');
    await pump(tester, const SetNewPasswordScreen());

    await tester.enterText(find.byType(TextFormField).first, 'longenough1');
    await tester.enterText(find.byType(TextFormField).last, 'longenough1');
    await tester.tap(find.text('احفظ كلمة السر'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.textContaining('انتهت صلاحيته'), findsOneWidget);
    expect(find.text('ابعت لينك جديد'), findsOneWidget);
  });

  test('the failures read in Arabic, not in server words', () {
    expect(
      friendlyErrorMessage(const AuthFailure('same_password'), isArabic: true),
      contains('مختلفة عن القديمة'),
    );
    expect(
      friendlyErrorMessage(const AuthFailure('reset_link_expired'), isArabic: true),
      contains('انتهت صلاحيته'),
    );
    expect(
      friendlyErrorMessage(const AuthFailure('weak_password'), isArabic: true),
      contains('8'),
    );
    expect(
      friendlyErrorMessage(
        const AuthFailure('over_email_send_rate_limit'),
        isArabic: true,
      ),
      contains('محاولات كثيرة'),
    );
  });

  testWidgets('renders the three steps in Arabic', (tester) async {
    final formKey = GlobalKey();
    await pump(tester, const ForgotPasswordScreen(), boundary: formKey);
    await shoot(tester, formKey, 'reset_forgot_form_ar');

    final sentKey = GlobalKey();
    await pump(tester, const ForgotPasswordScreen(), boundary: sentKey);
    await tester.enterText(find.byType(TextFormField), 'sara@example.com');
    await tester.tap(find.text('ابعت لينك الاستعادة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await shoot(tester, sentKey, 'reset_forgot_sent_ar');

    final newKey = GlobalKey();
    await pump(tester, const SetNewPasswordScreen(), boundary: newKey);
    await shoot(tester, newKey, 'reset_new_password_ar');
  });
}

/// The renders need the app's icon font and an Arabic face; without them the
/// PNG shows empty squares instead of a screen.
Future<void> loadRenderFonts() async {
  Future<void> register(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var added = false;
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
      added = true;
    }
    if (added) await loader.load();
  }

  final material =
      '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/';
  await register('MaterialIcons', ['${material}MaterialIcons-Regular.otf']);
  await register('NotoSansArabic', [
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Medium.ttf',
  ]);
}
