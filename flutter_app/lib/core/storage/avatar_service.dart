import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import 'supabase_storage_service.dart';

/// Longest edge of an uploaded avatar, in pixels. Avatars render at 92 logical
/// pixels at most, so 512 covers 5x density with room to spare.
const avatarMaxEdge = 512;
const avatarJpegQuality = 85;

/// Photo avatar pipeline: pick, square-crop, downscale, upload.
///
/// Objects live in the existing `chat-pro-media` bucket under
/// `avatars/<uid>/<epoch_ms>.jpg`. Every upload gets a fresh path so cached
/// copies of the previous photo never shadow the new one.
class AvatarService {
  AvatarService(this._storage);

  final SupabaseStorageService _storage;

  /// Lets the user pick and square-crop a photo. Returns null when they cancel
  /// at either step (cancel is not an error).
  Future<File?> pickAndCrop({
    required String cropTitle,
    ImageSource source = ImageSource.gallery,
  }) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (picked == null) return null;
    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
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
    if (cropped == null) return null;
    return File(cropped.path);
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
}

/// Top-level so it can run in an isolate. Returns null for undecodable input.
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

final avatarServiceProvider = Provider<AvatarService>((ref) {
  return AvatarService(ref.watch(supabaseStorageServiceProvider));
});
