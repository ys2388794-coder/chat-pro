import 'dart:io';
import 'dart:math';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/push/one_signal_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/clerk_auth_service.dart';
import 'package:chat_pro/features/chats/chat_list_screen.dart';
import 'package:chat_pro/features/chats/chat_screen.dart';
import 'package:chat_pro/features/chats/contact_info_screen.dart';
import 'package:chat_pro/features/profile/profile_screen.dart';
import 'package:chat_pro/features/settings/settings_pages.dart';
import 'package:chat_pro/features/settings/settings_screen.dart';
import 'package:chat_pro/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Screenshot tour: signs in as a real Clerk test user and walks every
/// main page while a host-side poller captures the emulator screen with
/// `adb exec-out screencap` at each stop.
///
/// Handshake: the test writes `<name>.ready` into the app's external
/// files dir; the host poller sees it, captures the screen, writes
/// `<name>.done`; the test proceeds. If the poller is absent the test
/// fails loudly rather than touring without evidence.
///
/// Uses Clerk test identities (`<name>+clerk_test@example.com`, code
/// `424242`). Passwords are generated in-test and never logged. All
/// Supabase rows/objects created here are deleted again at the end.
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

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  final sw = Stopwatch()..start();
  while (sw.elapsed < d) {
    await tester.pump(const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

Future<bool> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final sw = Stopwatch()..start();
  while (sw.elapsed < timeout) {
    if (finder.evaluate().isNotEmpty) return true;
    await tester.pump(const Duration(milliseconds: 250));
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }
  return finder.evaluate().isNotEmpty;
}

Future<void> _require(
  WidgetTester tester,
  Finder finder,
  String what, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  if (!await _waitFor(tester, finder, timeout: timeout)) {
    throw TestFailure('Timed out waiting for: $what');
  }
}

Future<bool> _tapIf(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) return false;
  try {
    await tester.ensureVisible(finder.first);
  } catch (_) {}
  await tester.tap(finder.first, warnIfMissed: false);
  await _pumpFor(tester, const Duration(milliseconds: 800));
  return true;
}

Future<void> _tap(WidgetTester tester, Finder finder, String what) async {
  await _require(tester, finder, what);
  await _tapIf(tester, finder);
}

Future<void> _dismissOverlay(WidgetTester tester) async {
  await tester.tapAt(const Offset(16, 16));
  await _pumpFor(tester, const Duration(milliseconds: 800));
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await _pumpFor(tester, const Duration(milliseconds: 800));
}

/// Taps the first visible back arrow. Nested AppBars (the Communities hub
/// embeds its own) put more than one on screen, so pageBack's
/// exactly-one rule cannot be used there.
Future<void> _backOne(WidgetTester tester) async {
  final back = find.byTooltip('Back');
  if (back.evaluate().isNotEmpty) {
    await tester.tap(back.first, warnIfMissed: false);
  } else {
    try {
      await tester.pageBack();
    } catch (_) {}
  }
  await _pumpFor(tester, const Duration(milliseconds: 900));
}

/// Pops until the bottom dock is visible, then selects the Chats tab so
/// the tour is back on the chat list (the Profile tab also has a Settings
/// icon, so a Settings tooltip alone does not prove we are on Chats).
Future<void> _popToShell(WidgetTester tester) async {
  for (var i = 0; i < 7; i++) {
    final onShell = find.text('Calls').evaluate().isNotEmpty &&
        find.text('Chats').evaluate().isNotEmpty;
    if (onShell) break;
    await _backOne(tester);
  }
  await _tapIf(tester, find.text('Chats').last);
  await _pumpFor(tester, const Duration(milliseconds: 800));
}

Finder _fieldByLabel(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(TextField));

Future<void> _enter(
  WidgetTester tester,
  Finder field,
  String text,
  String what,
) async {
  await _require(tester, field, what);
  await tester.tap(field.first, warnIfMissed: false);
  await tester.enterText(field.first, text);
  await _pumpFor(tester, const Duration(milliseconds: 500));
}

