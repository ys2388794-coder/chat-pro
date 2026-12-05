import 'dart:async';
import 'dart:io' show Platform;

import 'package:chat_pro/core/config/app_config.dart';
import 'package:supabase/supabase.dart';
import 'package:test/test.dart';

/// End-to-end check of the auth + friends-only backend, against a real
/// Supabase project.
///
/// THREE ACCOUNTS PER RUN, DISPOSABLE PROJECT ONLY. This file creates three
/// auth users (alice, bob, carol) at fixed addresses and writes rows under
/// them. Point it at a project you can throw away, never at a project with
/// real users: the accounts it creates cannot be deleted with the anon key, so
/// they stay behind. Every row it writes it also tries to delete, and every
/// delete names a row this run created - nothing here deletes by wildcard.
///
/// It signs up three users, makes two of them friends, opens a direct
/// conversation, sends a message and then proves a stranger cannot read or
/// write it, that a block stops both, and that a brand new client holding
/// nothing but the tokens comes back signed in. Every assertion goes through
/// the real API with the anon key, so it exercises the policies, not a mock.
///
/// It refuses to run unless told to:
///
///   SUPABASE_URL=https://<ref>.supabase.co \
///   SUPABASE_ANON_KEY=<anon key> E2E_RUN=1 \
///   dart test test/supabase_e2e_test.dart
///
/// The project needs migrations 01 to 05 applied, email confirmation off
/// (otherwise signUp returns no session), and no email-domain allowlist that
/// would reject the fixed @chatpro.test addresses. The suite checks the
/// migration level before it asserts anything: a project that is not at 05
/// fails with a sentence naming the missing file, rather than failing later
/// where a missing column looks like a policy bug.
///
/// This is a plain `dart test` suite on purpose: under flutter_test the
/// binding installs an HttpClient stub that answers every request with 400 and
/// never opens a socket, so a real-backend suite cannot run there. Nothing in
/// this file needs a widget binding. The --dart-define form still works if the
/// file is ever run through flutter test.
///
/// Reads a setting from a compile-time define first (flutter test
/// --dart-define) and then from the process environment (dart test).
String _setting(String key, {String compiled = ''}) {
  if (compiled.isNotEmpty) return compiled;
  return Platform.environment[key] ?? '';
}

