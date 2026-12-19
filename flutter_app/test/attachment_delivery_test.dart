import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_pro/core/auth/user_friendly_error.dart';
import 'package:chat_pro/core/crypto/e2ee_service.dart';
import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/features/chats/attachment_queue.dart';
import 'package:chat_pro/features/chats/attachment_upload.dart';
import 'package:chat_pro/features/chats/pre_send_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Backend extends SupabaseService {
  _Backend(http.Client httpClient)
    : client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: httpClient,
      );
  @override
  final SupabaseClient client;
  @override
  Future<void> ensureInitialized() async {}
  int pushes = 0;
  @override
  Future<void> notifyPeerPush({
    required String peerUid,
    required String kind,
    String? senderId,
    String? senderName,
    String? messageType,
    String? body,
    String? conversationId,
    String? callType,
  }) async {
    pushes++;
  }
}

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Sealing a sticker writes the ciphertext to a temporary file first, and
  // path_provider has no host implementation under `flutter test`.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
  );
  const photoPath = 'chats/sender/edit.png';
  const docPath = 'chats/sender/report.pdf';
  const prefix = '/storage/v1/object/sign/chat-pro-media/';
  Future<_Backend> viewer(MockClient mock) async {
    final backend = _Backend(mock);
    addTearDown(backend.client.dispose);
    await backend.client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'viewer-session',
        'token_type': 'bearer',
        'user': {'id': 'viewer'},
      }),
    );
    return backend;
  }

  test('studio PNG and GIF insert the private upload path as both image references', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final uploads = <String>[];
    final inserts = <Map<String, dynamic>>[];
    final backend = await viewer(
      MockClient((request) async {
        http.Response json(Object body) => http.Response(
          jsonEncode(body),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
        if (request.method == 'POST' &&
            request.url.path.startsWith('/storage/v1/object/')) {
          expect(request.headers['Authorization'], 'Bearer viewer-session');
          uploads.add(request.url.path);
          return json({
            'Key': request.url.path.substring('/storage/v1/object/'.length),
          });
        }
        if (request.url.path == '/rest/v1/messages') {
          if (request.method == 'GET') return json([]);
          inserts.add(jsonDecode(request.body) as Map<String, dynamic>);
          return json(inserts.last);
        }
        if (request.method == 'PATCH')
          return http.Response('', 204, request: request);
        throw StateError('Unexpected request');
      }),
    );
    for (final name in ['sticker.png', 'animation.gif']) {
      final file = await File('${dir.path}/$name').writeAsBytes([1, 2, 3]);
      final sticker = Attachment.photo(
        PreSendResult(path: file.path, caption: '', type: 'image'),
        await file.length(),
        0,
      );
      final row = await sendPrivateSticker(
        service: backend,
        chat: SupabaseChatService(backend, E2eeService()),
        e2ee: E2eeService(),
        toUid: 'peer',
        peerPublicKey: null,
        sticker: sticker,
        senderId: 'viewer',
        senderName: 'Sender',
        conversationId: 'chat',
        notifyPeerUid: 'peer',
        checkThread: () {},
      );
      // Stickers are sealed before upload: the object carries no extension and
      // no readable bytes, so the name and the key travel inside the message.
      final expected = 'chats/viewer/${sticker.id}.bin';
      expect(uploads.last, '/storage/v1/object/chat-pro-media/$expected');
      expect(inserts.last['id'], sticker.id);
      expect(inserts.last['type'], 'image');
      expect(inserts.last['file_name'], name);
      expect(inserts.last['media_path'], expected);
      expect(inserts.last['media_key'], expected);
      expect(cachedAttachmentPath(jsonEncode(row)), expected);
    }
    expect(uploads, hasLength(2));
    expect(inserts, hasLength(2));
    expect(backend.pushes, 2);
  });

  test('viewer session signs each photo render and document open for 60s', () async {
    final requests = <(String, String, String?, int)>[];
    final backend = await viewer(
      MockClient((req) async {
        requests.add((
          req.method,
          req.url.path,
          req.headers['Authorization'],
          jsonDecode(req.body)['expiresIn'] as int,
        ));
        return http.Response(
          jsonEncode({
            'signedURL':
                '${req.url.path.substring('/storage/v1'.length)}?token=mock${requests.length}',
          }),
          200,
          request: req,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final reader = ChatAttachmentReader(backend, 'viewer');
    var renders = 0;
    final bytes = await http.runWithClient(
      () => reader.photo(photoPath),
      () => MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path == '$prefix$photoPath' &&
            req.url.queryParameters['token'] == 'mock1')
          renders++;
        return http.Response.bytes([1, 2, 3], 200, request: req);
      }),
    );
    expect(bytes, [1, 2, 3]);
    expect(renders, 1);
    for (final n in [2, 3]) {
      final opened = await reader.openDocument(
        docPath,
        maxViews: 0,
        open: (uri) async =>
            uri.path == '$prefix$docPath' &&
            uri.queryParameters['token'] == 'mock$n',
      );
      expect(opened, isTrue);
    }
    expect(requests, [
      for (final path in [photoPath, docPath, docPath])
        ('POST', '$prefix$path', 'Bearer viewer-session', 60),
    ]);
  });

  test(
    'denied, limited, wrong-account and legacy opens expose no link',
    () async {
      var signs = 0, opens = 0;
      final backend = await viewer(
        MockClient((req) async {
          signs++;
          return http.Response(
            jsonEncode({
              'message': 'denied',
              'error': 'Forbidden',
              'statusCode': '403',
            }),
            403,
            request: req,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final reader = ChatAttachmentReader(backend, 'viewer');
      Future<bool> open(Uri _) async {
        opens++;
        return true;
      }

      expect(await reader.photo(photoPath), isNull);
      expect(
        await reader.openDocument(docPath, maxViews: 0, open: open),
        isFalse,
      );
      expect(signs, 2);
      for (final limit in [1, 2]) {
        expect(
          await reader.openDocument(photoPath, maxViews: limit, open: open),
          isFalse,
        );
      }
      expect(
        await ChatAttachmentReader(backend, 'different').photo(photoPath),
        isNull,
      );
      for (final meta in [
        '{}',
        '{"mediaUrl":"https://example.invalid/old"}',
        '{"media_path":"https://example.invalid/old"}',
        '{"media_path":"chats/a/../b"}',
      ]) {
        final path = cachedAttachmentPath(meta);
        expect(path, isNull);
        expect(await reader.photo(path), isNull);
        expect(
          await reader.openDocument(path, maxViews: 0, open: open),
          isFalse,
        );
      }
      expect(signs, 2);
      expect(opens, 0);
      expect(attachmentUnavailable(false), 'File unavailable');
      expect(attachmentUnavailable(true), 'الملف غير متاح');
    },
  );

  for (final lostInsert in [false, true]) {
    test(
      'recover after ${lostInsert ? "lost insert response" : "conversation bump failure"}, reject mismatched owner',
      () async {
        Map<String, dynamic>? stored;
        int inserts = 0, bumps = 0;
        var fail = true;
        final backend = _Backend(
          MockClient((request) async {
            http.Response json(Object data, [int code = 200]) => http.Response(
              jsonEncode(data),
              request: request,
              code,
              headers: {'content-type': 'application/json'},
            );
            if (request.method == 'GET')
              return json([if (stored != null) stored]);
            if (request.method == 'POST') {
              inserts++;
              stored = jsonDecode(request.body);
              if (!lostInsert) return json(stored!, 201);
            } else if (request.method == 'PATCH') {
              bumps++;
              if (!fail) return http.Response('', 204, request: request);
            }
            fail = false;
            return json({'message': 'response lost', 'code': 'test'}, 400);
          }),
        );
        addTearDown(backend.client.dispose);
        final service = SupabaseChatService(backend, E2eeService());
        final item = lostInsert
            ? Attachment.photo(
                const PreSendResult(
                  path: '/tmp/photo.png',
                  caption: 'caption',
                  type: 'image',
                ),
                1024,
                2,
              )
            : Attachment.document('/tmp/data', 'data.pdf', 1024);
        final path = item.objectPath('owner');
        Future<Map<String, dynamic>> send() => service.sendMessage(
          attachmentId: item.id,
          senderId: 'owner',
          conversationId: 'chat',
          type: item.type,
          body: item.body,
          attachmentPath: path,
          metadata: item.metadata,
          fileName: item.name,
          fileSizeBytes: item.size,
          notifyPeerUid: 'peer',
        );
        await expectLater(send(), throwsA(isA<BackendUnavailableException>()));
        expect(path, 'chats/owner/${item.id}.${lostInsert ? 'png' : 'pdf'}');
        expect(stored!['media_path'], path);
        expect(stored!['media_key'], path);
        expect(cachedAttachmentPath(jsonEncode(stored)), path);
        if (lostInsert) expect(stored!['metadata'], {'max_views': 2});
        expect((await send())['id'], item.id);
        expect(inserts, 1);
        expect(bumps, lostInsert ? 1 : 2);
        expect(backend.pushes, lostInsert ? 0 : 1);
        stored!['media_path'] = 'chats/owner/different.pdf';
        await expectLater(send(), throwsA(isA<BackendUnavailableException>()));
        stored!['media_path'] = path;
        stored!['sender_id'] = 'other';
        await expectLater(send(), throwsA(isA<BackendUnavailableException>()));
        expect(inserts, 1);
      },
    );
  }

  test('socket stream reports flushed bytes before confirmation; ambiguous storage success probes same key', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final dir = await Directory.systemTemp.createTemp();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        await dir.delete(recursive: true);
      });
      final data = List.generate(512 * 1024, (i) => i % 251);
      final source = await File('${dir.path}/large.pdf').writeAsBytes(data);
      final file = Attachment.document(source.path, 'large.pdf', data.length);
      final requests = <String>[];
      final received = Completer<List<int>>();
      final confirm = Completer<void>();
      server.listen((request) async {
        requests.add(
          '${request.method} ${request.uri.path} ${request.headers.value('authorization')}',
        );
        if (request.method == 'POST') {
          received.complete(
            await request.fold<List<int>>(
              [],
              (all, chunk) => all..addAll(chunk),
            ),
          );
          await confirm.future;
          request.response.statusCode = 503;
        } else {
          request.response.contentLength = data.length;
        }
        await request.response.close();
      });
      final failed = Completer<void>(), sent = Completer<void>();
      final samples = <int>[];
      final q = AttachmentQueue(conversation: () async => 'chat')
        ..addListener(() {
          if (file.state == AttachmentState.failed && !failed.isCompleted)
            failed.complete();
          if (file.state == AttachmentState.uploading)
            samples.add(file.percent);
        });
      addTearDown(q.dispose);
      q.add(
        [file],
        upload: (item, attempt, retry) async {
          await streamAttachment(
            endpoint: Uri.parse(
              'http://${server.address.address}:${server.port}/',
            ),
            key: 'object',
            token: 'test',
            apiKey: 'test',
            file: item,
            attempt: attempt,
            retry: retry,
          );
          return 'url';
        },
        send: (_, _, _) async {
          sent.complete();
        },
      );
      expect(await received.future.timeout(const Duration(seconds: 5)), data);
      expect(samples.any((p) => p > 0 && p < 100), isTrue);
      expect(file.percent, 100);
      expect(file.state, AttachmentState.finalizing);
      expect(sent.isCompleted, isFalse);
      confirm.complete();
      await failed.future.timeout(const Duration(seconds: 5));
      q.retry(file);
      await sent.future.timeout(const Duration(seconds: 5));
      expect(requests, [
        'POST /object Bearer test',
        'HEAD /object Bearer test',
      ]);
    }, _Loopback());
  });
}
