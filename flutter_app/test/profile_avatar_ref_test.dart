import 'dart:async';

import 'package:chat_pro/core/widgets/avatar_ref.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chat_pro/core/widgets/user_avatar.dart';
import 'package:chat_pro/features/profile/profile_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show StorageException;
import 'package:material_ui/material_ui.dart';

const _path = 'avatars/u1/1700000000_avatar.jpg';
const _pub =
    'https://abc.supabase.co/storage/v1/object/public/chat-pro-media/avatars/u1/1700000000_avatar.jpg';

void main() {
  group('avatarObjectPath', () {
    test('legacy public URL, signed URL and bare path all give the object path', () {
      const path = 'avatars/u1/1700000000_avatar.jpg';
      expect(avatarObjectPath(_pub), path);
      expect(avatarObjectPath('$_pub?t=1'), path);
      expect(
        avatarObjectPath('https://abc.supabase.co/storage/v1/object/sign/chat-pro-media/$path?token=x'),
        path,
      );
      expect(avatarObjectPath(path), path);
    });

    test('emoji, empty and foreign URLs need no signing', () {
      expect(avatarObjectPath('🦊'), isNull);
      expect(avatarObjectPath(''), isNull);
      expect(avatarObjectPath(null), isNull);
      expect(avatarObjectPath('https://img.clerk.com/x.png'), isNull);
      expect(avatarNeedsSigning('🧑‍🚀'), isFalse);
    });

    test('storage value is the path, and falls back to the URL when none can be parsed', () {
      expect(avatarValueForStorage(_pub), 'avatars/u1/1700000000_avatar.jpg');
      expect(avatarValueForStorage('https://elsewhere.test/a.jpg'), 'https://elsewhere.test/a.jpg');
    });
  });

  test('mediaObjectPath works for any folder and rejects foreign URLs', () {
    expect(
      mediaObjectPath('https://abc.supabase.co/storage/v1/object/public/chat-pro-media/stories/u1/1_x%20y.jpg'),
      'stories/u1/1_x y.jpg',
    );
    expect(mediaObjectPath('stories/u1/1.jpg'), isNull);
    expect(mediaObjectPath('https://elsewhere.test/a.jpg'), isNull);
  });

  group('AvatarUrlResolver', () {
    test('signs once, caches until near expiry, then signs again', () async {
      var calls = 0;
      var now = DateTime(2026, 12, 5, 12);
      final r = AvatarUrlResolver((p, s) async => 'https://signed.test/$p?n=${++calls}', now: () => now);
      final a = await r.resolve(_path);
      final b = await r.resolve(_path);
      expect(a, b);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 56));
      final c = await r.resolve(_path);
      expect(c, isNot(a));
      expect(calls, 2);
    });

    test('a failure is quiet, backs off briefly, and never sticks as a result', () async {
      var fail = true;
      var calls = 0;
      var now = DateTime(2026, 12, 5, 12);
      final failed = <String>[];
      final r = AvatarUrlResolver(
        (p, s) async {
          calls++;
          if (fail) throw Exception('403');
          return 'https://signed.test/$p';
        },
        now: () => now,
        onFailure: (p, e) => failed.add(p),
      );
      expect(await r.resolve(_path), isNull);
      // Rebuilds inside the backoff do not hit the network again.
      expect(await r.resolve(_path), isNull);
      expect(await r.resolve(_path), isNull);
      expect(calls, 1);
      expect(failed, hasLength(1));
      // Signing starts working: the next attempt after the backoff succeeds.
      fail = false;
      now = now.add(AvatarUrlResolver.failureBackoff + const Duration(seconds: 1));
      expect(await r.resolve(_path), 'https://signed.test/avatars/u1/1700000000_avatar.jpg');
      expect(calls, 2);
    });

    test('clearFailures lets a retry through immediately', () async {
      var fail = true;
      final r = AvatarUrlResolver((p, s) async {
        if (fail) throw Exception('no session');
        return 'https://signed.test/$p';
      });
      expect(await r.resolve(_path), isNull);
      fail = false;
      r.clearFailures();
      expect(await r.resolve(_path), isNotNull);
    });

    test('failures are classified: no session vs refusal', () {
      expect(classifyAvatarSigningFailure(Exception('x'), hasSession: false), 'no-session');
      expect(classifyAvatarSigningFailure(const StorageException('denied', statusCode: '403'), hasSession: true), 'refused');
      expect(classifyAvatarSigningFailure(Exception('x'), hasSession: true), 'error');
    });

    test('a legacy public URL is never signed, only returned as is', () async {
      var calls = 0;
      final r = AvatarUrlResolver((p, s) async {
        calls++;
        return 'x';
      });
      expect(await r.resolve(_pub), _pub);
      expect(calls, 0);
      expect(avatarNeedsSigning(_pub), isFalse);
      expect(avatarNeedsSigning(_path), isTrue);
    });

    test('when signing fails a path falls back to its public URL', () async {
      final r = AvatarUrlResolver(
        (p, s) async => throw Exception('no session'),
        publicUrlFor: (p) => 'https://pub.test/$p',
      );
      expect(await r.resolve(_path), 'https://pub.test/$_path');
      // Inside the backoff it still falls back, without another attempt.
      expect(await r.resolve(_path), 'https://pub.test/$_path');
    });

    test('other http URLs pass through, emoji resolve to null', () async {
      final r = AvatarUrlResolver((p, s) async => 'x');
      expect(await r.resolve('https://img.clerk.com/x.png'), 'https://img.clerk.com/x.png');
      expect(await r.resolve('🦊'), isNull);
    });
  });

  testWidgets('a bare path never draws as text, with or without a resolver', (tester) async {
    Widget tile(Future<String?> Function(String)? resolve) => MaterialApp(
          home: Scaffold(
            body: ProfileAvatarTile(avatar: 'avatars/u1/x.jpg', resolveUrl: resolve),
          ),
        );
    await tester.pumpWidget(tile(null));
    expect(find.textContaining('avatars/'), findsNothing);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);

    await tester.pumpWidget(tile((_) async => null));
    await tester.pump();
    expect(find.textContaining('avatars/'), findsNothing);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });

  group('UserAvatar with a private bucket', () {
    Widget app(String? avatar, AvatarUrlResolver r) => MaterialApp(
          home: Scaffold(body: UserAvatar(avatar: avatar, radius: 24, resolver: r)),
        );

    testWidgets('a legacy public URL is drawn directly with no signing', (tester) async {
      var calls = 0;
      final r = AvatarUrlResolver((p, s) async {
        calls++;
        return 'x';
      });
      await tester.pumpWidget(app(_pub, r));
      final img = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(img.imageUrl, _pub);
      expect(calls, 0);
    });

    for (final stored in ['avatars/u1/1700000000_avatar.jpg']) {
      testWidgets('signs "$stored" and draws a photo, never the path', (tester) async {
        final signed = <String>[];
        final r = AvatarUrlResolver((p, s) async {
          signed.add(p);
          return 'https://signed.test/$p?token=abc';
        });
        await tester.pumpWidget(app(stored, r));
        // While signing: silhouette, no text.
        expect(find.byIcon(Icons.person_rounded), findsOneWidget);
        expect(find.textContaining('avatars/'), findsNothing);
        await tester.pump();
        await tester.pump();
        expect(signed, ['avatars/u1/1700000000_avatar.jpg']);
        expect(find.byType(CachedNetworkImage), findsOneWidget);
        expect(find.textContaining('avatars/'), findsNothing);
        final img = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
        expect(img.cacheKey, 'avatars/u1/1700000000_avatar.jpg');
        expect(img.imageUrl, startsWith('https://signed.test/'));
      });
    }

    testWidgets('a signing failure leaves the silhouette, not the path', (tester) async {
      final r = AvatarUrlResolver((p, s) async => throw Exception('403'));
      await tester.pumpWidget(app('avatars/u1/x.jpg', r));
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.textContaining('avatars/'), findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });

    testWidgets('emoji and foreign URLs never call the signer', (tester) async {
      var calls = 0;
      final r = AvatarUrlResolver((p, s) async {
        calls++;
        return 'x';
      });
      await tester.pumpWidget(app('🦊', r));
      expect(find.text('🦊'), findsOneWidget);
      await tester.pumpWidget(app('https://img.clerk.com/x.png', r));
      expect(find.byType(CachedNetworkImage), findsOneWidget);
      expect(calls, 0);
    });
  });

  group('picking a new photo does not flash the silhouette', () {
    testWidgets('UserAvatar(keepPreviousWhileLoading) keeps the old photo until the new path signs', (tester) async {
      final pending = Completer<String>();
      final r = AvatarUrlResolver((p, s) {
        if (p.endsWith('old.jpg')) return Future.value('https://signed.test/old');
        return pending.future;
      });
      Widget app(String a, {required bool keep}) => MaterialApp(
            home: Scaffold(
              body: UserAvatar(avatar: a, radius: 24, resolver: r, keepPreviousWhileLoading: keep),
            ),
          );
      await tester.pumpWidget(app('avatars/u1/old.jpg', keep: true));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, 'https://signed.test/old');

      // The new path is not signed yet: the old photo stays, no silhouette.
      await tester.pumpWidget(app('avatars/u1/new.jpg', keep: true));
      await tester.pump();
      expect(find.byIcon(Icons.person_rounded), findsNothing);
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, 'https://signed.test/old');

      pending.complete('https://signed.test/new');
      await tester.pump();
      await tester.pump();
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, 'https://signed.test/new');
    });

    testWidgets('without the flag (list rows) the silhouette shows, never another row\'s face', (tester) async {
      final pending = Completer<String>();
      final r = AvatarUrlResolver((p, s) {
        if (p.endsWith('old.jpg')) return Future.value('https://signed.test/old');
        return pending.future;
      });
      Widget app(String a) => MaterialApp(
            home: Scaffold(body: UserAvatar(avatar: a, radius: 24, resolver: r)),
          );
      await tester.pumpWidget(app('avatars/u1/old.jpg'));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(app('avatars/u2/new.jpg'));
      await tester.pump();
      expect(find.byType(CachedNetworkImage), findsNothing);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      pending.complete('https://signed.test/new');
      await tester.pump();
    });

    testWidgets('ProfileAvatarTile holds the old photo while the new path signs', (tester) async {
      final pending = Completer<String?>();
      Future<String?> resolve(String v) =>
          v.endsWith('old.jpg') ? Future.value('https://signed.test/old') : pending.future;
      Widget app(String a) => MaterialApp(
            home: Scaffold(body: ProfileAvatarTile(avatar: a, resolveUrl: resolve)),
          );
      await tester.pumpWidget(app('avatars/u1/old.jpg'));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(app('avatars/u1/new.jpg'));
      await tester.pump();
      expect(find.byIcon(Icons.person_rounded), findsNothing);
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, 'https://signed.test/old');
      pending.complete('https://signed.test/new');
      await tester.pump();
      await tester.pump();
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, 'https://signed.test/new');
    });
  });
}
