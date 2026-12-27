import 'dart:io';

import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/core/storage/avatar_service.dart';
import 'package:chat_pro/core/storage/supabase_storage_service.dart';
import 'package:chat_pro/core/supabase/supabase_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// He uploaded a profile photo and was left with a silhouette and no message:
/// the row was written, but the photo could not be read back, and nothing said
/// so. These tests hold the save to telling the truth about that.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late AppDatabase db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('avatar_save_test');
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
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  AvatarService service({
    Future<String> Function(String)? signer,
    Future<void> Function(String, String)? saveRemote,
  }) =>
      AvatarService(
        SupabaseStorageService(SupabaseService()),
        db,
        signer: signer,
        saveRemote: saveRemote,
      );

  test('an uploaded photo that reads back is saved and reported as saved',
      () async {
    var saved = '';
    final ok = await service(
      signer: (_) async => 'https://signed/photo.jpg',
      saveRemote: (uid, stored) async => saved = stored,
    ).saveToProfile(uid: 'u1', stored: 'avatars/u1/1_avatar.jpg');

    expect(ok, isTrue);
    expect(saved, 'avatars/u1/1_avatar.jpg');
    expect(
      (await db.accountsDao.getActiveAccount())!.avatar,
      'avatars/u1/1_avatar.jpg',
    );
  });

  test('a photo the server cannot hand back is reported as not saved',
      () async {
    final ok = await service(
      // This is the failure he hit: the row is written, the read is refused.
      signer: (_) async => throw Exception('permission denied'),
      saveRemote: (_, _) async {},
    ).saveToProfile(uid: 'u1', stored: 'avatars/u1/2_avatar.jpg');

    expect(ok, isFalse);
    // The device copy is still kept, so the next attempt has something to show.
    expect(
      (await db.accountsDao.getActiveAccount())!.avatar,
      'avatars/u1/2_avatar.jpg',
    );
  });

  test('a profile row that cannot be written is reported as not saved',
      () async {
    final ok = await service(
      signer: (_) async => 'https://signed/photo.jpg',
      saveRemote: (_, _) async => throw Exception('no session'),
    ).saveToProfile(uid: 'u1', stored: 'avatars/u1/3_avatar.jpg');

    expect(ok, isFalse);
  });

  test('an emoji avatar needs no signing and is not a failure', () async {
    final ok = await service(
      signer: (_) async => throw StateError('must not be called'),
      saveRemote: (_, _) async {},
    ).saveToProfile(uid: 'u1', stored: '🦊');

    expect(ok, isTrue);
  });
}
