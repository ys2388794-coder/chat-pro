import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/supabase_service.dart';
import '../../../core/widgets/user_avatar.dart';

class NoteProfile {
  const NoteProfile({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatar,
  });
  final String id;
  final String username;
  final String displayName;

  /// `profiles.avatar_url`: a photo URL or an emoji, exactly what UserAvatar takes.
  final String avatar;
}

/// Live author profiles for a set of uids. A note row carries no name or photo,
/// so everything Notes shows about a person comes from here, and a changed
/// profile photo reaches notes that are already posted without a new note.
/// Returns an empty map when the lookup fails; callers then fall back to the
/// cached contact, then to the app's standard avatar fallback.
Future<Map<String, NoteProfile>> fetchNoteProfiles(Iterable<String> uids) async {
  final ids = uids.where((e) => e.isNotEmpty).toSet().toList();
  if (ids.isEmpty) return const {};
  try {
    await supabaseService.ensureInitialized();
    final rows = await supabaseService.client
        .from('profiles_public')
        .select('id, username, display_name, avatar_url')
        .inFilter('id', ids);
    return {
      for (final r in rows as List)
        (r as Map)['id'] as String: NoteProfile(
          id: r['id'] as String,
          username: r['username'] as String? ?? '',
          displayName: r['display_name'] as String? ?? '',
          avatar: r['avatar_url'] as String? ?? '',
        ),
    };
  } catch (e) {
    debugPrint('notes: profile lookup failed: $e');
    return const {};
  }
}

/// The one avatar widget Notes draws. It hands [UserAvatar] a photo URL or
/// nothing: an emoji (a cached contact default, an old profile value, a row
/// default) is turned into an empty value, which UserAvatar shows as its
/// silhouette. Nothing in Notes can render an emoji as a person's picture.
class NotePhotoAvatar extends StatelessWidget {
  const NotePhotoAvatar({
    super.key,
    required this.avatar,
    required this.radius,
    this.backgroundColor,
    this.emojiSize,
  });

  final String? avatar;
  final double radius;
  final Color? backgroundColor;
  final double? emojiSize;

  @override
  Widget build(BuildContext context) => UserAvatar(
        avatar: isNotePhotoValue(avatar) ? avatar!.trim() : '',
        radius: radius,
        backgroundColor: backgroundColor,
        emojiSize: emojiSize,
      );
}

/// True for a stored avatar value that is a picture: an http(s) URL, or a bare
/// object path under `avatars/` (the shape profile avatars are stored in once
/// they are kept as paths and signed at render). An emoji, an empty value and
/// anything else is not. A path never contains a space and an emoji never
/// contains a slash, so the two cannot be confused. Kept as a plain string
/// check so this file does not depend on the avatar resolver; UserAvatar does
/// the resolving.
bool isNotePhotoValue(String? value) {
  final v = value?.trim() ?? '';
  if (v.startsWith('https://') || v.startsWith('http://')) return true;
  return v.startsWith('avatars/') && !v.contains(' ');
}
