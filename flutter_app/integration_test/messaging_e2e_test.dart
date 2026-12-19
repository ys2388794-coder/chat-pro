import 'dart:convert';
import 'dart:typed_data';

import 'package:chat_pro/core/config/app_config.dart';
import 'package:chat_pro/core/crypto/e2ee_service.dart';
import 'package:chat_pro/core/crypto/message_envelope.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/auth/session_store.dart';
import 'package:chat_pro/features/auth/supabase_auth_service.dart';
import 'package:chat_pro/features/chats/attachment_upload.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Two real accounts on a real backend, driven through the app's own services:
/// one sends a message, a photo and a file, the other receives the message and
/// opens both attachments.
///
/// This is the pair of things a person used to have to check by hand on two
/// phones. It runs on the emulator against the disposable stack the workflow
/// starts, so it can create accounts and write rows freely.
///
///   flutter test integration_test/messaging_e2e_test.dart -d <device> \
///     --dart-define=SUPABASE_URL=http://10.0.2.2:54321 \
///     --dart-define=SUPABASE_ANON_KEY=<anon key> \
///     --dart-define=E2E_RUN=1
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const e2eFlag = String.fromEnvironment('E2E_RUN');
  final e2eOn = e2eFlag == '1' || e2eFlag.toLowerCase() == 'true';
  final configured =
      AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseAnonKey.isNotEmpty;
  final skipReason = e2eOn
      ? null
      : 'E2E_RUN is not set, so this test did not run. Pass '
          '--dart-define=E2E_RUN=1 with SUPABASE_URL and SUPABASE_ANON_KEY '
          'for a disposable environment.';
  if (skipReason != null) debugPrint(skipReason);

  testWidgets('a message, a photo and a file reach the other account',
      (tester) async {
    if (!configured) {
      fail('E2E_RUN is set but SUPABASE_URL / SUPABASE_ANON_KEY are missing. '
          'That is a preflight failure, not a skipped test.');
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final tail = '${stamp % 1000000000}';
    final userA = 'msga$tail'; // 13 characters, lowercase: the app lowercases
    final userB = 'msgb$tail';
    final emailA = 'msga+$stamp@example.com';
    final emailB = 'msgb+$stamp@example.com';
    const password = 'e2e-pass-123456';

    final service = SupabaseService();
    await service.ensureInitialized();
    final store = AccountSessionStore();
    final auth = SupabaseAuthService(service, sessions: store);
    final chat = SupabaseChatService(service, E2eeService());
    final client = service.client;

    // 1. Two accounts. B is created first so A can address it.
    final createdB = await auth.signUp(
      email: emailB,
      password: password,
      username: userB,
      displayName: 'E2E B',
    );
    expect(createdB.user, isNotNull, reason: 'account B must be created');
    final uidB = createdB.user!.id;
    await auth.signOut();

    final createdA = await auth.signUp(
      email: emailA,
      password: password,
      username: userA,
      displayName: 'E2E A',
    );
    expect(createdA.user, isNotNull, reason: 'account A must be created');
    final uidA = createdA.user!.id;

    // 2. Mutual friends, the same two rows the friend flow writes: A asks,
    //    B accepts. Direct chats only accept a peer who is a mutual friend.
    await client.from('contacts').upsert([
      {'owner_id': uidA, 'peer_id': uidB, 'status': 'requested_out'},
      {'owner_id': uidB, 'peer_id': uidA, 'status': 'requested_in'},
    ]);
    await auth.signOut();
    final signedB = await auth.signIn(identifier: userB, password: password);
    expect(signedB.id, uidB);
    await client.from('contacts').update({'status': 'friends'})
        .eq('owner_id', uidB).eq('peer_id', uidA);
    await client.from('contacts').update({'status': 'friends'})
        .eq('owner_id', uidA).eq('peer_id', uidB);

    // 3. Back on A: open the direct chat, then send text, a photo and a file
    //    exactly the way the composer does.
    await auth.signOut();
    final signedA = await auth.signIn(identifier: userA, password: password);
    expect(signedA.id, uidA);
    final convId = await chat.ensureDirectConversation(myUid: uidA, peerUid: uidB);

    const body = 'e2e message from A';
    final textRow = await chat.sendMessage(
      conversationId: convId,
      senderId: uidA,
      toUid: uidB,
      senderName: 'E2E A',
      type: 'text',
      body: body,
    );
    expect(textRow['id'], isNotNull);

    // A 1x1 PNG: real bytes, so the reader has something to fetch back.
    final photoBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final photoId = const Uuid().v4();
    final photoPath = 'chats/$uidA/$photoId.png';
    await client.storage.from(SupabaseStorageService.bucket).uploadBinary(
          photoPath,
          Uint8List.fromList(photoBytes),
          fileOptions: const FileOptions(contentType: 'image/png'),
        );
    await chat.sendMessage(
      conversationId: convId,
      senderId: uidA,
      toUid: uidB,
      senderName: 'E2E A',
      type: 'image',
      body: 'photo.png',
      fileName: 'photo.png',
      fileSizeBytes: photoBytes.length,
      attachmentId: photoId,
      attachmentPath: photoPath,
    );

    final fileBytes = utf8.encode('chat pro e2e file contents');
    final fileId = const Uuid().v4();
    final filePath = 'chats/$uidA/$fileId.txt';
    await client.storage.from(SupabaseStorageService.bucket).uploadBinary(
          filePath,
          Uint8List.fromList(fileBytes),
          fileOptions: const FileOptions(contentType: 'text/plain'),
        );
    await chat.sendMessage(
      conversationId: convId,
      senderId: uidA,
      toUid: uidB,
      senderName: 'E2E A',
      type: 'file',
      body: 'notes.txt',
      fileName: 'notes.txt',
      fileSizeBytes: fileBytes.length,
      attachmentId: fileId,
      attachmentPath: filePath,
    );

    // 4. B signs in on the same device and finds the message waiting: this is
    //    the "arrives on the second account" case, not a live echo.
    await auth.signOut();
    final backB = await auth.signIn(identifier: userB, password: password);
    expect(backB.id, uidB);

    final rows = await chat.fetchMessages(convId);
    final mine = rows.where((r) => r['sender_id'] == uidA).toList();
    expect(mine.length, 3, reason: 'B must receive all three rows');
    expect(mine.where((r) => r['type'] == 'text' && r['body'] == body).length, 1,
        reason: 'the text body must arrive intact');
    final photoRow = mine.firstWhere((r) => r['type'] == 'image');
    final fileRow = mine.firstWhere((r) => r['type'] == 'file');
    expect(photoRow['media_path'], photoPath);
    expect(fileRow['media_path'], filePath);
    expect(fileRow['file_name'], 'notes.txt');

    // 5. B opens both attachments. The app's ChatAttachmentReader signs a
    //    short-lived URL as B and downloads it; its _sign() only accepts an
    //    https URL, and this job's stack is http://10.0.2.2:54321, so the test
    //    does the same sign-and-fetch itself. What it proves is the access
    //    rule (B, not the uploader, may read A's object) and the path shape the
    //    reader accepts.
    final bucket = SupabaseStorageService.bucket;
    expect(chatObjectPath(photoPath), photoPath);
    expect(chatObjectPath(filePath), filePath);

    final signedPhoto =
        await client.storage.from(bucket).createSignedUrl(photoPath, 60);
    final photoResponse = await http.get(Uri.parse(signedPhoto));
    expect(photoResponse.statusCode, 200,
        reason: 'B must be able to open the photo A sent');
    expect(photoResponse.bodyBytes.length, photoBytes.length);

    final signedFile =
        await client.storage.from(bucket).createSignedUrl(filePath, 60);
    final fileResponse = await http.get(Uri.parse(signedFile));
    expect(fileResponse.statusCode, 200,
        reason: 'B must be able to open the file A sent');
    expect(utf8.decode(fileResponse.bodyBytes), utf8.decode(fileBytes));
  }, skip: skipReason != null);

  // ───────────────────── sealed direct messages ─────────────────────
  //
  // The assertions below are the ones that make the encryption claim true:
  // what the server stores, what the recipient gets back, and what the bytes
  // in Storage look like. The sender is this device's own identity key; the
  // recipient's key is generated here, so the exchange is a real two-party
  // one and not the same key talking to itself.
  testWidgets('a direct message and its attachment are sealed on the server',
      (tester) async {
    if (!configured) {
      fail('E2E_RUN is set but SUPABASE_URL / SUPABASE_ANON_KEY are missing. '
          'That is a preflight failure, not a skipped test.');
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final tail = '${stamp % 1000000000}';
    final userA = 'enca$tail';
    final userB = 'encb$tail';
    final emailA = 'enca+$stamp@example.com';
    final emailB = 'encb+$stamp@example.com';
    const password = 'e2e-pass-123456';
    const secret = 'sealed e2e message: لا يقرأه السيرفر';

    final service = SupabaseService();
    await service.ensureInitialized();
    final store = AccountSessionStore();
    final auth = SupabaseAuthService(service, sessions: store);
    final chat = SupabaseChatService(service, E2eeService());
    final client = service.client;
    final envelope = MessageEnvelope();

    // 1. Two accounts, B first so A can address it.
    final createdB = await auth.signUp(
      email: emailB,
      password: password,
      username: userB,
      displayName: 'Seal B',
    );
    expect(createdB.user, isNotNull);
    final uidB = createdB.user!.id;
    await auth.signOut();

    final createdA = await auth.signUp(
      email: emailA,
      password: password,
      username: userA,
      displayName: 'Seal A',
    );
    expect(createdA.user, isNotNull);
    final uidA = createdA.user!.id;

    await client.from('contacts').upsert([
      {'owner_id': uidA, 'peer_id': uidB, 'status': 'requested_out'},
      {'owner_id': uidB, 'peer_id': uidA, 'status': 'requested_in'},
    ]);
    await auth.signOut();
    await auth.signIn(identifier: userB, password: password);
    await client.from('contacts').update({'status': 'friends'})
        .eq('owner_id', uidB).eq('peer_id', uidA);
    await client.from('contacts').update({'status': 'friends'})
        .eq('owner_id', uidA).eq('peer_id', uidB);

    // 2. Keys. A is this device; B is a second identity generated here.
    final e2ee = E2eeService();
    final pubA = await e2ee.ensureIdentity();
    final peerPair = await X25519().newKeyPair();
    final seedB = Uint8List.fromList(await peerPair.extractPrivateKeyBytes());
    final pubB = base64Encode((await peerPair.extractPublicKey()).bytes);
    await client.from('profiles').update({'identity_key': pubB}).eq('id', uidB);

    // 3. As A: publish its key, open the chat, send a sealed text.
    await auth.signOut();
    await auth.signIn(identifier: userA, password: password);
    await client.from('profiles').update({'identity_key': pubA}).eq('id', uidA);
    final convId = await chat.ensureDirectConversation(myUid: uidA, peerUid: uidB);

    final textRow = await chat.sendMessage(
      conversationId: convId,
      senderId: uidA,
      toUid: uidB,
      peerPublicKey: pubB,
      senderName: 'Seal A',
      type: 'text',
      body: secret,
    );
    final textId = textRow['id'] as String;

    // 4. The row the server keeps: sealed, addressed, and carrying none of
    //    the words that were typed.
    final stored = await client
        .from('messages')
        .select('id,body,type,to_id,sender_id,file_name,media_path')
        .eq('id', textId)
        .single();
    final storedBody = stored['body'] as String;
    expect(storedBody.startsWith(sealedBodyPrefix), isTrue,
        reason: 'the stored body must be a sealed envelope, got: $storedBody');
    expect(storedBody.contains(secret), isFalse,
        reason: 'the plaintext must not appear anywhere in the row');
    expect(stored['to_id'], uidB);
    expect(stored['file_name'], isNull);

    // 5. An attachment: sealed bytes go to Storage, the key travels inside
    //    the message, and the name never reaches a column.
    final fileBytes = Uint8List.fromList(
      utf8.encode('chat pro sealed e2e attachment contents'),
    );
    final fileKey = randomKey();
    final sealedBytes = await envelope.encryptBytes(fileBytes, fileKey);
    expect(sealedBytes.sublist(0, 4), sealedFileMagic,
        reason: 'what is uploaded must be our ciphertext, not the file');
    final fileId = const Uuid().v4();
    final filePath = 'chats/$uidA/$fileId.bin';
    await client.storage.from(SupabaseStorageService.bucket).uploadBinary(
          filePath,
          sealedBytes,
          fileOptions: const FileOptions(contentType: 'application/octet-stream'),
        );
    final fileRow = await chat.sendMessage(
      conversationId: convId,
      senderId: uidA,
      toUid: uidB,
      peerPublicKey: pubB,
      senderName: 'Seal A',
      type: 'file',
      body: 'notes.txt',
      fileName: 'notes.txt',
      fileSizeBytes: fileBytes.length,
      mediaPath: filePath,
      fileKey: base64Encode(fileKey),
    );
    final fileStored = await client
        .from('messages')
        .select('body,file_name,media_path')
        .eq('id', fileRow['id'] as String)
        .single();
    expect((fileStored['body'] as String).startsWith(sealedBodyPrefix), isTrue);
    expect(fileStored['file_name'], isNull,
        reason: 'the file name travels inside the envelope');
    expect(fileStored['media_path'], filePath);

    // 6. B signs in fresh and reads both, using only what the server returns
    //    plus B's own key.
    await auth.signOut();
    final backB = await auth.signIn(identifier: userB, password: password);
    expect(backB.id, uidB);

    final rows = await chat.fetchMessages(convId);
    final textFromServer =
        rows.firstWhere((r) => r['id'] == textId)['body'] as String;
    final openedText = await envelope.open(
      textFromServer,
      mySeed: seedB,
      peerPublic: base64Decode(pubA),
    );
    expect(openedText, isNotNull, reason: 'B must be able to open the text');
    final payload = EnvelopePayload.parse(openedText!);
    expect(payload, isNotNull);
    expect(payload!.body, secret);

    final attachmentFromServer =
        rows.firstWhere((r) => r['id'] == fileRow['id'])['body'] as String;
    final openedAttachment = await envelope.open(
      attachmentFromServer,
      mySeed: seedB,
      peerPublic: base64Decode(pubA),
    );
    expect(openedAttachment, isNotNull);
    final attachmentPayload = EnvelopePayload.parse(openedAttachment!);
    expect(attachmentPayload!.fileName, 'notes.txt');

    final signed = await client.storage
        .from(SupabaseStorageService.bucket)
        .createSignedUrl(filePath, 60);
    final download = await http.get(Uri.parse(signed));
    expect(download.statusCode, 200);
    expect(download.bodyBytes.sublist(0, 4), sealedFileMagic,
        reason: 'the bytes in Storage must be ciphertext');
    expect(download.bodyBytes, isNot(fileBytes));
    final key = attachmentPayload.fileKeyBytes;
    expect(key, isNotNull, reason: 'the file key must arrive inside the envelope');
    final opened = await envelope.decryptBytes(download.bodyBytes, key!);
    expect(opened, isNotNull, reason: 'B must be able to open the attachment');
    expect(utf8.decode(opened!), utf8.decode(fileBytes));
  }, skip: skipReason != null);
}
