import 'dart:io';
import 'dart:math';

import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/push/one_signal_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/clerk_auth_service.dart';
import 'package:chat_pro/features/chats/chat_list_screen.dart';
import 'package:chat_pro/features/chats/chat_screen.dart';
import 'package:chat_pro/features/chats/find_friends_screen.dart';
import 'package:chat_pro/features/profile/profile_screen.dart';
import 'package:chat_pro/features/settings/settings_screen.dart';
import 'package:chat_pro/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Full on-device UI traversal + two-user end-to-end chat verification.
///
/// Drives the REAL app (ChatProBootstrap) on the emulator: onboarding,
/// auth screen (errors, mode toggle, device-trust code dialog), the
/// 4-tab shell, chat list (filters, search, archived, long-press menus,
/// starred sheet, account switcher, communities hub), find-friends,
/// the chat screen (send, emoji, attach sheet, message actions), an
/// attachment uploaded to Supabase Storage and received by the second
/// user, settings (dialogs, switches, theme/language), profile, and a
/// second UI sign-in as the recipient who reads and replies.
///
/// Uses Clerk test identities (`<name>+clerk_test@example.com`, code
/// `424242`). Passwords are generated in-test and never logged. All
/// Supabase rows/objects created here are deleted again at the end.
/// Google sign-in is NOT completed (per instructions): at the very end
/// we only verify the exact Account Portal URL and tap the button so
/// the browser opens, then the test ends.
///
/// When backend keys are absent the test exits early (counts as passed).
/// Long random password, generated fresh per run and never logged.
/// 24 chars with at least one lower/upper/digit/symbol so it always
/// clears Clerk's minimum length and is never a breached password.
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
  // The 424242 test code only works for +clerk_test addresses; prove
  // the exact address being verified carries it (never log passwords).
  // ignore: avoid_print
  print('CLERK-DIAG verify sign-up email=$email '
      'containsPlusClerkTest=${email.contains('+clerk_test')}');
  final user = result.user ??
      await clerk.verifySignUpCode(signUpId: result.signUpId!, code: '424242');
  // Fresh Clerk client for the next flow (mirrors app account switching).
  await clerk.signOut();
  return user;
}

