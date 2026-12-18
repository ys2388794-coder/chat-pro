import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/core/crypto/message_envelope.dart';

/// The database CHECK in supabase/migrations/20261205_04_message_envelope.sql.
final _sealedBodyFormat = RegExp(r'^e2ee:v1:[A-Za-z0-9+/]+={0,2}$');

Future<({Uint8List seed, Uint8List public})> _identity() async {
  final x25519 = X25519();
  final pair = await x25519.newKeyPair();
  final seed = Uint8List.fromList(await pair.extractPrivateKeyBytes());
  final public = Uint8List.fromList((await pair.extractPublicKey()).bytes);
  return (seed: seed, public: public);
}

void main() {
  final envelope = MessageEnvelope();

  group('message body envelope', () {
    test('round-trips between two identities', () async {
      final alice = await _identity();
      final bob = await _identity();
      const clear = 'سلام يا يوسف، الرسالة دي مشفرة فعلا.';

      final sealed = await envelope.seal(
        clear,
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      expect(isSealedBody(sealed), isTrue);

      final opened = await envelope.open(
        sealed,
        mySeed: bob.seed,
        peerPublic: alice.public,
      );
      expect(opened, clear);
    });

    test('the sender can reopen their own copy', () async {
      final alice = await _identity();
      final bob = await _identity();
      final sealed = await envelope.seal(
        'hello',
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      final opened = await envelope.open(
        sealed,
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      expect(opened, 'hello');
    });

    test('a third identity cannot open it', () async {
      final alice = await _identity();
      final bob = await _identity();
      final eve = await _identity();
      final sealed = await envelope.seal(
        'secret',
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      expect(
        await envelope.open(sealed, mySeed: eve.seed, peerPublic: alice.public),
        isNull,
      );
    });

    test('a flipped byte fails instead of returning garbage', () async {
      final alice = await _identity();
      final bob = await _identity();
      final sealed = await envelope.seal(
        'tamper me',
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      final raw = base64Decode(sealed.substring(sealedBodyPrefix.length));
      raw[raw.length ~/ 2] ^= 0x01;
      final broken = '$sealedBodyPrefix${base64Encode(raw)}';
      expect(
        await envelope.open(broken, mySeed: bob.seed, peerPublic: alice.public),
        isNull,
      );
    });

    test('produces the shape the database CHECK accepts', () async {
      final alice = await _identity();
      final bob = await _identity();
      final sealed = await envelope.seal(
        'x',
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      expect(_sealedBodyFormat.hasMatch(sealed), isTrue,
          reason: 'the CHECK only accepts base64 after the prefix');
      expect(sealed.length, greaterThanOrEqualTo(24));
    });

    test('a 16 KB message survives', () async {
      final alice = await _identity();
      final bob = await _identity();
      final big = 'a' * 16384;
      final sealed = await envelope.seal(
        big,
        mySeed: alice.seed,
        peerPublic: bob.public,
      );
      expect(
        await envelope.open(sealed, mySeed: bob.seed, peerPublic: alice.public),
        big,
      );
    });

    test('plaintext is left alone, never guessed at', () async {
      final alice = await _identity();
      final bob = await _identity();
      expect(
        await envelope.open('hello', mySeed: bob.seed, peerPublic: alice.public),
        isNull,
      );
    });
  });

  group('envelope payload', () {
    test('carries the text, reply, meta, file name and key', () {
      final key = randomKey();
      final payload = EnvelopePayload(
        type: 'image',
        body: 'كابشن',
        replyToId: 'm-1',
        meta: const {'max_views': 1},
        fileName: 'lease.pdf',
        fileKey: base64Encode(key),
      );
      final parsed = EnvelopePayload.parse(payload.encode());
      expect(parsed, isNotNull);
      expect(parsed!.type, 'image');
      expect(parsed.body, 'كابشن');
      expect(parsed.replyToId, 'm-1');
      expect(parsed.meta['max_views'], 1);
      expect(parsed.fileName, 'lease.pdf');
      expect(parsed.fileKeyBytes, key);
    });

    test('rejects anything that is not a payload', () {
      expect(EnvelopePayload.parse('not json'), isNull);
      expect(EnvelopePayload.parse('{"b":"no type"}'), isNull);
      expect(EnvelopePayload.parse('[1,2,3]'), isNull);
    });

    test('a key of the wrong length is not a file key', () {
      final payload = EnvelopePayload(
        type: 'file',
        body: 'x',
        fileKey: base64Encode(Uint8List(8)),
      );
      expect(payload.fileKeyBytes, isNull);
    });
  });

  group('sealed attachments', () {
    test('round-trips bytes', () async {
      final key = randomKey();
      final clear = Uint8List.fromList(List<int>.generate(70000, (i) => i % 251));
      final sealed = await envelope.encryptBytes(clear, key);
      expect(sealed.sublist(0, 4), sealedFileMagic);
      final opened = await envelope.decryptBytes(sealed, key);
      expect(opened, clear);
    });

    test('spans several chunks', () async {
      final key = randomKey();
      final clear =
          Uint8List.fromList(List<int>.generate(sealedFileChunkBytes * 2 + 977, (i) => i % 253));
      final sealed = await envelope.encryptBytes(clear, key);
      expect(sealed.length, greaterThan(clear.length));
      expect(await envelope.decryptBytes(sealed, key), clear);
    });

    test('a wrong key opens nothing', () async {
      final clear = Uint8List.fromList(List<int>.generate(4096, (i) => i));
      final sealed = await envelope.encryptBytes(clear, randomKey());
      expect(await envelope.decryptBytes(sealed, randomKey()), isNull);
    });

    test('a truncated file opens nothing', () async {
      final key = randomKey();
      final clear = Uint8List.fromList(List<int>.generate(4096, (i) => i));
      final sealed = await envelope.encryptBytes(clear, key);
      final cut = Uint8List.sublistView(sealed, 0, sealed.length - 5);
      expect(await envelope.decryptBytes(Uint8List.fromList(cut), key), isNull);
    });

    test('encrypts a file on disk without holding it in memory', () async {
      final dir = await Directory.systemTemp.createTemp('envelope_test');
      addTearDown(() => dir.delete(recursive: true));
      final source = File('${dir.path}/source.bin');
      final bytes = List<int>.generate(sealedFileChunkBytes + 4096, (i) => i % 249);
      await source.writeAsBytes(bytes);
      final key = randomKey();
      final target = File('${dir.path}/source.enc');

      final written = await envelope.encryptFile(source, key, target);
      expect(written, await target.length());
      expect(await target.length(), greaterThan(bytes.length));

      final opened = await envelope.decryptBytes(await target.readAsBytes(), key);
      expect(opened, Uint8List.fromList(bytes));
    });
  });
}