// The Clerk dev instance is at its 100-user cap ("user_quota_exceeded"),
// so the tour reuses the two test identities an earlier run created.
const String _existingAliceEmail = 'atour1796435264948+clerk_test@example.com';
const String _existingBobEmail = 'btour1796435264948+clerk_test@example.com';

/// Signs in to an already-created Clerk test identity with the 424242
/// email code, then signs out again so the UI can sign in for the tour.
Future<ClerkUser> _signInExisting(ClerkAuthService clerk, String email) async {
  try {
    await clerk.startEmailCodeSignIn(identifier: email);
    final user = await clerk.restoreSession();
    await clerk.signOut();
    if (user == null) {
      throw TestFailure('email-code sign-in returned no session for $email');
    }
    return user;
  } on VerificationNeededException catch (v) {
    final user = await clerk.verifySignInCode(
      signInId: v.flowId,
      code: '424242',
      secondFactor: v.secondFactor,
    );
    await clerk.signOut();
    return user;
  }
}

Future<ClerkUser> _createUser(
  ClerkAuthService clerk, {
  required String email,
  required String password,
  required String username,
  required String displayName,
}) async {
  final result = await clerk.signUp(
    email: email,
    password: password,
    username: username,
    displayName: displayName,
  );
  final user = result.user ??
      await clerk.verifySignUpCode(signUpId: result.signUpId!, code: '424242');
  await clerk.signOut();
  return user;
}

/// Signs in through the real AuthScreen UI, handling the optional Clerk
/// Device Trust email-code dialog with the 424242 test code.
Future<void> _uiSignIn(
  WidgetTester tester, {
  required String email,
  String? password,
  bool useEmailCode = false,
}) async {
  // ignore: avoid_print
  print('SIGNIN-DIAG TextField=${find.byType(TextField).evaluate().length} '
      'TextFormField=${find.byType(TextFormField).evaluate().length} '
      'EmailText=${find.text('Email Address').evaluate().length} '
      'byLabelField=${_fieldByLabel('Email Address').evaluate().length}');
  // ignore: avoid_print
  print('SIGNIN-DIAG EditableText=${find.byType(EditableText).evaluate().length}');
  final labelEls = find.text('Email Address').evaluate();
  if (labelEls.isNotEmpty) {
    final chain = <String>[];
    labelEls.first.visitAncestorElements((e) {
      chain.add(e.widget.runtimeType.toString());
      return chain.length < 25;
    });
    // ignore: avoid_print
    print('SIGNIN-DIAG label ancestors: ${chain.join(' < ')}');
  }
  // The sign-in form has exactly two fields: email, then password.
  await _enter(tester, find.byType(EditableText).at(0), email, 'email field');
  if (useEmailCode) {
    // Passwordless path: no password is known for the reused identity.
    if (!await _tapIf(tester,
        find.byTooltip('Sign in with an email code (forgot password?)'))) {
      await _tap(tester, find.textContaining('email code'),
          'email code sign-in button');
    }
    // The code dialog is a plain Dialog titled "Check your email".
    await _require(tester, find.text('Check your email'), 'sign-in code dialog',
        timeout: const Duration(seconds: 30));
    await _enter(tester, find.byType(EditableText).last, '424242',
        'sign-in code field');
    await _tap(tester, find.text('Verify'), 'code dialog Verify');
  } else {
    await _enter(
        tester, find.byType(EditableText).at(1), password!, 'password field');
    await _tap(tester, find.text('Sign In'), 'Sign In button');
  }

  final codeDialog = find.text('Check your email');
  final shell = find.text('Chats');
  final sw = Stopwatch()..start();
  while (sw.elapsed < const Duration(seconds: 45)) {
    if (shell.evaluate().isNotEmpty) return; // signed in, no code needed
    if (codeDialog.evaluate().isNotEmpty) {
      // The dialog field is the last EditableText in the tree.
      final dialogField = find.byType(EditableText).last;
      await _enter(tester, dialogField, '424242', 'code dialog field');
      await _tap(tester, find.text('Verify'), 'code dialog Verify');
    }
    await tester.pump(const Duration(milliseconds: 250));
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }
  await _require(tester, shell, 'main shell after UI sign-in',
      timeout: const Duration(seconds: 20));
}

