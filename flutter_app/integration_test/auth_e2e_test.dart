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

  const run = bool.fromEnvironment('E2E_RUN', defaultValue: false);
  final configured =
      AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseAnonKey.isNotEmpty;
  // testWidgets takes a bool skip, so the reason is logged rather than passed
  // through the parameter.
  final skipReason = !configured
      ? 'No SUPABASE_URL / SUPABASE_ANON_KEY dart-defines: auth e2e skipped.'
      : (!run ? 'Set E2E_RUN=1 to create accounts on the project in SUPABASE_URL.' : null);
  if (skipReason != null) debugPrint(skipReason);

  testWidgets('sign up, username sign-in, session restore', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final username = 'e2e$stamp'.substring(0, 20).toLowerCase();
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
    expect(created.user, isNotNull, reason: 'email confirmation must be off');
    final uid = created.user!.id;
    expect(created.user!.username, username);
    expect(created.user!.email, email);

    // 2. Signing out keeps a refresh token for this account on the device.
    await auth.signOut();
    expect(auth.currentUser, isNull);
    expect(await store.read(uid), isNotNull);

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

    // 5. Account switching restores this account from the stored token.
    await auth.signOut();
    expect(await auth.activateAccount(uid), true);
    expect(auth.currentUser?.id, uid);

    await auth.signOut(uid: uid);
    expect(await store.read(uid), isNull);
  }, skip: skipReason != null);
}
