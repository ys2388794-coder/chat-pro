import 'dart:convert';

import 'package:chat_pro/core/storage/attachment_ref.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MediaRef encoding', () {
    test('round trips an encrypted ref', () {
      const ref = MediaRef(
        bucket: 'chat-pro-media',
        path: 'chats/uid1/1712345678_ab.jpg',
        wrappedKey: 'e2ee:v1:AAAA/B+/cc==',
        encrypted: true,
      );
      final parsed = MediaRef.tryParse(ref.encode());
      expect(parsed, isNotNull);
      expect(parsed!.bucket, 'chat-pro-media');
      expect(parsed.path, 'chats/uid1/1712345678_ab.jpg');
      expect(parsed.wrappedKey, 'e2ee:v1:AAAA/B+/cc==');
      expect(parsed.encrypted, isTrue);
      expect(parsed.isLegacy, isFalse);
    });

    test('round trips a ref without a key', () {
      const ref = MediaRef(
        bucket: 'chat-pro-media',
        path: 'voice/uid1/1712345678.m4a',
      );
      final encoded = ref.encode();
      expect(encoded.split(':').length, 5);
      final parsed = MediaRef.tryParse(encoded)!;
      expect(parsed.wrappedKey, isEmpty);
      expect(parsed.encrypted, isFalse);
    });

    test('keeps a path that itself contains a colon', () {
      const ref = MediaRef(
        bucket: 'chat-pro-media',
        path: 'files/a:b.txt',
        wrappedKey: 'e2ee:v1:x',
        encrypted: true,
      );
      expect(MediaRef.tryParse(ref.encode())!.path, 'files/a:b.txt');
    });

    test('a future format version is not guessed at', () {
      expect(
        MediaRef.tryParse('cpatt:v2:chat-pro-media::chats/a.jpg'),
        isNull,
      );
    });

    test('malformed keys are rejected', () {
      expect(
        MediaRef.tryParse('cpatt:v1:chat-pro-media:!!!not-base64!!!:chats/a.jpg'),
        isNull,
      );
    });

    test('empty and garbage values are null', () {
      expect(MediaRef.tryParse(null), isNull);
      expect(MediaRef.tryParse(''), isNull);
      expect(MediaRef.tryParse('   '), isNull);
      expect(MediaRef.tryParse('not-a-path'), isNull);
    });
  });

  group('MediaRef legacy values', () {
    test('parses a public Supabase URL', () {
      final ref = MediaRef.tryParse(
        'https://abc.supabase.co/storage/v1/object/public/chat-pro-media/chats/uid1/1_a.jpg',
      )!;
      expect(ref.bucket, 'chat-pro-media');
      expect(ref.path, 'chats/uid1/1_a.jpg');
      expect(ref.isLegacy, isTrue);
      expect(ref.encrypted, isFalse);
      expect(ref.legacyUrl, contains('https://'));
    });

    test('parses a signed Supabase URL', () {
      final ref = MediaRef.tryParse(
        'https://abc.supabase.co/storage/v1/object/sign/chat-pro-media/voice/uid1/1.m4a?token=xyz',
      )!;
      expect(ref.bucket, 'chat-pro-media');
      expect(ref.path, 'voice/uid1/1.m4a');
    });

    test('parses a bare object path into the legacy bucket', () {
      final ref = MediaRef.tryParse('chats/uid1/1_a.jpg')!;
      expect(ref.bucket, MediaRef.legacyBucket);
      expect(ref.path, 'chats/uid1/1_a.jpg');
    });

    test('legacy refs still encode as refs', () {
      final ref = MediaRef.tryParse('chats/uid1/1_a.jpg')!;
      final reparsed = MediaRef.tryParse(ref.encode())!;
      expect(reparsed.bucket, MediaRef.legacyBucket);
      expect(reparsed.path, 'chats/uid1/1_a.jpg');
    });
  });

  group('MediaRef keys', () {
    test('a long wrapped key survives the round trip byte for byte', () {
      final key = 'e2ee:v1:${base64.encode(List<int>.generate(120, (i) => i))}';
      final ref = MediaRef(
        bucket: 'chat-pro-media',
        path: 'chats/u/x.jpg',
        wrappedKey: key,
        encrypted: true,
      );
      expect(MediaRef.tryParse(ref.encode())!.wrappedKey, key);
    });

    test('isReadable requires both bucket and path', () {
      expect(const MediaRef(bucket: '', path: 'a').isReadable, isFalse);
      expect(const MediaRef(bucket: 'b', path: '').isReadable, isFalse);
      expect(const MediaRef(bucket: 'b', path: 'a').isReadable, isTrue);
    });
  });
}
