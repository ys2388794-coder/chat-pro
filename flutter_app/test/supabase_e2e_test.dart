import 'dart:async';

import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// End-to-end verification of the Supabase sync pipeline:
/// profile upsert → direct conversation → sendMessage → Realtime
/// (watchMessages) delivery to the peer, with full cleanup.
///
/// Runs only when the backend is configured, e.g.:
///   flutter test test/supabase_e2e_test.dart \
///     --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///     --dart-define=SUPABASE_ANON_KEY=<anon key>
/// In CI (no dart-defines) the test is skipped, never failed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'two users can converse end-to-end (profiles, conversation, send, realtime receive)',
    () async {
      final service = SupabaseService();
      await service.ensureInitialized();
      final chat = SupabaseChatService(service);
      final client = service.client;

      final stamp = DateTime.now().millisecondsSinceEpoch;
      final alice = 'e2e_alice_$stamp';
      final bob = 'e2e_bob_$stamp';
      String? conversationId;

      Future<void> upsertProfile(String id, String name) {
        return client.from('profiles').upsert({
          'id': id,
          'username': id,
          'display_name': name,
          'email': '$id@example.com',
          'avatar_url': '',
          'cover_url': '',
          'bio': '',
          'identity_key': '',
          'details': <String, dynamic>{},
          'last_seen': DateTime.now().toUtc().toIso8601String(),
        });
      }

      try {
        // a) Both test users can create/upsert profiles.
        await upsertProfile(alice, 'E2E Alice');
        await upsertProfile(bob, 'E2E Bob');
        final profiles = await client
            .from('profiles')
            .select('id')
            .inFilter('id', [alice, bob]);
        expect((profiles as List).length, 2);

        // b) A direct conversation + both memberships are created.
        conversationId = await chat.ensureDirectConversation(
          myUid: alice,
          peerUid: bob,
        );
        final members = await client
            .from('conversation_members')
            .select('user_id')
            .eq('conversation_id', conversationId);
        expect((members as List).length, 2);

        // c) Bob watches the conversation; Alice sends; Bob receives the
        // exact row back over Realtime.
        final received = chat
            .watchMessages(conversationId)
            .firstWhere((row) => row['sender_id'] == alice)
            .timeout(const Duration(seconds: 20));

        // Give the Realtime channel a moment to subscribe.
        await Future<void>.delayed(const Duration(seconds: 2));

        final sent = await chat.sendMessage(
          conversationId: conversationId,
          senderId: alice,
          type: 'text',
          body: 'e2e hello $stamp',
        );
        expect(sent['body'], 'e2e hello $stamp');

        final row = await received;
        expect(row['body'], 'e2e hello $stamp');
        expect(row['conversation_id'], conversationId);
      } finally {
        // Cleanup: remove every test row we created.
        try {
          if (conversationId != null) {
            await client.from('messages').delete().eq('conversation_id', conversationId);
            await client
                .from('conversation_members')
                .delete()
                .eq('conversation_id', conversationId);
            await client.from('conversations').delete().eq('id', conversationId);
          }
          await client.from('profiles').delete().inFilter('id', [alice, bob]);
        } catch (_) {
          // Best-effort cleanup; test rows use unique e2e_ ids.
        }
        await Supabase.instance.client.removeAllChannels();
      }
    },
    skip: AppConfig.isSupabaseConfigured
        ? false
        : 'SUPABASE_URL / SUPABASE_ANON_KEY not provided via --dart-define',
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
