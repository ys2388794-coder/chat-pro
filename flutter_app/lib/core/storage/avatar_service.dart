import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../db/app_database.dart';
import '../supabase/supabase_service.dart';
import '../widgets/avatar_ref.dart' show avatarObjectPath;
import 'supabase_storage_service.dart';

/// Longest edge of an uploaded avatar, in pixels. Avatars render at 92 logical
/// pixels at most, so 512 covers 5x density with room to spare.
const avatarMaxEdge = 512;
const avatarJpegQuality = 85;

/// Longest edge the gallery hands back, in pixels.
///
/// A phone camera writes 12-108 MP files, and decoding one of those at full
/// size costs tens to hundreds of megabytes. On a phone that is enough for
/// Android to kill the app while the picker is in front, which the user sees
/// as the app closing. image_picker downsamples with
/// `BitmapFactory.inSampleSize` on the Java side, so asking for a bounded file
/// keeps the peak small on both sides of the channel.
const avatarPickMaxEdge = 1440;
const avatarPickQuality = 90;

/// Settings key set while a gallery pick is in flight.
///
/// Android may destroy the activity while the gallery is in front; the app
/// then restarts and the pick's result has no caller left. image_picker parks
/// that result for `retrieveLostData()`, and this flag is what says the lost
/// pick was an avatar, so a lost chat photo is never mistaken for one.
const avatarPickPendingKey = 'avatar_pick_pending';

/// Photo avatar pipeline: pick, square-crop, downscale, upload, save.
///
/// Objects live in the existing `chat-pro-media` bucket under
/// `avatars/<uid>/<epoch>_avatar.jpg`. Every upload gets a fresh path so cached
/// copies of the previous photo never shadow the new one.
class AvatarService {
  AvatarService(
    this._storage,
    this._db, {
    ImagePicker? picker,
    Future<String> Function(String objectPath)? signer,
    Future<void> Function(String uid, String stored)? saveRemote,
  })  : _picker = picker ?? ImagePicker(),
        _signer = signer,
        _saveRemote = saveRemote;

  final SupabaseStorageService _storage;
  final AppDatabase _db;
  final ImagePicker _picker;

  /// Signs an object path, so the saved photo can be checked for real. Null
  /// means "sign with the app's Supabase client".
  final Future<String> Function(String objectPath)? _signer;

  /// Writes the avatar value to the profile row. Null means the real Supabase
  /// write; tests replace it so both halves of the save can be exercised.
  final Future<void> Function(String uid, String stored)? _saveRemote;

