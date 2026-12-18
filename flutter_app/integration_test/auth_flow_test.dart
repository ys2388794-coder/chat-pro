import 'dart:math';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/push/one_signal_service.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/clerk_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// On-device end-to-end auth + messaging verification against the real
/// Clerk test instance and Supabase project.
///
/// Uses Clerk test-mode identities (`<name>+clerk_test@example.com`,
/// verification code `424242`). Passwords are generated randomly inside
/// the test and never logged. When the backend keys are not provided
/// via --dart-define the test exits early (counts as passed) so local
/// runs without secrets stay green.
/// Long random password, generated fresh per run and never logged.
/// 24 chars with at least one lower/upper/digit/symbol so it always
/// clears Clerk's minimum length and is never a breached password.
/// (The only literal passwords in this file are the negative-test
/// fixtures — too short / known-breached — which are never used as a
/// real account password.)
String _randomPassword() {
  const lower = 'abcdefghijklmnopqrstuvwxyz';
  const upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  const digits = '0123456789';
  const symbols = '!@#%';
  const all = '$lower$upper$digits$symbols';
  final rnd = Random.secure();
  final chars = <String>[
    lower[rnd.nextInt(lower.length)],
    upper[rnd.nextInt(upper.length)],
    digits[rnd.nextInt(digits.length)],
    symbols[rnd.nextInt(symbols.length)],
    ...List.generate(20, (_) => all[rnd.nextInt(all.length)]),
  ]..shuffle(rnd);
  return chars.join();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // pumpWidget does not run main(), so the OneSignal plugin would stay
  // uninitialized and any identity call would throw PlatformException
  // ("Must call 'initWithContext' first") — including as a late async
  // error after test completion. Initialize it here, once, through the
  // same memoized service the app uses.
  setUpAll(() async => await OneSignalService.instance.initialize());

  testWidgets(
    'sign-up, sign-in, error states, device code, and message send',
    (tester) async {
      if (!AppConfig.isClerkConfigured || !AppConfig.isSupabaseConfigured) {
        // No backend keys in this run: nothing to verify against.
        return;
      }
      // Real network/Realtime work must run outside the fake-async zone
      // that testWidgets installs, or HTTP futures never complete.
      await tester.runAsync(() async {

      final clerk = ClerkAuthService();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final emailA = 'alice$stamp+clerk_test@example.com';
      final emailB = 'bob$stamp+clerk_test@example.com';
      final password = _randomPassword();

      Future<ClerkUser> completeVerification(
        Future<dynamic> Function() start,
      ) async {
        try {
          final result = await start();
          if (result is ClerkUser) return result;
          if (result is ClerkSignUpResult && result.user != null) {
            return result.user!;
          }
          throw StateError('unexpected sign-in result: $result');
        } on VerificationNeededException catch (v) {
          return clerk.verifySignInCode(
            signInId: v.flowId,
            code: '424242',
            secondFactor: v.secondFactor,
          );
        }
      }

      // ── Short password is rejected (< Clerk minimum of 8) ──
      await expectLater(
        clerk.signUp(
          email: emailA,
          password: 'Ab1!',
          username: 'alice$stamp',
          displayName: 'Alice E2E',
        ),
        throwsA(isA<AuthFailure>().having(
          (e) => friendlyErrorMessage(e, isArabic: false),
          'friendly',
          contains('at least 8 characters'),
        )),
      );

      // ── Breached password is rejected (compromised-password check) ──
      // 'password123' below is the intentionally known-breached
      // negative-test fixture (never an account password); real test
      // accounts use the long random per-run password above.
      await expectLater(
        clerk.signUp(
          email: emailA,
          password: 'password123',
          username: 'alice$stamp',
          displayName: 'Alice E2E',
        ),
        throwsA(isA<AuthFailure>().having(
          (e) => friendlyErrorMessage(e, isArabic: false),
          'friendly',
          contains('data breach'),
        )),
      );

      // ── Sign-up succeeds; wrong code first, then the test code ──
      // 424242 only works for +clerk_test addresses — prove the exact
      // address under verification carries it (emails are test data;
      // passwords are never logged).
      expect(emailA.contains('+clerk_test'), isTrue);
      expect(emailB.contains('+clerk_test'), isTrue);
      // ignore: avoid_print
      print('CLERK-DIAG verify sign-up email=$emailA '
          'containsPlusClerkTest=${emailA.contains('+clerk_test')}');
      final signUp = await clerk.signUp(
        email: emailA,
        password: password,
        username: 'alice$stamp',
        displayName: 'Alice E2E',
      );
      if (signUp.needsVerification && signUp.signUpId != null) {
        // Marker: the NEXT attempt_verification for this sign_up is the
        // INTENTIONAL wrong-code probe (fixture 000000). A 422
        // form_code_incorrect right after this line is the negative
        // test itself — NOT a first-attempt anomaly.
        // ignore: avoid_print
        print('CLERK-DIAG probe: intentional wrong-code attempt '
            '(fixture 000000) for signUp=${signUp.signUpId}');
        await expectLater(
          clerk.verifySignUpCode(signUpId: signUp.signUpId!, code: '000000'),
          throwsA(isA<AuthFailure>().having(
            (e) => friendlyErrorMessage(e, isArabic: false),
            'friendly',
            contains('incorrect'),
          )),
        );
      }
      if (signUp.user == null && signUp.signUpId == null) {
        throw StateError('sign-up A returned neither user nor signUpId');
      }
      // Marker: the next attempt_verification carries the REAL test
      // code (424242). A 422 on THIS attempt would be a genuine
      // first-attempt failure worth investigating in the artifact.
      // ignore: avoid_print
      print('CLERK-DIAG probe: real-code attempt (424242) for '
          'signUp=${signUp.signUpId}');
      final alice = signUp.user ??
          await clerk.verifySignUpCode(
            signUpId: signUp.signUpId!,
            code: '424242',
          );
      expect(alice.email, emailA);
      // Fresh client for the second user (mirrors app account switching).
      await clerk.signOut();

      // ── Second user (message recipient) ──
      final signUpB = await clerk.signUp(
        email: emailB,
        password: password,
        username: 'bob$stamp',
        displayName: 'Bob E2E',
      );
      if (signUpB.user == null && signUpB.signUpId == null) {
        throw StateError('sign-up B returned neither user nor signUpId');
      }
      final bob = signUpB.user ??
          await clerk.verifySignUpCode(
            signUpId: signUpB.signUpId!,
            code: '424242',
          );

      // ── Sign-in (completes a Device Trust email code if asked) ──
      await clerk.signOut();
      final signedIn = await completeVerification(
        () => clerk.signIn(identifier: emailA, password: password),
      );
      expect(signedIn.id, alice.id);

      // ── Message send + realtime receive over Supabase ──
      final supabase = SupabaseService();
      await supabase.ensureInitialized();
      await supabase.syncClerkProfile(
        userId: alice.id,
        username: alice.username,
        displayName: alice.displayName,
        email: alice.email,
      );
      await supabase.syncClerkProfile(
        userId: bob.id,
        username: bob.username,
        displayName: bob.displayName,
        email: bob.email,
      );
      final chat = SupabaseChatService(supabase);
      final convId = await chat.ensureDirectConversation(
        myUid: alice.id,
        peerUid: bob.id,
      );
      final received = chat
          .watchMessages(convId)
          .firstWhere((row) => row['sender_id'] == alice.id)
          .timeout(const Duration(seconds: 25));
      await Future<void>.delayed(const Duration(seconds: 2));
      final sent = await chat.sendMessage(
        conversationId: convId,
        senderId: alice.id,
        type: 'text',
        body: 'integration hello $stamp',
        notifyPeerUid: bob.id,
        senderName: alice.displayName,
      );
      expect(sent['body'], 'integration hello $stamp');
      final row = await received;
      expect(row['body'], 'integration hello $stamp');

      // ── Clean up every Supabase row this test created ──
      try {
        final client = supabase.client;
        await client.from('messages').delete().eq('conversation_id', convId);
        await client
            .from('conversation_members')
            .delete()
            .eq('conversation_id', convId);
        await client.from('conversations').delete().eq('id', convId);
        await client.from('profiles').delete().inFilter('id', [alice.id, bob.id]);
      } catch (_) {
        // Cleanup is best-effort; rows carry E2E identities if left behind.
      }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  // Any Gmail-shaped address must work: dots, plus-tags and uppercase
  // in the local part/domain, through sign-up -> email-code verify ->
  // sign-out -> sign-in (completing a Device Trust code when asked).
  // A per-run stamp keeps each address unique across CI runs while
  // preserving the requested shapes.
  testWidgets(
    'gmail-shaped +clerk_test addresses: sign-up, verify, sign-in',
    (tester) async {
      if (!AppConfig.isClerkConfigured || !AppConfig.isSupabaseConfigured) {
        return;
      }
      await tester.runAsync(() async {
        final clerk = ClerkAuthService();
        final supabase = SupabaseService();
        await supabase.ensureInitialized();
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final password = _randomPassword();
        final addresses = <String>[
          'name.dots$stamp+clerk_test@gmail.com',
          'UPPER$stamp+clerk_test@GMAIL.COM',
          'plain$stamp+clerk_test@gmail.com',
        ];
        final createdIds = <String>[];

        Future<ClerkUser> signInCompletingCode(
          String identifier,
        ) async {
          try {
            return await clerk.signIn(
              identifier: identifier,
              password: password,
            );
          } on VerificationNeededException catch (v) {
            return clerk.verifySignInCode(
              signInId: v.flowId,
              code: '424242',
              secondFactor: v.secondFactor,
            );
          }
        }

        try {
          for (var i = 0; i < addresses.length; i++) {
            final address = addresses[i];
            // 424242 only works for +clerk_test addresses — assert and
            // log the exact address under verification each time.
            expect(address.contains('+clerk_test'), isTrue);
            // ignore: avoid_print
            print('CLERK-DIAG gmail verify email=$address '
                'containsPlusClerkTest=${address.contains('+clerk_test')}');
            final signUp = await clerk.signUp(
              email: address,
              password: password,
              username: 'gmail$stamp$i',
              displayName: 'Gmail E2E $i',
            );
            // Marker: the next attempt_verification for this sign_up
            // carries the REAL test code (424242) — no wrong-code probe
            // in this loop. A 422 here would be a genuine first-attempt
            // failure.
            // ignore: avoid_print
            print('CLERK-DIAG gmail: real-code attempt (424242) for '
                'signUp=${signUp.signUpId}');
            final user = signUp.user ??
                await clerk.verifySignUpCode(
                  signUpId: signUp.signUpId!,
                  code: '424242',
                );
            createdIds.add(user.id);
            // Clerk stores the identity normalized; casing must not matter.
            expect(user.email.toLowerCase(), address.toLowerCase());
            await supabase.syncClerkProfile(
              userId: user.id,
              username: user.username,
              displayName: user.displayName,
              email: user.email,
            );
            await clerk.signOut();

            // The uppercase address also signs in typed all-lowercase.
            final signInAs = i == 1 ? address.toLowerCase() : address;
            final signedIn = await signInCompletingCode(signInAs);
            expect(signedIn.id, user.id);
            await clerk.signOut();
          }
        } finally {
          // Remove the Supabase profiles created for these test users.
          try {
            if (createdIds.isNotEmpty) {
              await supabase.client
                  .from('profiles')
                  .delete()
                  .inFilter('id', createdIds);
            }
          } catch (_) {}
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

}
