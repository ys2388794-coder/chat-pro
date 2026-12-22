part of 'profile_screen.dart';

IconData _platformIcon(String key) => switch (key) {
  'instagram' => Icons.camera_alt_rounded,
  'facebook' => Icons.groups_rounded,
  'whatsapp' => Icons.chat_rounded,
  'tiktok' => Icons.music_note_rounded,
  'youtube' => Icons.smart_display_rounded,
  'youtube_music' => Icons.library_music_rounded,
  'spotify' => Icons.graphic_eq_rounded,
  'netflix' => Icons.movie_rounded,
  'lark_player' => Icons.play_circle_rounded,
  _ => Icons.link_rounded,
};

/// The nine platform link fields, and the heading over them.
///
/// They are a run of children in the edit sheet's list, so this returns the
/// same children in the same order rather than a wrapper widget: the list's
/// layout and the sheet's state are untouched.
List<Widget> _profileLinksFields(Map<String, TextEditingController> controllers) {
  return [
  const SizedBox(height: 18),
  const Text(
    'Social & Media Links Hub (9 Platforms)',
    style: TextStyle(fontWeight: FontWeight.w700),
  ),
  const SizedBox(height: 8),
  for (final spec in RichProfileModel.supportedPlatforms) ...[
    TextField(
      controller: controllers[spec.key],
      decoration: InputDecoration(
        labelText: spec.label,
        hintText: spec.placeholder,
        prefixIcon: Icon(_platformIcon(spec.key)),
      ),
    ),
    const SizedBox(height: 8),
  ],
  ];
}
