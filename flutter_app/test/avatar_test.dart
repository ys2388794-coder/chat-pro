import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:chat_pro/core/storage/avatar_service.dart';
import 'package:chat_pro/core/widgets/user_avatar.dart';

void main() {
  group('downscaleToJpeg', () {
    test('shrinks a large image to the max edge and keeps aspect', () {
      final big = img.Image(width: 2000, height: 1000);
      final out = downscaleToJpeg(Uint8List.fromList(img.encodePng(big)));
      expect(out, isNotNull);
      final decoded = img.decodeJpg(out!)!;
      expect(decoded.width, avatarMaxEdge);
      expect(decoded.height, avatarMaxEdge ~/ 2);
    });

    test('does not upscale a small image', () {
      final small = img.Image(width: 100, height: 100);
      final out = downscaleToJpeg(Uint8List.fromList(img.encodePng(small)))!;
      expect(img.decodeJpg(out)!.width, 100);
    });

    test('returns null for bytes that are not an image', () {
      expect(downscaleToJpeg(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });

  test('isPhotoAvatar tells URLs from emoji', () {
    expect(isPhotoAvatar('https://x.supabase.co/a.jpg'), isTrue);
    expect(isPhotoAvatar('🦊'), isFalse);
    expect(isPhotoAvatar(''), isFalse);
    expect(isPhotoAvatar(null), isFalse);
  });

  testWidgets('UserAvatar: emoji as text, empty as silhouette', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Column(children: [
        UserAvatar(avatar: '🦊'),
        UserAvatar(avatar: ''),
      ]),
    ));
    expect(find.text('🦊'), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });
}
