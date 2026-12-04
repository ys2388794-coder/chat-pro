import 'dart:convert';
import 'dart:math';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/clerk_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

/// On-device end-to-end auth + messaging verification against the real
/// Clerk test instance and Supabase project.
///
/// Uses Clerk test-mode identities (`<name>+clerk_test@example.com`,
/// verification code `424242`). Passwords are generated randomly inside
/// the test and never logged. When the backend keys are not provided
/// via --dart-define the test exits early (counts as passed) so local
/// runs without secrets stay green.
/// TEMPORARY: probe findings, re-printed by the last test in this file
/// so they land in the tail of the CI test log.
final List<String> _probeLines = [];

String _randomPassword() {
  const chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#%';
  final rnd = Random.secure();
  return List.generate(14, (_) => chars[rnd.nextInt(chars.length)]).join();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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
      final signUp = await clerk.signUp(
        email: emailA,
        password: password,
        username: 'alice$stamp',
        displayName: 'Alice E2E',
      );
      if (signUp.needsVerification && signUp.signUpId != null) {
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

  // TEMPORARY diagnostics: raw Clerk client/sign-up mechanics under
  // three continuity strategies (cookie / none / Authorization header).
  // Prints statuses, error codes and Set-Cookie NAMES only (no values,
  // no passwords). Remove once the sign-up flow is confirmed fixed.
  testWidgets(
    'probe: clerk client continuity',
    (tester) async {
      if (!AppConfig.isClerkConfigured) return;
      await tester.runAsync(() async {
        final base = AppConfig.frontendApiV1FromPublishableKey(
          AppConfig.clerkPublishableKey,
        );
        final stamp = DateTime.now().millisecondsSinceEpoch;
        String? clientCookie;

        Future<http.Response> call(
          String label,
          String method,
          String path, {
          Map<String, String>? body,
          bool withCookie = false,
          bool withAuthHeader = false,
        }) async {
          final headers = <String, String>{
            if (withCookie && clientCookie != null) 'Cookie': clientCookie!,
            if (withAuthHeader) ...{
              'Authorization': 'Bearer ${AppConfig.clerkPublishableKey}',
              'Clerk-API-Version': '2025-04-10',
            },
          };
          final uri = Uri.parse('$base$path');
          final resp = method == 'GET'
              ? await http.get(uri, headers: headers)
              : await http.post(uri, headers: headers, body: body);
          final setCookie = resp.headers['set-cookie'] ?? '';
          final m = RegExp(r'__client=[^;,]+').firstMatch(setCookie);
          if (m != null) clientCookie = m.group(0);
          final names = RegExp(r'(?:^|, )([A-Za-z0-9_\-]+)=')
              .allMatches(setCookie)
              .map((x) => x.group(1))
              .toSet()
              .join(',');
          final snippet =
              resp.body.length > 260 ? resp.body.substring(0, 260) : resp.body;
          final line = 'PROBE $label HTTP ${resp.statusCode} '
              'cookies=[$names] hasClient=${m != null} body=$snippet';
          _probeLines.add(line);
          // ignore: avoid_print
          print(line);
          return resp;
        }

        Map<String, String> signUpBody(String tag) => {
              'email_address': 'probe$tag$stamp+clerk_test@example.com',
              'password': 'Probe${_randomPassword()}',
              'username': 'probe$tag$stamp',
              'first_name': 'Probe',
            };

        String? responseId(http.Response r) {
          try {
            final data = jsonDecode(r.body) as Map<String, dynamic>;
            final response = data['response'] as Map<String, dynamic>?;
            return response?['id'] as String?;
          } catch (_) {
            return null;
          }
        }

        // A: __client cookie continuity (what ClerkAuthService does).
        await call('A1 GET client', 'GET', '/client');
        final a2 = await call('A2 sign_up cookie', 'POST', '/client/sign_ups',
            body: signUpBody('a'), withCookie: true);
        final aId = responseId(a2);
        // ignore: avoid_print
        print('PROBE A signUpId=$aId');
        if (aId != null) {
          await call('A3 prepare cookie', 'POST',
              '/client/sign_ups/$aId/prepare_verification',
              body: {'strategy': 'email_code'}, withCookie: true);
        }

        // B: no cookie continuity at all.
        final b1 = await call('B1 sign_up nocookie', 'POST', '/client/sign_ups',
            body: signUpBody('b'));
        final bId = responseId(b1);
        if (bId != null) {
          await call('B2 prepare nocookie', 'POST',
              '/client/sign_ups/$bId/prepare_verification',
              body: {'strategy': 'email_code'});
        }

        // C: Authorization publishable-key header, no cookie.
        clientCookie = null;
        final c1 = await call('C1 sign_up authhdr', 'POST', '/client/sign_ups',
            body: signUpBody('c'), withAuthHeader: true);
        final cId = responseId(c1);
        if (cId != null) {
          await call('C2 prepare authhdr', 'POST',
              '/client/sign_ups/$cId/prepare_verification',
              body: {'strategy': 'email_code'}, withAuthHeader: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 6)),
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
            final signUp = await clerk.signUp(
              email: address,
              password: password,
              username: 'gmail$stamp$i',
              displayName: 'Gmail E2E $i',
            );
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

  // TEMPORARY: re-print probe findings last so they land in the log tail.
  testWidgets('probe echo', (tester) async {
    // ignore: avoid_print
    print('PROBE-ECHO-BEGIN\n${_probeLines.join('\n')}\nPROBE-ECHO-END');
  });
}
