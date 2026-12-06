import 'dart:io';

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/storage/avatar_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:chat_pro/core/widgets/avatar_ref.dart';
import 'package:chat_pro/features/chats/chat_list_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// A picker that answers with a file instead of opening a platform channel,
/// and that can pretend a pick was lost to the activity being destroyed.
class _FakePicker extends ImagePicker {
  _FakePicker({this.picked, this.lost});

  final XFile? picked;
  final XFile? lost;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async =>
      picked;

  @override
  Future<LostDataResponse> retrieveLostData() async => lost == null
      ? LostDataResponse.empty()
      : LostDataResponse(file: lost, type: RetrieveType.image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late AppDatabase db;
  late AvatarService service;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('avatar_pipeline_test');
    db = AppDatabase(NativeDatabase.memory());
    await db.accountsDao.upsertAndActivate(
      LocalAccountsCompanion.insert(
        uid: 'u1',
        email: 'u1@example.com',
        username: 'u1',
        displayName: 'User One',
        publicKey: 'public-key',
      ),
    );
    service = AvatarService(SupabaseStorageService(SupabaseService()), db);
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<File> photo({int width = 600, int height = 400}) async {
    final image = img.Image(width: width, height: height);
    img.fill(image, color: img.ColorRgb8(12, 30, 48));
    final file = File('${dir.path}/photo_${width}x$height.jpg');
    await file.writeAsBytes(img.encodeJpg(image));
    return file;
  }

  group('pickAndCrop', () {
    test('returns a square photo even when the native cropper cannot open',
        () async {
      // No image_cropper plugin is registered in a test, so
      // ImageCropper().cropImage throws exactly like it does on Android when
      // UCropActivity is missing from the manifest. The upload path must
      // survive that.
      final source = await photo();
      final picker = _FakePicker(picked: XFile(source.path));
      final withPicker = AvatarService(
        SupabaseStorageService(SupabaseService()),
        db,
        picker: picker,
      );

      final cropped = await withPicker.pickAndCrop(cropTitle: 'Crop photo');

      expect(cropped, isNotNull);
      final decoded = img.decodeImage(await cropped!.readAsBytes())!;
      expect(decoded.width, decoded.height, reason: 'the photo must be square');
      expect(decoded.width, 400, reason: 'center square of a 600x400 photo');

      // And the rest of the pipeline finishes: 512 px max, still square.
      final prepared = await withPicker.prepare(cropped);
      final out = img.decodeJpg(prepared)!;
      expect(out.width, out.height);
      expect(out.width, lessThanOrEqualTo(avatarMaxEdge));
    });

    test('a cancelled pick returns null and leaves nothing behind', () async {
      final withPicker = AvatarService(
        SupabaseStorageService(SupabaseService()),
        db,
        picker: _FakePicker(),
      );
      expect(await withPicker.pickAndCrop(cropTitle: 'Crop photo'), isNull);
      expect(await db.settingsDao.getString(avatarPickPendingKey), '');
    });
  });

  group('recoverLostPick', () {
    test('only claims a lost pick when an avatar pick was in flight', () async {
      final source = await photo();
      final withPicker = AvatarService(
        SupabaseStorageService(SupabaseService()),
        db,
        picker: _FakePicker(lost: XFile(source.path)),
      );

      // No flag: the lost pick is not ours (it may be a chat photo).
      expect(await withPicker.recoverLostPick(cropTitle: 'Crop'), isNull);

      await db.settingsDao.setString(avatarPickPendingKey, '1');
      final recovered = await withPicker.recoverLostPick(cropTitle: 'Crop');
      expect(recovered, isNotNull);
      expect(img.decodeImage(await recovered!.readAsBytes())!.width, 400);

      // One recovery per pick: the flag is cleared.
      expect(await withPicker.recoverLostPick(cropTitle: 'Crop'), isNull);
    });
  });

  group('saveToProfile', () {
    test('writes the device copy and reports the online copy as failed',
        () async {
      const stored = 'avatars/u1/1700000000_avatar.jpg';

      final savedOnline =
          await service.saveToProfile(uid: 'u1', stored: stored);

      // No Supabase in a test, so the online write fails and must say so.
      expect(savedOnline, isFalse);
      final account = await db.accountsDao.getActiveAccount();
      expect(account!.avatar, stored);
      expect(account.isActive, isTrue, reason: 'saving a photo must not switch accounts');
    });
  });

  testWidgets('the chat list avatar never draws a stored object path as text',
      (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: ChatListHeaderTitle(
              avatar: 'avatars/u1/1700000000_avatar.jpg',
              username: 'yousef',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('avatars/'), findsNothing);
  });

  test('centerSquareJpeg cuts the middle and keeps the short edge', () {
    final image = img.Image(width: 300, height: 500);
    img.fill(image, color: img.ColorRgb8(9, 9, 9));
    final out = centerSquareJpeg(img.encodeJpg(image))!;
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, 300);
    expect(decoded.height, 300);
  });

  test('the upload path stores a bare object path, not a public URL', () {
    // The shape contract between the uploader and every renderer: the profile
    // row gets the object path, which is signed when it is drawn.
    expect(
      avatarValueForStorage(
        'https://x.supabase.co/storage/v1/object/public/chat-pro-media/avatars/u1/a.jpg',
      ),
      'avatars/u1/a.jpg',
    );
  });
}