/// Signs in through the real AuthScreen UI. Handles the optional
/// Clerk Device Trust email-code dialog ("Check your email") — on a
/// device Clerk already trusts, sign-in completes without it.
Future<void> _uiSignIn(
  WidgetTester tester, {
  required String email,
  required String password,
  bool cancelCodeDialogOnce = false,
}) async {
  await _enter(tester, _fieldByLabel('Email Address'), email, 'email field');
  await _enter(tester, _fieldByLabel('Password'), password, 'password field');
  await _tap(tester, find.text('Sign In'), 'Sign In button');

  final codeDialog = find.text('Check your email');
  final shell = find.text('Chats');
  var handledCancel = false;
  final sw = Stopwatch()..start();
  while (sw.elapsed < const Duration(seconds: 45)) {
    if (shell.evaluate().isNotEmpty) return; // signed in, no code needed
    if (codeDialog.evaluate().isNotEmpty) {
      if (cancelCodeDialogOnce && !handledCancel) {
        handledCancel = true;
        await _tap(tester, find.text('Cancel'), 'code dialog Cancel');
        // Notice explains the cancellation; sign in again for real.
        await _waitFor(tester, find.textContaining('cancelled'),
            timeout: const Duration(seconds: 10));
        await _tap(tester, find.text('Sign In'), 'Sign In (retry)');
        continue;
      }
      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await _enter(tester, dialogField, '424242', 'code dialog field');
      await _tap(tester, find.text('Verify'), 'code dialog Verify');
    }
    await tester.pump(const Duration(milliseconds: 250));
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }
  await _require(tester, shell, 'main shell after UI sign-in',
      timeout: const Duration(seconds: 20));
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
    'full UI traversal, two-user chat, attachment, settings, profile',
    (tester) async {
      if (!AppConfig.isClerkConfigured || !AppConfig.isSupabaseConfigured) {
        return; // No backend keys in this run: nothing to verify against.
      }

      final stamp = DateTime.now().millisecondsSinceEpoch;
      final password = _randomPassword();
      final emailA = 'aliceui$stamp+clerk_test@example.com';
      final emailB = 'bobui$stamp+clerk_test@example.com';
      final clerk = ClerkAuthService();
      final supabase = SupabaseService();
      final chat = SupabaseChatService(supabase);

      // ── Setup: two real Clerk test users + Supabase profiles ──────
      final alice = await _createUser(
        clerk,
        email: emailA,
        password: password,
        username: 'aliceui$stamp',
        displayName: 'Alice E2E',
      );
      final bob = await _createUser(
        clerk,
        email: emailB,
        password: password,
        username: 'bobui$stamp',
        displayName: 'Bob E2E',
      );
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

      String? storageObjectPath;
      addTearDown(() async {
        // Best-effort cleanup of every Supabase row/object this test made.
        try {
          final client = supabase.client;
          await client.from('messages').delete().eq('conversation_id', convId);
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

      // ── Launch the real app ────────────────────────────────────────
      await tester.pumpWidget(const ChatProBootstrap());
      await _pumpFor(tester, const Duration(seconds: 3));

      // Onboarding (fresh install): Skip through it.
      if (await _waitFor(tester, find.text('Skip'),
          timeout: const Duration(seconds: 20))) {
        await _tap(tester, find.text('Skip'), 'onboarding Skip');
      }
      await _require(tester, find.text('Email Address'), 'auth screen',
          timeout: const Duration(seconds: 30));

      // ── Auth screen chrome ─────────────────────────────────────────
      // Mode toggle to Register (extra fields + password rule hint), back.
      await _tap(tester, find.text('New to Chat Pro? Create an Account'),
          'mode toggle to register');
      await _require(tester, find.text('Unique @username'), 'username field');
      await _require(tester, find.text('Display Name'), 'display name field');
      await _require(
          tester, find.textContaining('at least 8 characters'), 'password hint');
      await _tap(tester, find.text('Already have an account? Sign In'),
          'mode toggle to sign-in');
      await _require(tester, find.text('Email Address'), 'back to sign-in');

      // Password visibility toggle (suffix icon of the password field).
      await _tapIf(
        tester,
        find.descendant(
          of: _fieldByLabel('Password'),
          matching: find.byType(IconButton),
        ),
      );

      // Email-code sign-in with no email typed: polite notice, no crash.
      await _tap(tester, find.textContaining('email code (forgot password?)'),
          'email-code sign-in button');
      await _waitFor(tester, find.textContaining('Enter your email'),
          timeout: const Duration(seconds: 10));

      // Wrong password → friendly error, still on the auth screen.
      await _enter(tester, _fieldByLabel('Email Address'), emailA, 'email');
      await _enter(
          tester, _fieldByLabel('Password'), 'WrongPass1!', 'password');
      await _tap(tester, find.text('Sign In'), 'Sign In (wrong password)');
      await _require(
        tester,
        find.textContaining('Incorrect email or password'),
        'friendly wrong-password error',
        timeout: const Duration(seconds: 30),
      );

      // Real sign-in (Device Trust code dialog handled, Cancel tried once).
      await _enter(tester, _fieldByLabel('Password'), password, 'password');
      await _uiSignIn(tester,
          email: emailA, password: password, cancelCodeDialogOnce: true);

      // ── Main shell: all four tabs ──────────────────────────────────
      await _tap(tester, find.text('Instants'), 'Instants tab');
      await _require(tester, find.text('Instants Feed'), 'instants screen');
      await _tap(tester, find.text('Calls'), 'Calls tab');
      await _require(tester, find.text('Recent'), 'calls screen');
      // Calls quick actions: contact picker sheet, schedule dialog, keypad.
      await _tapIf(tester, find.text('Call'));
      if (await _waitFor(tester, find.text('Choose a contact'),
          timeout: const Duration(seconds: 10))) {
        await _dismissOverlay(tester);
      }
      await _tapIf(tester, find.text('Schedule'));
      if (await _waitFor(tester, find.text('Schedule Call'),
          timeout: const Duration(seconds: 10))) {
        await _tapIf(tester, find.text('Cancel'));
        await _dismissOverlay(tester);
      }
      await _tapIf(tester, find.text('Keypad'));
      await _pumpFor(tester, const Duration(seconds: 1));
      await _dismissOverlay(tester);
      await _tapIf(tester, find.text('Favorites')); // snackbar only
      await _tap(tester, find.text('Profile'), 'Profile tab');
      await _require(tester, find.text('My Profile'), 'profile screen');
      await _tap(tester, find.text('Chats'), 'Chats tab');

      // ── Chat list chrome ───────────────────────────────────────────
      // Gemini assistant entry → screen → back.
      await _tap(tester, find.textContaining('Ask Gemini'), 'Gemini entry');
      await _pumpFor(tester, const Duration(seconds: 2));
      await _back(tester);

      // Account switcher sheet → dismiss.
      await _tap(tester, find.text('Chat Pro'), 'account header');
      await _require(tester, find.text('Sign Out Active Account'),
          'account switcher sheet');
      await _dismissOverlay(tester);

      // Communities hub: all three tabs + create dialogs (cancelled).
      await _tap(tester, find.byTooltip('Communities & Groups'), 'hub button');
      await _require(
          tester, find.text('Communities & Updates'), 'hub screen');
      await _tapIf(tester, find.byTooltip('Create Community'));
      if (await _waitFor(tester, find.textContaining('Create Mega-Community'),
          timeout: const Duration(seconds: 8))) {
        await _tapIf(tester, find.text('Cancel'));
      }
      await _tap(tester, find.text('Groups'), 'hub Groups tab');
      await _tapIf(tester, find.byTooltip('Create Group'));
      if (await _waitFor(tester, find.textContaining('Create Group (Max'),
          timeout: const Duration(seconds: 8))) {
        await _tapIf(tester, find.text('Cancel'));
      }
      await _tap(tester, find.text('Stories'), 'hub Stories tab');
      await _pumpFor(tester, const Duration(seconds: 2));
      await _back(tester);

      // Camera shortcut → StoriesScreen → back.
      await _tap(tester, find.byTooltip('Camera'), 'camera shortcut');
      await _pumpFor(tester, const Duration(seconds: 2));
      await _back(tester);

      // Starred messages sheet (may be empty for now) → dismiss.
      await _tap(
          tester, find.byTooltip('Starred Messages'), 'starred sheet open');
      await _require(tester, find.text('Starred Messages'), 'starred sheet');
      await _dismissOverlay(tester);

      // Locked chats vault: PIN dialog (cancel) or vault view (hide again).
      await _tap(tester, find.byTooltip('Locked Chats Vault'), 'vault button');
      if (await _waitFor(tester, find.text('Locked Chat'),
          timeout: const Duration(seconds: 8))) {
        await _tapIf(tester, find.text('Cancel'));
      } else {
        await _tapIf(tester, find.byTooltip('Hide Locked Chats'));
      }

      // Filter chips.
      for (final chip in ['Unread', 'Favorites', 'Groups', 'All']) {
        await _tap(tester, find.text(chip), 'filter chip $chip');
      }
      // Archived view toggle (row) on and off.
      if (await _tapIf(tester, find.textContaining('Archived'))) {
        await _pumpFor(tester, const Duration(seconds: 1));
        await _tapIf(tester, find.textContaining('Archived'));
      }

      // ── Find friends via FAB: add friend, then message ─────────────
      await _tap(tester, find.byTooltip('New Chat / Find Friends'), 'FAB');
      await _require(tester, find.text('Find Friends'), 'find friends');
      final ffSearch = find.descendant(
        of: find.byType(FindFriendsScreen),
        matching: find.byType(TextField),
      );
      await _enter(tester, ffSearch, 'bobui$stamp', 'find friends search');
      await _require(tester, find.text('Bob E2E'), 'bob in directory',
          timeout: const Duration(seconds: 30));
      await _tap(tester, find.text('Add Friend'), 'Add Friend button');
      await _require(tester, find.text('Cancel Request'), 'request sent state',
          timeout: const Duration(seconds: 20));
      await _tap(tester, find.text('Message'), 'Message button');

      // ── Chat screen with Bob ───────────────────────────────────────
      await _require(tester, find.text('Bob E2E'), 'chat screen title',
          timeout: const Duration(seconds: 20));
      final composer = find.descendant(
        of: find.byType(ChatScreen),
        matching: find.byType(TextField),
      );
      final helloMsg = 'ui hello $stamp';
      await _enter(tester, composer, helloMsg, 'composer');
      await _tap(tester, find.byIcon(Icons.send_rounded), 'send button');
      await _require(tester, find.text(helloMsg), 'sent bubble',
          timeout: const Duration(seconds: 20));

      // Emoji picker: insert + send.
      await _tapIf(tester, find.byIcon(Icons.emoji_emotions_outlined));
      if (await _waitFor(tester, find.text('😀'),
          timeout: const Duration(seconds: 8))) {
        await _tap(tester, find.text('😀'), 'emoji pick');
        await _tap(tester, find.byIcon(Icons.send_rounded), 'send emoji');
        await _require(tester, find.textContaining('😀'), 'emoji bubble',
            timeout: const Duration(seconds: 20));
      }

      // Attach sheet: all four options visible, then dismiss (the system
      // pickers themselves are OS UI and are covered at service level
      // below with a real upload).
      await _tap(tester, find.byIcon(Icons.attach_file_rounded), 'attach');
      await _require(tester, find.text('Gallery photo'), 'attach: gallery');
      await _require(tester, find.text('Take a photo'), 'attach: camera');
      await _require(tester, find.text('Document / file'), 'attach: document');
      await _require(tester, find.text('Share location'), 'attach: location');
      await _dismissOverlay(tester);

      // Mic/video-note toggle button (no recording without long-press).
      await _tapIf(tester, find.byIcon(Icons.mic_rounded));
      await _tapIf(tester, find.byIcon(Icons.videocam_rounded));

      // In-chat search button → explanatory snackbar.
      await _tap(tester, find.byTooltip('Search'), 'in-chat search');
      await _waitFor(tester, find.textContaining('Use search from the chat'),
          timeout: const Duration(seconds: 8));

      // Message actions: Reply (then send the reply), Star, Delete.
      await tester.longPress(find.text(helloMsg));
      await _require(tester, find.text('Reply'), 'message actions: reply');
      await _tap(tester, find.text('Reply'), 'reply action');
      final replyMsg = 'reply to hello $stamp';
      await _enter(tester, composer, replyMsg, 'composer (reply)');
      await _tap(tester, find.byIcon(Icons.send_rounded), 'send reply');
      await _require(tester, find.text(replyMsg), 'reply bubble',
          timeout: const Duration(seconds: 20));

      await tester.longPress(find.text(helloMsg));
      await _tap(tester, find.text('Star'), 'star action');
      await _pumpFor(tester, const Duration(seconds: 1));

      final trashMsg = 'delete me $stamp';
      await _enter(tester, composer, trashMsg, 'composer (trash)');
      await _tap(tester, find.byIcon(Icons.send_rounded), 'send trash');
      await _require(tester, find.text(trashMsg), 'trash bubble',
          timeout: const Duration(seconds: 20));
      await tester.longPress(find.text(trashMsg));
      await _tap(tester, find.text('Delete'), 'delete action');
      await _pumpFor(tester, const Duration(seconds: 1));
      if (find.text(trashMsg).evaluate().isNotEmpty) {
        throw TestFailure('deleted message still visible');
      }

      // ── Attachment: real file → Supabase Storage → chat ────────────
      final tmpDir = await Directory.systemTemp.createTemp('chatpro_e2e');
      final fileName = 'e2e_doc_$stamp.txt';
      final file = File('${tmpDir.path}/$fileName');
      await file.writeAsString('Chat Pro E2E attachment $stamp');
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
      // The stored object is actually downloadable.
      final http = HttpClient();
      final resp = await (await http.getUrl(Uri.parse(publicUrl))).close();
      await resp.drain<void>();
      if (resp.statusCode != 200) {
        throw TestFailure('attachment download HTTP ${resp.statusCode}');
      }
      http.close();
      // Bubble renders in the open chat (realtime) or after reopening it.
      if (!await _waitFor(tester, find.textContaining(fileName),
          timeout: const Duration(seconds: 20))) {
        await _back(tester);
        await _tap(tester, find.text('Bob E2E'), 'reopen chat');
        await _require(tester, find.textContaining(fileName),
            'attachment bubble after reopen',
            timeout: const Duration(seconds: 30));
      }

      // Bob receives Alice's messages at the data layer too.
      final bobSees = await chat
          .watchMessages(convId)
          .firstWhere((row) =>
              row['sender_id'] == alice.id &&
              (row['body'] == helloMsg || row['file_name'] == fileName))
          .timeout(const Duration(seconds: 25));
      if (bobSees['conversation_id'] != convId) {
        throw TestFailure('recipient stream returned wrong conversation');
      }

      // ── Back to the list: conversation actions ─────────────────────
      await _back(tester);
      await _require(tester, find.text('Bob E2E'), 'conversation in list',
          timeout: const Duration(seconds: 30));
      // Starred sheet now contains the starred message.
      await _tap(
          tester, find.byTooltip('Starred Messages'), 'starred sheet (2)');
      await _require(tester, find.text(helloMsg), 'starred message listed',
          timeout: const Duration(seconds: 15));
      await _dismissOverlay(tester);
      // Long-press menu: mute for 8h, then unmute; archive, then unarchive.
      await tester.longPress(find.text('Bob E2E'));
      await _tap(tester, find.text('Mute notifications'), 'mute menu');
      await _tap(tester, find.text('Mute for 8 hours'), 'mute 8h');
      await tester.longPress(find.text('Bob E2E'));
      await _tap(tester, find.text('Mute notifications'), 'mute menu (2)');
      await _tapIf(tester, find.text('Unmute'));
      await tester.longPress(find.text('Bob E2E'));
      await _tap(tester, find.text('Archive chat'), 'archive chat');
      await _pumpFor(tester, const Duration(seconds: 1));
      await _tapIf(tester, find.textContaining('Archived'));
      await _require(tester, find.text('Bob E2E'), 'archived conversation',
          timeout: const Duration(seconds: 15));
      await tester.longPress(find.text('Bob E2E'));
      await _tap(tester, find.text('Unarchive chat'), 'unarchive chat');
      await _tapIf(tester, find.textContaining('Archived'));

      // Chat-list search: find Bob, open, back, clear.
      final listSearch = find.descendant(
        of: find.byType(ChatListScreen),
        matching: find.byType(TextField),
      );
      await _enter(tester, listSearch, 'bobui', 'chat list search');
      await _require(tester, find.text('Bob E2E'), 'search result',
          timeout: const Duration(seconds: 20));
      await _enter(tester, listSearch, '', 'clear chat list search');

      // ── Settings (from chat list) ──────────────────────────────────
      await _tap(tester, find.byTooltip('Settings'), 'settings button');
      await _require(tester, find.text('Settings'), 'settings screen');

      final settingsScrollable = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(Scrollable),
      );
      Future<void> settingsTap(String title) async {
        final f = find.text(title);
        await tester.scrollUntilVisible(
          f,
          120,
          scrollable: settingsScrollable,
          maxScrolls: 40,
        );
        await _tapIf(tester, f);
      }

      await settingsTap('Multi-Account Switcher');
      await _require(tester, find.text('Sign Out Active Account'),
          'switcher sheet from settings');
      await _dismissOverlay(tester);

      await settingsTap('App Master PIN / Password Lock');
      await _require(tester, find.text('Set App Master PIN / Password'),
          'master PIN dialog');
      await _tap(tester, find.text('Cancel'), 'PIN dialog cancel');

      await settingsTap('Offline TOTP Two-Factor Auth (2FA)');
      await _require(
          tester, find.text('Offline TOTP 2FA Setup'), 'TOTP dialog');
      await _tap(tester, find.text('Cancel'), 'TOTP dialog cancel');

      await settingsTap('Close Friends Manager');
      await _pumpFor(tester, const Duration(seconds: 1));
      await _dismissOverlay(tester);

      await settingsTap('Clear Temporary Media Cache');
      await _waitFor(tester, find.textContaining('Cleared temporary'),
          timeout: const Duration(seconds: 10));

      await settingsTap('Wi-Fi/QR Device Migration & WhatsApp Importer');
      await _pumpFor(tester, const Duration(seconds: 2));
      await _back(tester);

      for (final label in [
        'Direct & Group Message Alerts',
        'Friends Notes & Replies',
        'Daily Streak Reminders 🔥',
        'Mute all incoming calls',
      ]) {
        final f = find.widgetWithText(SwitchListTile, label);
        try {
          await tester.scrollUntilVisible(
            f,
            120,
            scrollable: settingsScrollable,
            maxScrolls: 40,
          );
          await _tapIf(tester, f); // off
          await _tapIf(tester, f); // back on (leave state unchanged)
        } catch (_) {
          // Switch not present in this build; traversal continues.
        }
      }

      // Theme segments (visual only).
      for (final mode in ['Dark', 'Light', 'System']) {
        await _tapIf(tester, find.text(mode));
      }

      await settingsTap('GIPHY Free Beta API Key');
      if (await _waitFor(tester, find.textContaining('GIPHY'),
          timeout: const Duration(seconds: 8))) {
        await _tapIf(tester, find.text('Cancel'));
        await _dismissOverlay(tester);
      }

      // Language: switch to Arabic (RTL) and straight back to English.
      final langAr = find.text('العربية (RTL)');
      if (await _waitFor(tester, langAr, timeout: const Duration(seconds: 10))) {
        await tester.scrollUntilVisible(langAr, 120,
            scrollable: settingsScrollable);
        await _tapIf(tester, langAr);
        await _pumpFor(tester, const Duration(seconds: 1));
        await _tapIf(tester, find.text('English (LTR)'));
        await _pumpFor(tester, const Duration(seconds: 1));
      }
      await _back(tester);

      // ── Profile tab ────────────────────────────────────────────────
      await _tap(tester, find.text('Profile'), 'Profile tab (2)');
      await _require(tester, find.text('My Profile'), 'profile screen (2)');
      await _tap(tester, find.byTooltip('Edit Profile'), 'edit profile');
      await _pumpFor(tester, const Duration(seconds: 2));
      if (await _tapIf(tester, find.text('Add Favorite Song'))) {
        await _pumpFor(tester, const Duration(seconds: 1));
        await _tapIf(tester, find.text('Cancel'));
      }
      await _dismissOverlay(tester);
      await _tap(tester, find.byTooltip('Settings'), 'profile settings gear');
      await _require(tester, find.text('Settings'), 'settings from profile');
      await _back(tester);
      // Scroll the profile page both ways.
      final profileList = find.descendant(
        of: find.byType(ProfileScreen),
        matching: find.byType(ListView),
      );
      await tester.drag(profileList.first, const Offset(0, -500));
      await _pumpFor(tester, const Duration(milliseconds: 800));
      await tester.drag(profileList.first, const Offset(0, 500));
      await _pumpFor(tester, const Duration(milliseconds: 800));

      // ── Sign out, sign in as Bob (recipient) ───────────────────────
      await _tap(tester, find.text('Chats'), 'Chats tab (final)');
      await _tap(tester, find.text('Chat Pro'), 'account header (sign out)');
      await _tap(tester, find.text('Sign Out Active Account'), 'sign out');
      await _require(tester, find.text('Email Address'), 'auth after sign-out',
          timeout: const Duration(seconds: 30));

      await _uiSignIn(tester, email: emailB, password: password);
      // Bob opens the conversation (from the list if synced, else via
      // Find Friends → Message).
      if (!await _waitFor(tester, find.text('Alice E2E'),
          timeout: const Duration(seconds: 20))) {
        await _tap(tester, find.byTooltip('New Chat / Find Friends'), 'FAB bob');
        final ff = find.descendant(
          of: find.byType(FindFriendsScreen),
          matching: find.byType(TextField),
        );
        await _enter(tester, ff, 'aliceui$stamp', 'bob searches alice');
        await _require(tester, find.text('Alice E2E'), 'alice in directory',
            timeout: const Duration(seconds: 30));
        await _tap(tester, find.text('Message'), 'bob messages alice');
      } else {
        await _tap(tester, find.text('Alice E2E'), 'bob opens conversation');
      }
      await _require(tester, find.text(helloMsg), 'bob sees alice text',
          timeout: const Duration(seconds: 40));
      await _require(tester, find.textContaining(fileName),
          'bob sees attachment', timeout: const Duration(seconds: 20));
      final bobReply = 'bob reply $stamp';
      final bobComposer = find.descendant(
        of: find.byType(ChatScreen),
        matching: find.byType(TextField),
      );
      await _enter(tester, bobComposer, bobReply, 'bob composer');
      await _tap(tester, find.byIcon(Icons.send_rounded), 'bob send');
      await _require(tester, find.text(bobReply), 'bob reply bubble',
          timeout: const Duration(seconds: 20));

      // Alice's side receives Bob's reply (data layer).
      final replyRow = await supabase.client
          .from('messages')
          .select('id, body, sender_id')
          .eq('conversation_id', convId)
          .eq('sender_id', bob.id)
          .eq('body', bobReply)
          .limit(1);
      if ((replyRow as List).isEmpty) {
        throw TestFailure('alice never received bob reply row');
      }

      // ── Sign out Bob; Google button check (browser opens; no login) ─
      await _back(tester);
      await _tap(tester, find.text('Chat Pro'), 'account header (bob)');
      await _tap(
          tester, find.text('Sign Out Active Account'), 'sign out bob');
      await _require(tester, find.text('Email Address'), 'auth (final)',
          timeout: const Duration(seconds: 30));

      final portal = clerk.accountPortalSignInUri.toString();
      const expectedPortal =
          'https://easy-monitor-6539.accounts.dev/sign-in?redirect_url=chatpro://oauth-callback';
      if (portal != expectedPortal) {
        throw TestFailure('account portal URL mismatch: $portal');
      }
      await _tap(tester, find.text('Continue with Google'), 'Google button');
      // The browser (or an in-app error notice) follows; per instructions
      // we do not complete a real Google login. End of traversal.
      await _pumpFor(tester, const Duration(seconds: 6));
    },
    timeout: const Timeout(Duration(minutes: 25)),
  );

  // Any Gmail-shaped address must be able to sign in through the real
  // UI and reach the chat list: dots, plus-tags, uppercase. Users are
  // created at the service level (sign-up + 424242 verify), then each
  // signs in via the AuthScreen (Device Trust code dialog handled) and
  // signs back out, mirroring real account switching. A per-run stamp
  // keeps addresses unique across CI runs.
  testWidgets(
    'gmail-shaped addresses sign in via UI and reach the chat list',
    (tester) async {
      if (!AppConfig.isClerkConfigured || !AppConfig.isSupabaseConfigured) {
        return;
      }
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final password = _randomPassword();
      final clerk = ClerkAuthService();
      final supabase = SupabaseService();
      final addresses = <String>[
        'name.dots$stamp+clerk_test@gmail.com',
        'UPPER$stamp+clerk_test@GMAIL.COM',
        'plain$stamp+clerk_test@gmail.com',
      ];
      final users = <ClerkUser>[];
      for (var i = 0; i < addresses.length; i++) {
        users.add(await _createUser(
          clerk,
          email: addresses[i],
          password: password,
          username: 'gmailui$stamp$i',
          displayName: 'Gmail UI $i',
        ));
      }
      await supabase.ensureInitialized();
      addTearDown(() async {
        try {
          await supabase.client
              .from('profiles')
              .delete()
              .inFilter('id', users.map((u) => u.id).toList());
        } catch (_) {}
      });

      await tester.pumpWidget(const ChatProBootstrap());
      await _pumpFor(tester, const Duration(seconds: 3));
      if (await _waitFor(tester, find.text('Skip'),
          timeout: const Duration(seconds: 15))) {
        await _tap(tester, find.text('Skip'), 'onboarding Skip (gmail)');
      }
      await _require(tester, find.text('Email Address'), 'auth screen (gmail)',
          timeout: const Duration(seconds: 30));

      for (var i = 0; i < addresses.length; i++) {
        // The uppercase address is also typed all-lowercase once, to
        // prove casing does not matter at sign-in.
        final signInAs = i == 1 ? addresses[i].toLowerCase() : addresses[i];
        await _uiSignIn(tester, email: signInAs, password: password);
        await _require(
          tester,
          find.text('Chats'),
          'chat list reached for gmail address #$i',
          timeout: const Duration(seconds: 30),
        );
        // Sign out through the account switcher, back to the auth screen.
        await _tap(tester, find.text('Chat Pro'), 'account header (gmail)');
        await _tap(tester, find.text('Sign Out Active Account'),
            'sign out (gmail)');
        await _require(tester, find.text('Email Address'),
            'auth screen again (gmail)',
            timeout: const Duration(seconds: 30));
      }
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