  /// Lets the user pick and square-crop a photo. Returns null when they cancel
  /// at either step (cancel is not an error).
  ///
  /// The native cropper runs first because it is the screen the user expects.
  /// When it cannot open at all (see [_crop]) the photo is still square-cropped
  /// in Dart, so a broken native step costs the crop UI, never the upload.
  Future<File?> pickAndCrop({
    required String cropTitle,
    ImageSource source = ImageSource.gallery,
  }) async {
    await _db.settingsDao.setString(avatarPickPendingKey, '1');
    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: avatarPickMaxEdge.toDouble(),
        maxHeight: avatarPickMaxEdge.toDouble(),
        imageQuality: avatarPickQuality,
      );
    } finally {
      await _db.settingsDao.setString(avatarPickPendingKey, '');
    }
    if (picked == null) return null;
    return _crop(File(picked.path), cropTitle: cropTitle);
  }

  /// A pick that outlived the activity being destroyed, or null when there is
  /// nothing to recover. Only an avatar pick is recovered, and only one.
  Future<File?> recoverLostPick({required String cropTitle}) async {
    final pending = await _db.settingsDao.getString(avatarPickPendingKey);
    if (pending != '1') return null;
    final LostDataResponse lost = await _picker.retrieveLostData();
    await _db.settingsDao.setString(avatarPickPendingKey, '');
    if (lost.isEmpty) return null;
    // Two accessors, and which one is populated depends on the plugin
    // version and on whether one file or many were picked: read both rather
    // than dropping a pick that arrived through the other one.
    final files = lost.files;
    final first = (files != null && files.isNotEmpty) ? files.first : lost.file;
    if (first == null) return null;
    return _crop(File(first.path), cropTitle: cropTitle);
  }

  /// Square-crops [file] with the native cropper, falling back to a Dart crop
  /// when the cropper cannot start.
  ///
  /// `image_cropper` launches `com.yalantis.ucrop.UCropActivity` as an explicit
  /// intent, and that activity only exists if the app's AndroidManifest
  /// declares it. The manifest is generated in CI (there is no `android/` in
  /// the repo), so a missing declaration makes every crop throw
  /// `ActivityNotFoundException` before the crop screen opens. That is a
  /// configuration bug with a real cost, so it is logged and worked around
  /// here rather than silently failing the upload.
  Future<File?> _crop(File file, {required String cropTitle}) async {
    try {
      final cropped = await ImageCropper().cropImage(
        sourcePath: file.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: cropTitle,
            lockAspectRatio: true,
            cropStyle: CropStyle.circle,
          ),
          IOSUiSettings(
            title: cropTitle,
            aspectRatioLockEnabled: true,
            cropStyle: CropStyle.circle,
          ),
        ],
      );
      // A null result is the user backing out of the crop, not a failure.
      return cropped == null ? null : File(cropped.path);
    } catch (error, stackTrace) {
      debugPrint(
        'avatar crop: the native cropper did not open ($error); '
        'square-cropping in Dart instead\n$stackTrace',
      );
      return squareCropFile(file);
    }
  }

  /// Center-square crops [file] off the UI isolate and writes the JPEG.
  Future<File> squareCropFile(File file) async {
    final bytes = await file.readAsBytes();
    final out = await compute(centerSquareJpeg, bytes);
    if (out == null) {
      throw const FormatException('Unreadable image');
    }
    final target = File(
      '${Directory.systemTemp.path}/avatar_square_'
      '${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await target.writeAsBytes(out, flush: true);
    return target;
  }

  /// Downscales [file] to at most [avatarMaxEdge] px and re-encodes as JPEG.
  /// Throws [FormatException] when the file is not a decodable image.
  Future<Uint8List> prepare(File file) async {
    final bytes = await file.readAsBytes();
    final out = await compute(downscaleToJpeg, bytes);
    if (out == null) {
      throw const FormatException('Unreadable image');
    }
    return out;
  }

  /// Uploads prepared JPEG [bytes] for [uid] and returns the public URL.
  /// Throws when the upload fails; callers must surface that as a failure.
  Future<String> upload({required String uid, required Uint8List bytes}) {
    return _storage.uploadBytes(
      bytes: bytes,
      folder: 'avatars/$uid',
      fileName: 'avatar.jpg',
      contentType: 'image/jpeg',
    );
  }

  /// Writes the stored avatar value to the profile row and to the local
  /// account row, so the photo is in place the moment it is uploaded instead
  /// of waiting for the edit sheet's Save.
  ///
  /// Returns false when the online copy could not be written; the device copy
  /// is saved either way.
  Future<bool> saveToProfile({
    required String uid,
    required String stored,
  }) async {
    await _db.accountsDao.setAvatar(uid, stored);
    try {
      final saveRemote = _saveRemote;
      if (saveRemote != null) {
        await saveRemote(uid, stored);
      } else {
        await supabaseService.ensureInitialized();
        await supabaseService.client
            .from('profiles')
            .update({'avatar_url': stored})
            .eq('id', uid);
      }
    } catch (error) {
      debugPrint('avatar: saved on this device but not online: $error');
      return false;
    }
    // The row is only half of it. If the photo cannot be signed back, nobody
    // can see it — including the person who just uploaded it, who would be
    // left with a silhouette and no explanation. Say so instead of reporting
    // success. An emoji or a foreign URL needs no signing.
    final path = avatarObjectPath(stored);
    if (path == null) return true;
    try {
      final signed = await (_signer ?? _signWithClient)(path);
      return signed.isNotEmpty;
    } catch (error) {
      debugPrint('avatar: uploaded but not readable back: $error');
      return false;
    }
  }

  Future<String> _signWithClient(String objectPath) async {
    await supabaseService.ensureInitialized();
    return supabaseService.client.storage
        .from(SupabaseStorageService.bucket)
        .createSignedUrl(objectPath, 60);
  }
}

/// Top-level so it can run in an isolate. Returns null for undecodable input.
///
/// The native cropper already returns a square, so this only shrinks it. The
/// center square is cut here when the crop step was the Dart fallback.
@visibleForTesting
Uint8List? downscaleToJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final baked = img.bakeOrientation(decoded);
  final longest = baked.width > baked.height ? baked.width : baked.height;
  final resized = longest > avatarMaxEdge
      ? (baked.width >= baked.height
          ? img.copyResize(baked, width: avatarMaxEdge)
          : img.copyResize(baked, height: avatarMaxEdge))
      : baked;
  return Uint8List.fromList(img.encodeJpg(resized, quality: avatarJpegQuality));
}

/// Center-squares [bytes] at the pick's own resolution. Top-level so it can
/// run in an isolate. Returns null for undecodable input.
@visibleForTesting
Uint8List? centerSquareJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final baked = img.bakeOrientation(decoded);
  final edge = baked.width < baked.height ? baked.width : baked.height;
  final cropped = img.copyCrop(
    baked,
    x: (baked.width - edge) ~/ 2,
    y: (baked.height - edge) ~/ 2,
    width: edge,
    height: edge,
  );
  return Uint8List.fromList(
    img.encodeJpg(cropped, quality: avatarPickQuality),
  );
}

final avatarServiceProvider = Provider<AvatarService>((ref) {
  return AvatarService(
    ref.watch(supabaseStorageServiceProvider),
    ref.watch(appDatabaseProvider),
  );
});
