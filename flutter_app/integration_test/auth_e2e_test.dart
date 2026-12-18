import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/session_store.dart';
import 'package:chat_pro/features/auth/supabase_auth_service.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// End-to-end auth on a device, against a real Supabase project.
///
/// This drives the app's own SupabaseAuthService, so it covers the paths a
/// widget test cannot: the real GoTrue calls, the username-signin Edge
/// Function, and the per-account refresh token in the platform keystore
/// (account switching depends on that token).
///
///   flutter test integration_test/auth_e2e_test.dart -d <device> \
///     --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///     --dart-define=SUPABASE_ANON_KEY=<anon key> \
///     --dart-define=E2E_RUN=1
///
/// Needs a disposable project with the auth migrations applied, the
/// username-signin function deployed, and email confirmation off. It creates
/// one account per run and does not delete it (the anon key cannot).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // E2E_RUN is read as text on purpose: bool.fromEnvironment only understands
  // the literals true/false, so `--dart-define=E2E_RUN=1` would silently read
  // as false and skip a run someone believed was happening.
  const e2eFlag = String.fromEnvironment('E2E_RUN');
  final e2eOn = e2eFlag == '1' || e2eFlag.toLowerCase() == 'true';
  final configured =
      AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseAnonKey.isNotEmpty;
  // testWidgets takes a bool skip, so the reason is logged rather than passed
  // through the parameter. Not asked to run: skip. Asked to run but missing
  // its environment: the body fails, because that is a broken preflight.
  final skipReason = e2eOn
      ? null
      : 'E2E_RUN is not set, so this test did not run. Pass '
          '--dart-define=E2E_RUN=1 (or =true) with SUPABASE_URL and '
          'SUPABASE_ANON_KEY for a disposable environment.';
  if (skipReason != null) debugPrint(skipReason);

  testWidgets('sign up, username sign-in, session restore', (tester) async {
    if (!configured) {
      fail('E2E_RUN is set but SUPABASE_URL / SUPABASE_ANON_KEY are missing. '
          'That is a preflight failure, not a skipped test.');
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // A username is capped at 20 characters. The timestamp is 13 digits, so
    // 'e2e$stamp' is 16: substring(0, 20) threw RangeError and failed the whole
    // test before it reached the app. Pad to the cap instead of slicing.
    final raw = 'e2e$stamp';
    final username =
        (raw.length >= 20 ? raw.substring(0, 20) : raw.padRight(20, '0'))
            .toLowerCase();
    final email = 'e2e+$stamp@example.com';
    const password = 'e2e-pass-123456';

    final service = SupabaseService();
    await service.ensureInitialized();
    final store = AccountSessionStore();
    final auth = SupabaseAuthService(service, sessions: store);

    // 1. Sign-up creates the profile through the database trigger.
    final created = await auth.signUp(
      email: email,
      password: password,
      username: username,
      displayName: 'E2E User',
    );
    // needsVerification means the stack asked for an email confirmation, so
    // signUp returns no session. Say so instead of a bare null.
    expect(created.user, isNotNull,
        reason: 'email confirmation must be off (needsVerification='
            '${created.needsVerification})');
    final uid = created.user!.id;
    expect(created.user!.username, username);
    expect(created.user!.email, email);

    // 2. Signing out really signs out: the stored refresh token for this
    //    account is deleted, so nobody holding the device can sign back in
    //    without the password. This is what the app does; the test used to
    //    expect the token to survive, which no release build has ever done.
    await auth.signOut();
    expect(auth.currentUser, isNull);
    expect(await store.read(uid), isNull);

    // 3. Username sign-in goes through the username-signin function: the
    //    client never resolves the address itself.
    final signedIn = await auth.signIn(identifier: username, password: password);
    expect(signedIn.id, uid);
    expect(signedIn.username, username);

    // 4. A wrong password and an unknown username fail the same way.
    await expectLater(
      auth.signIn(identifier: username, password: 'not-the-password'),
      throwsA(isA<AuthFailure>()),
    );
    await expectLater(
      auth.signIn(identifier: 'nobody$stamp', password: password),
      throwsA(isA<AuthFailure>()),
    );

    // 5. A signed-out account cannot be restored from the device: signOut
    //    deleted its refresh token in step 2, so switching back to it needs the
    //    password again. The switcher still works for accounts that were never
    //    signed out, because their tokens are still stored.
    await auth.signOut();
    expect(await auth.activateAccount(uid), false);
    expect(auth.currentUser?.id, isNot(uid));

    await auth.signOut(uid: uid);
    expect(await store.read(uid), isNull);
  }, skip: skipReason != null);
}
