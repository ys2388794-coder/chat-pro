import 'package:chat_pro/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// End-to-end check of the auth + friends-only backend, against a real
/// Supabase project.
///
/// It signs up two throwaway users, makes them friends, opens a direct
/// conversation, sends a message and then proves a stranger cannot read or
/// write it and that a block stops both. Every assertion goes through the
/// real API with the anon key, so it exercises the policies, not a mock.
///
/// It writes rows and creates accounts, so it must point at a disposable
/// project, and it refuses to run unless told to:
///
///   flutter test test/supabase_e2e_test.dart \
///     --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///     --dart-define=SUPABASE_ANON_KEY=<anon key> \
///     --dart-define=E2E_RUN=1
///
/// The project needs: the auth migrations applied, email confirmation off
/// (otherwise signUp returns no session), and the profiles trigger in place.
/// Accounts are not deleted at the end (the anon key cannot delete users), so
/// use a project you can throw away.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // E2E_RUN is read as text on purpose: bool.fromEnvironment only understands
  // the literals true/false, so `--dart-define=E2E_RUN=1` would silently read
  // as false and skip a suite someone believed was running.
  const e2eFlag = String.fromEnvironment('E2E_RUN');
  final e2eOn = e2eFlag == '1' || e2eFlag.toLowerCase() == 'true';
  final configured =
      AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseAnonKey.isNotEmpty;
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
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final password = 'e2e-pass-$stamp';
    final aliceEmail = 'e2e+alice+$stamp@example.com';
    final bobEmail = 'e2e+bob+$stamp@example.com';
    final carolEmail = 'e2e+carol+$stamp@example.com';

    SupabaseClient client() =>
        SupabaseClient(AppConfig.supabaseUrl, AppConfig.supabaseAnonKey);

    final alice = client();
    final bob = client();
    final carol = client();
    String? convId;

    Future<String> signUp(SupabaseClient c, String email, String username) async {
      final res = await c.auth.signUp(
        email: email,
        password: password,
        data: {'username': username},
      );
      final user = res.session?.user;
      if (user == null) {
        fail('signUp returned no session: turn email confirmation off on the '
            'test project, this suite needs a live session.');
      }
      return user.id;
    }

    try {
      // 1. Sign-up creates the profile through the auth trigger.
      final aliceId = await signUp(alice, aliceEmail, 'e2ealice$stamp');
      final bobId = await signUp(bob, bobEmail, 'e2ebob$stamp');
      final carolId = await signUp(carol, carolEmail, 'e2ecarol$stamp');

      final aliceProfile = await alice
          .from('profiles')
          .select('username, email, display_name')
          .eq('id', aliceId)
          .single();
      expect(aliceProfile['username'], 'e2ealice$stamp');
      expect(aliceProfile['email'], '',
          reason: 'profiles must not carry an email address');

      // 2. Directory search finds a user; email lookup works and returns no
      //    address.
      final found = await alice
          .from('profiles')
          .select('id, username')
          .ilike('username', '%e2ebob$stamp%');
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

      await alice.from('messages').insert({
        'conversation_id': convId,
        'sender_id': aliceId,
        'type': 'text',
        'body': 'hello from the e2e suite',
      });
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
      await expectLater(
        alice.from('conversation_members').insert({
          'conversation_id': strangerConv['id'],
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
      final bobSeesStory = await bob
          .from('stories')
          .select('id')
          .eq('id', story['id']);
      expect((bobSeesStory as List), isEmpty);
    } finally {
      // Best-effort cleanup of everything this run wrote. Auth users stay:
      // deleting them needs the service role.
      for (final c in [alice, bob, carol]) {
        try {
          await c.from('blocks').delete().neq('owner_id', '');
          await c.from('contacts').delete().neq('owner_id', '');
          if (convId != null) {
            await c.from('messages').delete().eq('conversation_id', convId);
            await c.from('conversation_members').delete().eq('conversation_id', convId);
            await c.from('conversations').delete().eq('id', convId);
          }
          await c.from('stories').delete().neq('id', '00000000-0000-0000-0000-000000000000');
        } catch (_) {}
        try {
          await c.auth.signOut();
        } catch (_) {}
      }
    }
  }, skip: skip);
}