/// In-memory [GotrueAsyncStorage] for the PKCE flow.
///
/// A device build gets this from supabase_flutter (shared_preferences). This
/// suite runs under plain `dart test`, where no plugin storage exists and every
/// client starts signed out anyway, so the verifier lives in a map for the
/// length of the run.
class _MemoryAsyncStorage extends GotrueAsyncStorage {
  final Map<String, String> _items = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _items[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _items[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _items.remove(key);
  }
}

void main() {
  // E2E_RUN is read as text on purpose: bool.fromEnvironment only understands
  // the literals true/false, so `E2E_RUN=1` would silently read as false and
  // skip a suite someone believed was running.
  final e2eFlag = _setting('E2E_RUN');
  final e2eOn = e2eFlag == '1' || e2eFlag.toLowerCase() == 'true';
  final supabaseUrl = _setting('SUPABASE_URL', compiled: AppConfig.supabaseUrl);
  final supabaseAnonKey =
      _setting('SUPABASE_ANON_KEY', compiled: AppConfig.supabaseAnonKey);
  final configured = supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  // Not asked to run: skip, with the reason. Asked to run but misconfigured:
  // the body fails below, because that is a broken preflight, not a pass.
  final skip = e2eOn
      ? null
      : 'E2E_RUN is not set, so this suite did not run. It writes to a real '
          'backend: pass --dart-define=E2E_RUN=1 (or =true) together with '
          'SUPABASE_URL and SUPABASE_ANON_KEY for a disposable environment.';

  test('friends-only messaging end to end', () async {
    if (!configured) {
      fail('E2E_RUN is set but SUPABASE_URL / SUPABASE_ANON_KEY are missing. '
          'That is a preflight failure, not a skipped test.');
    }

    // Fixed addresses and a fixed password, so a second run against the same
    // disposable project reuses the same three accounts instead of piling up
    // new ones. The anon key cannot delete an auth user, so a per-run stamp
    // would leave three more accounts behind every time.
    const password = 'e2e-fixed-pass-4c1f9a';
    const aliceEmail = 'e2e+alice@chatpro.test';
    const bobEmail = 'e2e+bob@chatpro.test';
    const carolEmail = 'e2e+carol@chatpro.test';
    const aliceName = 'e2e_alice';
    const bobName = 'e2e_bob';
    const carolName = 'e2e_carol';
    const noSuchId = '00000000-0000-0000-0000-000000000000';

    // supabase 2.16.5 defaults AuthClientOptions.authFlowType to
    // AuthFlowType.pkce, and the PKCE flow keeps a code verifier through
    // pkceAsyncStorage; with no storage the first auth call throws
    // `'_asyncStorage != null'`. On a device supabase_flutter hands it
    // shared_preferences. This suite is a plain `dart test` with no plugins, so
    // it hands it an in-memory store instead of switching PKCE off: the app's
    // client is PKCE, and the test client should keep the same auth shape.
    SupabaseClient client() => SupabaseClient(
          supabaseUrl,
          supabaseAnonKey,
          authOptions: AuthClientOptions(
            pkceAsyncStorage: _MemoryAsyncStorage(),
          ),
        );

    final alice = client();
    final bob = client();
    final carol = client();

    String? aliceId;
    String? bobId;
    String? carolId;
    String? convId;
    String? strangerConvId;
    String? storyId;

    /// Signs in if the fixed account already exists, signs up if it does not.
    /// Either way it returns the user id and leaves a live session on [c].
    Future<String> ensureUser(
        SupabaseClient c, String email, String username) async {
      try {
        final signedIn =
            await c.auth.signInWithPassword(email: email, password: password);
        final existing = signedIn.session?.user;
        if (existing != null) return existing.id;
      } on AuthException {
        // No account yet, so fall through to sign-up.
      }
      final res = await c.auth.signUp(
        email: email,
        password: password,
        data: {'username': username},
      );
      final user = res.session?.user;
      if (user == null) {
        fail('signUp returned no session for $email: either email confirmation '
            'is on for this project, or the account exists with a password '
            'that is not the fixed one this suite uses.');
      }
      return user.id;
    }

    /// Fails, naming the migration, when the project is not at the schema this
    /// suite asserts against. A missing column or function must not reach the
    /// assertions: there it reads as an RLS failure and looks like a policy
    /// bug. PostgREST reports a missing column as 42703 and a missing function
    /// as PGRST202 or 42883; a permission error means the object is there.
    Future<void> requireMigrations(SupabaseClient probe) async {
      Future<PostgrestException?> fails(Future<Object?> Function() call) async {
        try {
          await call();
          return null;
        } on PostgrestException catch (e) {
          return e;
        }
      }

      final queue = await fails(
          () => probe.from('messages').select('to_id').limit(1));
      if (queue != null && queue.code == '42703') {
        fail('this project is not at migration 05 '
            '(20261205_05_message_queue.sql): messages.to_id is missing. '
            '${queue.code} ${queue.message}');
      }

      final probes = <String, Map<String, dynamic>>{
        'find_user_by_email': {'p_email': 'nobody@chatpro.test'},
        'mutual_friends': {'other': noSuchId},
      };
      for (final entry in probes.entries) {
        final e = await fails(() => probe.rpc(entry.key, params: entry.value));
        if (e != null && (e.code == 'PGRST202' || e.code == '42883')) {
          fail('this project is not at migration 02 '
              '(20261205_02_rls_policies.sql): ${entry.key}() is missing. '
              '${e.code} ${e.message}');
        }
      }
    }

    try {
      // 0. Refuse to run against a project that is not at the expected level.
      await requireMigrations(alice);

      // 1. Sign-up creates the profile through the auth trigger.
      aliceId = await ensureUser(alice, aliceEmail, aliceName);
      bobId = await ensureUser(bob, bobEmail, bobName);
      carolId = await ensureUser(carol, carolEmail, carolName);

      final aliceProfile = await alice
          .from('profiles')
          .select('username, email, display_name')
          .eq('id', aliceId)
          .single();
      expect(aliceProfile['username'], aliceName);
      expect(aliceProfile['email'], '',
          reason: 'profiles must not carry an email address');

      // 2. Directory search finds a user; email lookup works and returns no
      //    address.
      final found = await alice
          .from('profiles')
          .select('id, username')
          .ilike('username', bobName);
      expect((found as List).length, 1);

      final byEmail = await alice
          .rpc('find_user_by_email', params: {'p_email': bobEmail}) as List;
      expect(byEmail.length, 1);
      expect((byEmail.first as Map)['id'], bobId);
      expect((byEmail.first as Map).containsKey('email'), isFalse);

      // 3. Friend request, then acceptance, then the friendship is mutual.
      await alice.from('contacts').upsert([
        {'owner_id': aliceId, 'peer_id': bobId, 'status': 'requested_out'},
        {'owner_id': bobId, 'peer_id': aliceId, 'status': 'requested_in'},
      ]);
      expect(await alice.rpc('mutual_friends', params: {'other': bobId}), false,
          reason: 'a pending request is not a friendship');

      await bob
          .from('contacts')
          .update({'status': 'friends'}).eq('owner_id', bobId).eq('peer_id', aliceId);
      await alice
          .from('contacts')
          .update({'status': 'friends'}).eq('owner_id', aliceId).eq('peer_id', bobId);
      expect(await alice.rpc('mutual_friends', params: {'other': bobId}), true);

      // 4. A direct conversation with both members, then a message.
      final conv = await alice
          .from('conversations')
          .insert({'kind': 'direct', 'created_by': aliceId, 'title': ''})
          .select('id')
          .single();
      convId = conv['id'] as String;
      await alice.from('conversation_members').insert([
        {'conversation_id': convId, 'user_id': aliceId, 'role': 'member'},
        {'conversation_id': convId, 'user_id': bobId, 'role': 'member'},
      ]);

      // 4b. The same row must also arrive on a socket, which is how the app
      //     learns about a message it did not send. Subscribed first, and
      //     given a moment to join, because a row written before the channel
      //     is live is simply never delivered and would read as a broken
      //     publication rather than a race in this test.
      final onWire = Completer<PostgresChangePayload>();
      final channel = bob.channel('e2e-messages-$convId');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'conversation_id',
          value: convId,
        ),
        callback: (payload) {
          if (!onWire.isCompleted) onWire.complete(payload);
        },
      );
      channel.subscribe();
      await Future<void>.delayed(const Duration(seconds: 3));

      // to_id is required on a direct message once the delivery-queue
      // migration is in: without it the insert raises
      // direct_message_needs_recipient, which would look like an RLS failure
      // in the assertions below.
      await alice.from('messages').insert({
        'conversation_id': convId,
        'sender_id': aliceId,
        'to_id': bobId,
        'type': 'text',
        'body': 'hello from the e2e suite',
      });
      final payload = await onWire.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw StateError(
            'no realtime insert arrived for conversation $convId: the row was '
            'written but the socket never saw it'),
      );
      expect(payload.newRecord['body'], 'hello from the e2e suite',
          reason: 'the event on the wire must be the row that was just sent');
      await bob.removeChannel(channel);

      final bobSees = await bob
          .from('messages')
          .select('id, body')
          .eq('conversation_id', convId);
      expect((bobSees as List).length, 1);

      // 5. A stranger reads nothing and cannot write.
      final carolSees = await carol
          .from('messages')
          .select('id')
          .eq('conversation_id', convId);
      expect((carolSees as List), isEmpty);
      await expectLater(
        carol.from('messages').insert({
          'conversation_id': convId,
          'sender_id': carolId,
          'to_id': aliceId,
          'type': 'text',
          'body': 'let me in',
        }),
        throwsA(isA<PostgrestException>()),
      );

      // 6. A non-friend cannot be added to a conversation.
      final strangerConv = await alice
          .from('conversations')
          .insert({'kind': 'direct', 'created_by': aliceId, 'title': ''})
          .select('id')
          .single();
      strangerConvId = strangerConv['id'] as String;
      await expectLater(
        alice.from('conversation_members').insert({
          'conversation_id': strangerConvId,
          'user_id': carolId,
          'role': 'member',
        }),
        throwsA(isA<PostgrestException>()),
      );

      // 7. Blocking stops messaging both ways, and the blocked user cannot
      //    see the block.
      await alice.from('blocks').insert({'owner_id': aliceId, 'target_id': bobId});
      await expectLater(
        bob.from('messages').insert({
          'conversation_id': convId,
          'sender_id': bobId,
          'to_id': aliceId,
          'type': 'text',
          'body': 'blocked?',
        }),
        throwsA(isA<PostgrestException>()),
      );
      final bobSeesBlock = await bob
          .from('blocks')
          .select('target_id')
          .eq('owner_id', aliceId);
      expect((bobSeesBlock as List), isEmpty);

      // 8. A blocked pair loses audience visibility too.
      final story = await alice
          .from('stories')
          .insert({'author_id': aliceId, 'text': 'e2e', 'audience': 'all'})
          .select('id')
          .single();
      storyId = story['id'] as String;
      final bobSeesStory = await bob
          .from('stories')
          .select('id')
          .eq('id', storyId);
      expect((bobSeesStory as List), isEmpty);

      // 9. A restart. A brand new client, carrying nothing but the tokens the
      //    previous one held, is signed in and can read what that session may
      //    read. This is the cold start the app performs on every launch, and
      //    the place where a client that quietly falls back to anon would show
      //    up: an anon client would get zero rows here, not an error.
      final bobSession = bob.auth.currentSession;
      expect(bobSession, isNotNull, reason: 'bob must still hold a session');
      final bobRestarted = SupabaseClient(
        supabaseUrl,
        supabaseAnonKey,
        authOptions: AuthClientOptions(
          pkceAsyncStorage: _MemoryAsyncStorage(),
        ),
      );
      await bobRestarted.auth.setSession(
        bobSession!.refreshToken!,
        accessToken: bobSession.accessToken,
      );
      expect(bobRestarted.auth.currentUser?.id, bobId,
          reason: 'the restored session must be bob, not nobody');
      final ownProfile = await bobRestarted
          .from('profiles')
          .select('id, username')
          .eq('id', bobId)
          .single();
      expect(ownProfile['username'], bobName,
          reason: 'a restored session reads what the session may read');
      await bobRestarted.auth.signOut();
    } finally {
      // Cleanup, best effort, and every statement names a row this run
      // created. Nothing is deleted by wildcard: an unscoped delete here would
      // empty these tables for everyone on the project the moment someone
      // pointed the suite at a project that was not empty. Auth users stay,
      // because deleting them needs the service role.
      Future<void> attempt(Future<void> Function() call) async {
        try {
          await call();
        } catch (_) {}
      }

      final runAliceId = aliceId;
      final runBobId = bobId;
      final runStoryId = storyId;
      if (runAliceId != null && runBobId != null) {
        // blocks: the single row alice inserted.
        await attempt(() => alice
            .from('blocks')
            .delete()
            .eq('owner_id', runAliceId)
            .eq('target_id', runBobId));
        // contacts: the two rows this run wrote, each owned by its own client.
        await attempt(() => alice
            .from('contacts')
            .delete()
            .eq('owner_id', runAliceId)
            .eq('peer_id', runBobId));
        await attempt(() => bob
            .from('contacts')
            .delete()
            .eq('owner_id', runBobId)
            .eq('peer_id', runAliceId));
      }
      if (runStoryId != null) {
        await attempt(
            () => alice.from('stories').delete().eq('id', runStoryId));
      }
      // Conversations this run created, by id, deepest row first.
      for (final cid in [convId, strangerConvId]) {
        if (cid == null) continue;
        await attempt(
            () => alice.from('messages').delete().eq('conversation_id', cid));
        await attempt(() => alice
            .from('conversation_members')
            .delete()
            .eq('conversation_id', cid));
        await attempt(
            () => alice.from('conversations').delete().eq('id', cid));
      }
      for (final c in [alice, bob, carol]) {
        await attempt(() => c.auth.signOut());
      }
    }
  }, skip: skip);
}