const List<String> _queueDirs = [
  '/data/local/tmp/shotqueue',
  '/sdcard/Android/data/com.example.chat_pro/files/shotqueue',
];
String? _activeQueueDir;

/// Settles the UI, asks the host poller for a screenshot, and waits for
/// confirmation. The poller (tool/screenshot_tour.sh) captures with
/// `adb exec-out screencap`, so the PNG is the real device frame.
Future<void> _shot(WidgetTester tester, String name) async {
  await _pumpFor(tester, const Duration(milliseconds: 1200));
  File? ready;
  for (final dir in _activeQueueDir == null ? _queueDirs : [_activeQueueDir!]) {
    try {
      final f = File('$dir/$name.ready');
      await f.create(recursive: true);
      await f.writeAsString('go');
      ready = f;
      _activeQueueDir = dir;
      break;
    } catch (e) {
      // ignore: avoid_print
      print('queue dir $dir not writable: $e');
    }
  }
  if (ready == null) {
    throw TestFailure('no writable screenshot queue dir');
  }
  final done = File('$_activeQueueDir/$name.done');
  final sw = Stopwatch()..start();
  while (!done.existsSync()) {
    if (sw.elapsed > const Duration(minutes: 4)) {
      throw TestFailure('screenshot handshake timeout for $name');
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  try {
    await ready.delete();
  } catch (_) {}
  // ignore: avoid_print
  print('SHOT-DONE $name');
}

/// Runs one tour stop. A failure is logged and a diagnostic frame of
/// whatever is on screen is captured; the tour then returns to the Chats
/// home and carries on, so one missing screen does not hide the rest.
Future<void> _try(
  WidgetTester tester,
  String label,
  Future<void> Function() body,
) async {
  try {
    await body();
  } catch (e) {
    // ignore: avoid_print
    print('TOUR-STEP-FAILED $label: $e');
    try {
      await _shot(tester, 'x_${label}_state');
    } catch (_) {}
    await _popToShell(tester);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => await OneSignalService.instance.initialize());

  testWidgets(
    'screenshot tour of every main page with real data',
    (tester) async {
      if (!AppConfig.isClerkConfigured || !AppConfig.isSupabaseConfigured) {
        // No backend keys in this run: nothing to capture.
        throw TestFailure('backend keys missing; tour would capture nothing');
      }
      await tester.runAsync(() async {
        final stamp = DateTime.now().millisecondsSinceEpoch;
        const emailA = _existingAliceEmail;
        const emailB = _existingBobEmail;
        final clerk = ClerkAuthService();
        final supabase = SupabaseService();
        final chat = SupabaseChatService(supabase);

        // ── Setup: sign in to the two existing test identities and
        // re-seed their Supabase profiles + conversation. The Clerk dev
        // instance is at its user cap, so nothing new is created here.
        final alice = await _signInExisting(clerk, emailA);
        final bob = await _signInExisting(clerk, emailB);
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
        final convId = await chat.ensureDirectConversation(
          myUid: alice.id,
          peerUid: bob.id,
        );
        await clerk.signOut();

        // ── Seed a real conversation: texts + a document attachment ──
        const bobMsg = 'Hey Alice, the emulator tour is live';
        const aliceMsg = 'Great, capturing every page now';
        await chat.sendMessage(
          conversationId: convId,
          senderId: bob.id,
          type: 'text',
          body: bobMsg,
          notifyPeerUid: alice.id,
          senderName: bob.displayName,
        );
        await chat.sendMessage(
          conversationId: convId,
          senderId: alice.id,
          type: 'text',
          body: aliceMsg,
          notifyPeerUid: bob.id,
          senderName: alice.displayName,
        );

        String? storageObjectPath;
        final tmpDir = await Directory.systemTemp.createTemp('chatpro_tour');
        final fileName = 'tour_doc_$stamp.txt';
        final file = File('${tmpDir.path}/$fileName');
        await file.writeAsString('Chat Pro tour attachment $stamp');
        final storage = SupabaseStorageService(supabase);
        final publicUrl = await storage.uploadFile(
          file: file,
          folder: 'attachments/${alice.id}',
          contentType: 'text/plain',
        );
        storageObjectPath =
            publicUrl.split('/${SupabaseStorageService.bucket}/').last;
        await chat.sendMessage(
          conversationId: convId,
          senderId: alice.id,
          type: 'document',
          body: fileName,
          mediaUrl: publicUrl,
          fileName: fileName,
          notifyPeerUid: bob.id,
          senderName: alice.displayName,
        );

        addTearDown(() async {
          // Best-effort cleanup of every Supabase row/object this test made.
          try {
            final client = supabase.client;
            await client
                .from('messages')
                .delete()
                .eq('conversation_id', convId);
            await client
                .from('conversation_members')
                .delete()
                .eq('conversation_id', convId);
            await client.from('conversations').delete().eq('id', convId);
            await client
                .from('contacts')
                .delete()
                .or('owner_id.eq.${alice.id},owner_id.eq.${bob.id},'
                    'peer_id.eq.${alice.id},peer_id.eq.${bob.id}');
            await client
                .from('profiles')
                .delete()
                .inFilter('id', [alice.id, bob.id]);
            if (storageObjectPath != null) {
              await client.storage
                  .from(SupabaseStorageService.bucket)
                  .remove([storageObjectPath!]);
            }
          } catch (_) {}
        });

        // ── Launch the real app ─────────────────────────────────────
        await tester.pumpWidget(const ChatProBootstrap());
        await _pumpFor(tester, const Duration(seconds: 3));

        // Onboarding (fresh install).
        if (await _waitFor(tester, find.text('Skip'),
            timeout: const Duration(seconds: 20))) {
          await _shot(tester, '01_onboarding');
          await _tap(tester, find.text('Skip'), 'onboarding Skip');
        }
        await _require(tester, find.text('Email Address'), 'auth screen',
            timeout: const Duration(seconds: 30));
        await _shot(tester, '02_auth_signin');

        // Register mode (empty form), then back to sign-in.
        await _tap(tester, find.text('New to Chat Pro? Create an Account'),
            'mode toggle to register');
        await _require(tester, find.text('Unique @username'), 'username field');
        await _shot(tester, '03_auth_signup');
        await _tap(tester, find.text('Already have an account? Sign In'),
            'mode toggle to sign-in');
        await _require(tester, find.text('Email Address'), 'back to sign-in');
        // Wait until the register-only fields are gone so we are really on
        // the sign-in form, then let the mode animation settle.
        final regGone = DateTime.now().add(const Duration(seconds: 20));
        while (find.text('Unique @username').evaluate().isNotEmpty &&
            DateTime.now().isBefore(regGone)) {
          await tester.pump(const Duration(milliseconds: 250));
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await _pumpFor(tester, const Duration(seconds: 2));

        // Real sign-in as Alice (Device Trust code dialog handled).
        try {
          await _uiSignIn(tester, email: emailA, useEmailCode: true);
        } catch (e) {
          // ignore: avoid_print
          print('SIGNIN-FAILED: $e');
          try {
            await _shot(tester, '98_signin_failure_state');
          } catch (_) {}
          rethrow;
        }

        // ── Chat list (real seeded conversation + notes tray) ───────
        final bobVisible = await _waitFor(tester, find.textContaining('Bob'),
            timeout: const Duration(seconds: 45));
        // Always capture the chat list: it is the proof frame for the dock
        // and the New Chat button.
        await _shot(tester, '04_chat_list');
        if (bobVisible) {
          await _try(tester, 'chat_search', () async {
            final listSearch = find.descendant(
              of: find.byType(ChatListScreen),
              matching: find.byType(EditableText),
            );
            await _enter(tester, listSearch, 'btour', 'chat list search');
            await _require(tester, find.text('Bob Tour'), 'search result',
                timeout: const Duration(seconds: 20));
            await _shot(tester, '05_chat_search');
            await _enter(tester, listSearch, '', 'clear chat list search');
          });
        } else {
          final texts = find
              .byType(Text)
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .where((t) => t.isNotEmpty)
              .take(60)
              .join(' | ');
          // ignore: avoid_print
          print('CHATLIST-DIAG visible texts: $texts');
          await _shot(tester, '97_chatlist_state');
        }

        // ── Communities hub: communities, groups, stories ───────────
        await _try(tester, 'communities', () async {
          await _tap(
              tester, find.byTooltip('Communities & Groups'), 'hub button');
          await _require(
              tester, find.text('Communities & Updates'), 'hub screen');
          await _shot(tester, '06_communities');
          await _tapIf(tester, find.text('Groups'));
          await _shot(tester, '07_groups');
          await _tapIf(tester, find.text('Stories'));
          await _pumpFor(tester, const Duration(seconds: 2));
          await _shot(tester, '08_stories');
          await _popToShell(tester);
        });

        // ── Thread with Bob: bubbles, composer, attach, actions ─────
        await _try(tester, 'thread', () async {
          if (bobVisible) {
            await _require(tester, find.text('Bob Tour'), 'bob in list again',
                timeout: const Duration(seconds: 30));
            await _tap(tester, find.text('Bob Tour'), 'open conversation');
          } else {
            // The seeded conversation is not in the local list yet, so reach
            // Bob the way a real user would: Find Friends, add, message.
            // The New Chat FAB sits under the glass dock on this build and
            // cannot be tapped, so reach the directory through the hub.
            await _tap(tester, find.byTooltip('Communities & Groups'),
                'hub button');
            await _require(
                tester, find.text('Communities & Updates'), 'hub screen');
            await _tapIf(tester, find.text('Groups'));
            await _pumpFor(tester, const Duration(seconds: 1));
            await _tap(tester, find.text('Find friends'), 'Find friends row');
            await _require(tester, find.text('Find Friends'), 'find friends');
            await _pumpFor(tester, const Duration(seconds: 1));
            await _shot(tester, '04b_find_friends');
            await _enter(tester, find.byType(EditableText).last,
                bob.username, 'find friends search');
            await _require(tester, find.text('Bob Tour'), 'bob in directory',
                timeout: const Duration(seconds: 30));
            await _shot(tester, '04c_find_friends_result');
            await _tap(tester, find.text('Add Friend'), 'Add Friend button');
            await _require(tester, find.text('Cancel Request'),
                'request sent state',
                timeout: const Duration(seconds: 20));
            await _tap(tester, find.text('Message'), 'Message button');
          }
          await _require(tester, find.byType(ChatScreen), 'chat screen',
              timeout: const Duration(seconds: 20));
          await _waitFor(tester, find.text(bobMsg),
              timeout: const Duration(seconds: 30));
          await _pumpFor(tester, const Duration(seconds: 2));
          await _shot(tester, '09_thread');

          final composer = find.descendant(
            of: find.byType(ChatScreen),
            matching: find.byType(EditableText),
          );
          const uiMsg = 'Just sent this from the tour';
          await _enter(tester, composer, uiMsg, 'composer draft');
          await _shot(tester, '10_composer');
          // The keyboard covers the send control, so unfocus first.
          await tester.tapAt(const Offset(200, 380));
          await _pumpFor(tester, const Duration(seconds: 1));
          await _tap(tester, find.byIcon(Icons.send_rounded), 'send button');
          await _require(tester, find.text(uiMsg), 'sent bubble',
              timeout: const Duration(seconds: 20));

          await _tap(
              tester, find.byIcon(Icons.attach_file_rounded), 'attach sheet');
          await _require(
              tester, find.text('Gallery photo'), 'attach: gallery');
          await _shot(tester, '11_attach_sheet');
          await _dismissOverlay(tester);

          await tester.longPress(find.text(uiMsg));
          await _require(
              tester, find.text('Reply'), 'message actions menu');
          await _shot(tester, '12_message_actions');
          await _dismissOverlay(tester);

          // Star the message so the starred sheet has real content later.
          await tester.longPress(find.text(uiMsg));
          if (await _tapIf(tester, find.text('Star'))) {
            await _pumpFor(tester, const Duration(seconds: 1));
          }

          // ── Contact info (tap the thread title) ───────────────────
          final appbarTitle = find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Bob Tour'),
          );
          if (appbarTitle.evaluate().isNotEmpty) {
            await tester.tap(appbarTitle.first, warnIfMissed: false);
            await _pumpFor(tester, const Duration(seconds: 2));
            if (await _waitFor(tester, find.byType(ContactInfoScreen),
                timeout: const Duration(seconds: 15))) {
              await _shot(tester, '13_contact_info');
              await _backOne(tester);
            } else {
              // ignore: avoid_print
              print('TOUR-NOTE contact info did not open from title tap');
            }
          }
          await _popToShell(tester); // back to the Chats shell
        });

        if (!bobVisible) {
          await _try(tester, 'chat_list_after', () async {
            await _pumpFor(tester, const Duration(seconds: 2));
            await _shot(tester, '04d_chat_list_after');
          });
        }

        // ── Calls tab ───────────────────────────────────────────────
        await _try(tester, 'calls', () async {
          await _tap(tester, find.text('Calls'), 'Calls tab');
          await _require(tester, find.text('Recent'), 'calls screen');
          await _shot(tester, '14_calls');
        });

        // ── Instants tab ────────────────────────────────────────────
        await _try(tester, 'instants', () async {
          await _tap(tester, find.text('Instants'), 'Instants tab');
          await _require(
              tester, find.text('Instants Feed'), 'instants screen');
          await _shot(tester, '15_instants');
        });

        // ── Profile tab ─────────────────────────────────────────────
        await _try(tester, 'profile', () async {
          await _tap(tester, find.text('Profile'), 'Profile tab');
          await _require(tester, find.text('My Profile'), 'profile screen');
          await _pumpFor(tester, const Duration(seconds: 2));
          await _shot(tester, '16_profile');
        });

        // ── Settings + notifications page ───────────────────────────
        await _try(tester, 'settings', () async {
          await _tap(tester, find.text('Chats'), 'Chats tab (settings)');
          await _tap(tester, find.byTooltip('Settings'), 'settings button');
          await _require(
              tester, find.byType(SettingsScreen), 'settings screen');
          await _shot(tester, '17_settings');

          final settingsScrollable = find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          );
          final notifRow = find.text('Notifications');
          await tester.scrollUntilVisible(
            notifRow,
            120,
            scrollable: settingsScrollable,
            maxScrolls: 40,
          );
          await _tap(tester, notifRow, 'notifications row');
          await _require(tester, find.byType(SettingsNotificationsPage),
              'notifications settings page');
          await _shot(tester, '18_settings_notifications');
          await _popToShell(tester); // out of settings to the shell
        });

        // ── Starred messages sheet (real starred message) ───────────
        await _try(tester, 'starred', () async {
          await _tap(tester, find.byTooltip('Starred Messages'),
              'starred sheet open');
          await _require(
              tester, find.text('Starred Messages'), 'starred sheet');
          await _shot(tester, '19_starred_messages');
          await _dismissOverlay(tester);
        });

        // ignore: avoid_print
        print('TOUR-COMPLETE');
      });
    },
    timeout: const Timeout(Duration(minutes: 25)),
  );
}
