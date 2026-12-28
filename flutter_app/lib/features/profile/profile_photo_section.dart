import 'package:material_ui/material_ui.dart';

import '../../core/storage/avatar_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/user_avatar.dart';

/// The profile photo block: the photo, the change button, the progress line and
/// the error with its retry.
///
/// It takes everything it shows and every callback it runs, so it is its own
/// library: the visual test renders this exact widget on a device to show the
/// flow, instead of a copy that could drift from the screen.
Widget profilePhotoSection({
  required bool arabic,
  required AvatarService service,
  required BuildContext ctx,
  required String uid,
  required String current,
  required bool uploading,
  required String? error,
  required VoidCallback onStart,
  required void Function(String url) onDone,
  required VoidCallback onCancelled,
  required void Function(String message) onFailed,
}) {
  final ar = arabic;
  Future<void> pick() async {
    final cropTitle = ar ? 'قص الصورة' : 'Crop photo';
    onStart();
    try {
      var file = await service.pickAndCrop(cropTitle: cropTitle);
      // Android can destroy the activity while the gallery is in front. The
      // pick then comes back through retrieveLostData() instead of the call
      // above, so the photo the user already chose is not dropped.
      file ??= await service.recoverLostPick(cropTitle: cropTitle);
      if (file == null) {
        onCancelled();
        return;
      }
      final bytes = await service.prepare(file);
      final url = await service.upload(uid: uid, bytes: bytes);
      onDone(url);
    } on FormatException {
      onFailed(
        ar
            ? 'تعذر قراءة هذه الصورة. لم يتغير ملفك الشخصي.'
            : "Couldn't read that image. Your avatar was not changed.",
      );
    } catch (_) {
      onFailed(
        ar
            ? 'فشل رفع الصورة. ما زالت صورتك السابقة كما هي. حاول مرة أخرى.'
            : 'Upload failed. Your previous avatar is unchanged. Try again.',
      );
    }
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        ar ? 'صورة الملف الشخصي' : 'PHOTO',
        style: TextStyle(
          color: DarkTrust.accent,
          fontSize: EditorialTokens.datelineSize,
          letterSpacing: EditorialTokens.datelineTracking,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          UserAvatar(
            avatar: current,
            radius: 32,
            keepPreviousWhileLoading: true,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: uploading
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ar ? 'جارٍ الرفع…' : 'Uploading…'),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(color: DarkTrust.accent),
                    ],
                  )
                : OutlinedButton.icon(
                    onPressed: pick,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(ar ? 'اختر صورة' : 'Choose photo'),
                  ),
          ),
        ],
      ),
      if (error != null) ...[
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: Theme.of(ctx).colorScheme.error,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                error,
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: pick,
              child: Text(ar ? 'إعادة المحاولة' : 'Retry'),
            ),
          ],
        ),
      ],
    ],
  );
}
