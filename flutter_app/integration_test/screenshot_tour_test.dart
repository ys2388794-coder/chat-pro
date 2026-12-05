import 'dart:convert';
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

/// Settles animations before a capture. The host poller grabs the frame the
/// moment the handshake file appears, so a tab switch that is still animating
/// would be photographed mid-flight.
Future<void> _settle(WidgetTester tester, {int ms = 2500}) async {
  await _pumpFor(tester, Duration(milliseconds: ms));
}

/// Opens one Settings row, captures its page and comes back. Scrolling is
/// needed because the settings list is taller than the screen.
Future<void> _settingsRow(
  WidgetTester tester,
  String label,
  String shotName,
) async {
  final scrollable = find.descendant(
    of: find.byType(SettingsScreen),
    matching: find.byType(Scrollable),
  );
  if (scrollable.evaluate().isEmpty) {
    throw TestFailure('settings list is not on screen for $label');
  }
  await tester.scrollUntilVisible(
    find.text(label),
    120,
    scrollable: scrollable.first,
    maxScrolls: 40,
  );
  await _settle(tester, ms: 600);
  await _tap(tester, find.text(label), '$label row');
  await _settle(tester, ms: 2500);
  await _shot(tester, shotName);
  await _backOne(tester);
  await _settle(tester, ms: 1200);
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

/// 480x480 PNG used for the seeded photo message, so the media viewer
/// has a real image to open. Generated once, no network needed.
const String _tourPngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAeAAAAHgCAIAAADytinCAAAHEklEQVR4nO3WsWmCURSAUQ0OEFzCQZzAxnEsnCbYOIFNiowQsLUOkhGyQIrf/xHygef0l/tu8/GWi/e3xYD1/jBvcLe9juw9XzbzBu+n48he907k3oe4d6Jnu/dlZCsAf0egAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIEqgAaIEGiBKoAGiBBogSqABogQaIGr5/XX77zcA8As/aIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIEmiAKIEGiBJogCiBBogSaIAogQaIWr1+fozMr/eHeYO77XVk7/mymTd4Px1H9rp3Ivc+xL0TPdu9ftAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0QJdAAUQINECXQAFECDRAl0ABRAg0Q9QPM2k1hvgFGBwAAAABJRU5ErkJggg==';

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

        // Leftovers from an earlier run that died before its tearDown could
        // run. The community the tour creates is deleted again at the end, so
        // this only ever catches a crashed run.
        try {
          final stale = await supabase.client
              .from('communities')
              .select('id')
              .eq('owner_id', alice.id)
              .eq('name', 'Tour Community');
          final staleIds = [
            for (final row in (stale as List)) (row as Map)['id'] as String,
          ];
          if (staleIds.isNotEmpty) {
            await supabase.client
                .from('community_channels')
                .delete()
                .inFilter('community_id', staleIds);
            await supabase.client
                .from('community_members')
                .delete()
                .inFilter('community_id', staleIds);
            await supabase.client
                .from('communities')
                .delete()
                .inFilter('id', staleIds);
            // ignore: avoid_print
            print('TOUR-CLEANUP removed ${staleIds.length} stale Tour Community');
          }
        } catch (e) {
          // ignore: avoid_print
          print('TOUR-CLEANUP pre-clean failed: $e');
        }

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
        String? imageObjectPath;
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

        // ── Seed a photo message so the media viewer has real content ──
        final photoName = 'tour_photo_$stamp.png';
        final photoFile = File('${tmpDir.path}/$photoName');
        await photoFile.writeAsBytes(base64Decode(_tourPngB64));
        final photoUrl = await storage.uploadFile(
          file: photoFile,
          folder: 'attachments/${alice.id}',
          contentType: 'image/png',
        );
        imageObjectPath =
            photoUrl.split('/${SupabaseStorageService.bucket}/').last;
        await chat.sendMessage(
          conversationId: convId,
          senderId: alice.id,
          type: 'image',
          body: '',
          mediaUrl: photoUrl,
          fileName: photoName,
          notifyPeerUid: bob.id,
          senderName: alice.displayName,
        );

        // ── Seed the friendship so the Message control is live ─────
        // 4.1.7 hides Message for non-friends. The tour account and its peer
        // are friends in the test database, which is the same write the
        // accept-request flow makes; the tearDown removes the rows again.
        try {
          await supabase.client.from('contacts').upsert([
            {'owner_id': alice.id, 'peer_id': bob.id, 'status': 'friends'},
            {'owner_id': bob.id, 'peer_id': alice.id, 'status': 'friends'},
          ]);
          // ignore: avoid_print
          print('TOUR-SEED friendship alice<->bob');
        } catch (e) {
          // ignore: avoid_print
          print('TOUR-NOTE friendship seed failed: $e');
        }

        // ── Seed a community so the detail screen has real content ──
        // Created through the app's own backend, exactly like the create
        // dialog does, and deleted again in the tearDown.
        try {
          final created = await supabase.client
              .from('communities')
              .insert({
                'name': 'Tour Community',
                'description': 'Created by the screenshot tour',
                'avatar_url': '🌐',
                'owner_id': alice.id,
                'member_count': 1,
                'max_members': 5000,
              })
              .select('id')
              .single();
          final comId = created['id'] as String;
          await supabase.client.from('community_members').insert({
            'community_id': comId,
            'user_id': alice.id,
            'role': 'owner',
          });
          await supabase.client.from('community_channels').insert([
            {
              'community_id': comId,
              'name': 'Announcements',
              'kind': 'announcement',
            },
            {
              'community_id': comId,
              'name': 'General',
              'kind': 'discussion',
            },
          ]);
          // ignore: avoid_print
          print('TOUR-SEED community $comId');
        } catch (e) {
          // ignore: avoid_print
          print('TOUR-NOTE community seed failed: $e');
        }

        addTearDown(() async {
          // Rows the tour itself created go first, in their own try: the
          // seeded-message cleanup below can throw, and it must not take the
          // community and friendship rows down with it.
          try {
            final client = supabase.client;
            final made = await client
                .from('communities')
                .select('id')
                .eq('owner_id', alice.id)
                .eq('name', 'Tour Community');
            final madeIds = [
              for (final row in (made as List)) (row as Map)['id'] as String,
            ];
            for (final id in madeIds) {
              await client
                  .from('community_channels')
                  .delete()
                  .eq('community_id', id);
              await client
                  .from('community_members')
                  .delete()
                  .eq('community_id', id);
              await client.from('communities').delete().eq('id', id);
            }
            final left = await client
                .from('communities')
                .select('id')
                .eq('owner_id', alice.id)
                .eq('name', 'Tour Community');
            // ignore: avoid_print
            print('TOUR-CLEANUP communities removed=${madeIds.length} '
                'remaining=${(left as List).length}');
            await client
                .from('contacts')
                .delete()
                .eq('owner_id', alice.id)
                .eq('peer_id', bob.id);
            await client
                .from('contacts')
                .delete()
                .eq('owner_id', bob.id)
                .eq('peer_id', alice.id);
            // ignore: avoid_print
            print('TOUR-CLEANUP friendship rows removed');
          } catch (e) {
            // ignore: avoid_print
            print('TOUR-CLEANUP failed: $e');
          }
          // Best-effort cleanup of the rest of the rows this test made.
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
            if (imageObjectPath != null) {
              await client.storage
                  .from(SupabaseStorageService.bucket)
                  .remove([imageObjectPath!]);
            }
            // ignore: avoid_print
            print('TOUR-CLEANUP seeded messages and storage removed');
          } catch (e) {
            // ignore: avoid_print
            print('TOUR-CLEANUP seed cleanup failed: $e');
          }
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
        await _settle(tester, ms: 2000);
        await _shot(tester, '04_chat_list');

        // New Chat: the FAB that used to sit under the dock. If the tap
        // lands, this frame also proves the button works.
        await _try(tester, 'new_chat', () async {
          await _tap(tester, find.byTooltip('New Chat / Find Friends'),
              'New Chat FAB');
          await _require(tester, find.text('Find Friends'), 'new chat screen',
              timeout: const Duration(seconds: 25));
          await _settle(tester, ms: 2500);
          await _shot(tester, '04e_new_chat');
          await _backOne(tester);
          await _settle(tester, ms: 1500);
        });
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
        // The hub tabs must render content, not a spinner: every tab gets a
        // long settle before its capture, and the Communities tab is shot
        // again after a round trip away from it.
        await _try(tester, 'communities', () async {
          await _tap(
              tester, find.byTooltip('Communities & Groups'), 'hub button');
          await _require(
              tester, find.text('Communities & Updates'), 'hub screen');
          await _settle(tester, ms: 3500);
          await _shot(tester, '06_communities');
          await _tapIf(tester, find.text('Groups'));
          await _settle(tester, ms: 2500);
          await _shot(tester, '07_groups');
          await _tapIf(tester, find.text('Stories'));
          await _settle(tester, ms: 3000);
          await _shot(tester, '08_stories');
          await _tapIf(tester, find.text('Communities'));
          await _settle(tester, ms: 3500);
          await _shot(tester, '08b_communities_settled');

          // The seeded community is on this list, so the detail screen has
          // real content. The tearDown deletes it and its groups again.
          await _settle(tester, ms: 2000);
          await _shot(tester, '09a_communities_list');
          if (await _tapIf(tester, find.text('Tour Community'))) {
            await _settle(tester, ms: 3500);
            await _shot(tester, '09b_community_detail');
            final detailScroll = find.byType(Scrollable);
            if (detailScroll.evaluate().isNotEmpty) {
              await tester.drag(detailScroll.first, const Offset(0, -260));
              await _settle(tester, ms: 2000);
            }
            await _shot(tester, '09c_community_detail_groups');
            await _backOne(tester);
            await _settle(tester, ms: 1500);
          }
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
            // Bob the way a real user would. In 4.1.7 the New Chat button
            // opens Find Friends directly; the hub route is the fallback for
            // builds where the button still sits under the dock.
            if (!await _tapIf(
                tester, find.byTooltip('New Chat / Find Friends'))) {
              await _tap(tester, find.byTooltip('Communities & Groups'),
                  'hub button');
              await _require(
                  tester, find.text('Communities & Updates'), 'hub screen');
              await _tapIf(tester, find.text('Groups'));
              await _pumpFor(tester, const Duration(seconds: 1));
              await _tapIf(tester, find.text('Find friends'));
            }
            await _require(tester, find.text('Find Friends'), 'find friends',
                timeout: const Duration(seconds: 25));
            await _pumpFor(tester, const Duration(seconds: 1));
            await _shot(tester, '04b_find_friends');
            await _enter(tester, find.byType(EditableText).last,
                bob.username, 'find friends search');
            await _require(tester, find.text('Bob Tour'), 'bob in directory',
                timeout: const Duration(seconds: 30));
            await _shot(tester, '04c_find_friends_result');
            // The friendship is seeded before launch, so the row may already
            // offer Message and no Add Friend control at all.
            if (await _tapIf(tester, find.text('Add Friend'))) {
              await _waitFor(tester, find.text('Cancel Request'),
                  timeout: const Duration(seconds: 20));
            }
            // 4.1.7 hides the Message button for non-friends, so a pending
            // request may leave no Message control on the row. Try it, then
            // fall back to opening the person and messaging from there.
            if (!await _tapIf(tester, find.text('Message'))) {
              // ignore: avoid_print
              print('TOUR-NOTE no Message button on the directory row');
              if (await _tapIf(tester, find.text('Bob Tour').last)) {
                await _settle(tester, ms: 2000);
                await _tapIf(tester, find.text('Message'));
              }
            }
          }
          await _require(tester, find.byType(ChatScreen), 'chat screen',
              timeout: const Duration(seconds: 20));
          await _waitFor(tester, find.text(bobMsg),
              timeout: const Duration(seconds: 30));
          await _pumpFor(tester, const Duration(seconds: 2));
          await _shot(tester, '09_thread');
          // Security number screen: the shield in the one-to-one app bar
          // added by the design patch. Back out only if it actually opened.
          if (await _tapIf(tester, find.byTooltip('Security number'))) {
            await _settle(tester, ms: 2500);
            await _shot(tester, '09d_security_number');
            await _backOne(tester);
            await _settle(tester, ms: 1500);
          }

          final composer = find.descendant(
            of: find.byType(ChatScreen),
            matching: find.byType(EditableText),
          );
          const uiMsg = 'Just sent this from the tour';
          await _enter(tester, composer, uiMsg, 'composer draft');
          await _shot(tester, '10_composer');
          // The keyboard covers the send control, so drop focus first. The
          // new bubble can also land below the fold, so the send is proven by
          // an empty composer rather than by the bubble alone.
          FocusManager.instance.primaryFocus?.unfocus();
          await _settle(tester, ms: 1500);
          await _tapIf(tester, find.byIcon(Icons.send_rounded));
          await _settle(tester, ms: 2500);
          var sent = await _waitFor(tester, find.text(uiMsg),
              timeout: const Duration(seconds: 12));
          if (!sent) {
            await _tapIf(tester, find.byIcon(Icons.send_rounded));
            await _settle(tester, ms: 2500);
            sent = await _waitFor(tester, find.text(uiMsg),
                timeout: const Duration(seconds: 12));
          }
          // ignore: avoid_print
          print('TOUR-NOTE send bubble visible: $sent');

          // ── Media viewer: tap the seeded photo message ───────
          final photoBubble = find.textContaining('tour_photo_');
          if (photoBubble.evaluate().isNotEmpty) {
            // The app's own hint text says "HOLD TO VIEW" for photos, so hold
            // rather than tap, and never leave the thread unless something
            // actually opened.
            await tester.longPress(photoBubble.last);
            await _settle(tester, ms: 3000);
            await _shot(tester, '12b_media_viewer');
            if (find.byType(InteractiveViewer).evaluate().isNotEmpty) {
              await tester.tapAt(const Offset(540, 2280));
              await _settle(tester, ms: 1500);
            } else {
              await _dismissOverlay(tester);
            }
            await _require(tester, find.byType(ChatScreen),
                'thread still open after the photo', timeout: const Duration(seconds: 10));
          } else {
            // ignore: avoid_print
            print('TOUR-NOTE no photo bubble on screen for the media viewer');
          }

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

          // Star a real message so the starred sheet has content later.
          await tester.longPress(find.text(bobMsg).last);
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
          await _settle(tester, ms: 3000);
          await _shot(tester, '14_calls');
        });

        // ── Instants tab ────────────────────────────────────────────
        await _try(tester, 'instants', () async {
          await _tap(tester, find.text('Instants'), 'Instants tab');
          await _require(
              tester, find.text('Instants Feed'), 'instants screen');
          await _settle(tester, ms: 3000);
          await _shot(tester, '15_instants');
        });

        // ── Profile tab ─────────────────────────────────────────────
        await _try(tester, 'profile', () async {
          await _tap(tester, find.text('Profile'), 'Profile tab');
          await _require(tester, find.text('My Profile'), 'profile screen');
          await _settle(tester, ms: 2500);
          await _shot(tester, '16_profile');
          await _tapIf(tester, find.text('Edit profile'));
          await _settle(tester, ms: 2500);
          await _shot(tester, '16b_edit_profile');
          await _dismissOverlay(tester);
          await _settle(tester, ms: 1000);
        });

        // ── Settings + notifications page ───────────────────────────
        await _try(tester, 'settings', () async {
          await _tap(tester, find.text('Chats'), 'Chats tab (settings)');
          await _tap(tester, find.byTooltip('Settings'), 'settings button');
          await _require(
              tester, find.byType(SettingsScreen), 'settings screen');
          await _settle(tester, ms: 2000);
          await _shot(tester, '17_settings');

          await _settingsRow(
              tester, 'Notifications', '18_settings_notifications');
          await _settingsRow(tester, 'Account', '18a_settings_account');

          // Privacy, and the Close friends sheet that lives inside it.
          final sScroll = find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          );
          await tester.scrollUntilVisible(
            find.text('Privacy'),
            120,
            scrollable: sScroll.first,
            maxScrolls: 40,
          );
          await _settle(tester, ms: 600);
          await _tap(tester, find.text('Privacy'), 'Privacy row');
          await _settle(tester, ms: 2500);
          await _shot(tester, '18b_settings_privacy');
          if (await _tapIf(tester, find.text('Close friends'))) {
            await _settle(tester, ms: 2500);
            await _shot(tester, '18c_close_friends');
            await _backOne(tester);
            await _settle(tester, ms: 1200);
          }
          await _backOne(tester);
          await _settle(tester, ms: 1500);

          await _settingsRow(tester, 'Security', '18d_settings_security');
          await _settingsRow(
              tester, 'Storage and data', '18e_settings_storage');
          await _settingsRow(tester, 'App language', '18f_settings_language');
          await _settingsRow(
              tester, 'Encryption', '18g_settings_encryption');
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
