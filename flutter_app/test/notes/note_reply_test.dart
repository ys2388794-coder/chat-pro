import 'dart:ffi';
import 'dart:io';

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/features/social/friend_service.dart';
import 'package:chat_pro/features/social/notes/note_reply.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

class _FakeChat implements SupabaseChatService {
  int ensureCalls = 0;
  @override
  Future<String> ensureDirectConversation({required String myUid, required String peerUid}) async {
    ensureCalls++;
    return 'conv';
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

class _NotFriends implements FriendService {
  @override
  Future<FriendStatus> status(String myUid, String peerUid) async => FriendStatus.none;

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

final _me = LocalAccount(
  uid: 'me',
  email: 'me@example.com',
  username: 'me',
  displayName: 'Yousef',
  avatar: '',
  publicKey: 'pk',
  isActive: true,
  lastUsedAt: DateTime(2026, 1, 1),
);

void main() {
  setUpAll(() {
    try {
      sqlite3.openInMemory().dispose();
    } on ArgumentError {
      for (final path in const [
        '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
        '/usr/lib/libsqlite3.so.0',
      ]) {
        if (File(path).existsSync()) {
          open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open(path));
          break;
        }
      }
    }
  });

  testWidgets('a reply to a blocked peer sends nothing and opens no conversation', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.into(db.contacts).insert(ContactsCompanion.insert(
          ownerUid: 'me',
          peerUid: 'peer',
          username: 'peer',
          displayName: 'Peer',
          identityKey: 'k',
          isBlocked: const Value(true),
        ));
    final chat = _FakeChat();
    late WidgetRef captured;
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), supabaseChatServiceProvider.overrideWithValue(chat)],
      child: Consumer(builder: (_, ref, __) {
        captured = ref;
        return const SizedBox();
      }),
    ));
    final r = await tester.runAsync(() => sendNoteReply(
          ref: captured,
          me: _me,
          peerUid: 'peer',
          peerFallbackName: 'Peer',
          body: 'hi',
        ));
    expect(r, NoteReplyResult.blocked);
    expect(chat.ensureCalls, 0);
    final convs = await tester.runAsync(() => db.select(db.conversations).get());
    expect(convs, isEmpty);
  });

  testWidgets('a reply to someone who is not a friend sends nothing and opens no conversation', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final chat = _FakeChat();
    late WidgetRef captured;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        supabaseChatServiceProvider.overrideWithValue(chat),
        friendServiceProvider.overrideWithValue(_NotFriends()),
      ],
      child: Consumer(builder: (_, ref, __) {
        captured = ref;
        return const SizedBox();
      }),
    ));
    final r = await tester.runAsync(() => sendNoteReply(
          ref: captured,
          me: _me,
          peerUid: 'peer',
          peerFallbackName: 'Peer',
          body: 'hi',
        ));
    expect(r, NoteReplyResult.notFriends);
    expect(chat.ensureCalls, 0);
  });
}
