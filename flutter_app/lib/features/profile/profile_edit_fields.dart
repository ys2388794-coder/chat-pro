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


/// The favourites block: artists, books, authors, and the songs list with its
/// add dialog and its delete buttons.
///
/// It mutates the same list it is given and then asks for a rebuild, which is
/// what the sheet's own setSheetState did. The save path is not here.
List<Widget> _profileFavoritesFields({
  required BuildContext context,
  required TextEditingController artistsCtrl,
  required TextEditingController booksCtrl,
  required TextEditingController authorsCtrl,
  required List<FavoriteSong> songs,
  required VoidCallback onChanged,
}) {
  return [
  const SizedBox(height: 14),
  const Text(
    'Interactive Favorites Showcase',
    style: TextStyle(fontWeight: FontWeight.w700),
  ),
  const SizedBox(height: 8),
  TextField(
    controller: artistsCtrl,
    decoration: const InputDecoration(
      labelText: 'Favorite Artists (comma separated)',
    ),
  ),
  const SizedBox(height: 8),
  TextField(
    controller: booksCtrl,
    decoration: const InputDecoration(
      labelText: 'Favorite Books (comma separated)',
    ),
  ),
  const SizedBox(height: 8),
  TextField(
    controller: authorsCtrl,
    decoration: const InputDecoration(
      labelText: 'Favorite Authors (comma separated)',
    ),
  ),
  const SizedBox(height: 10),
  Row(
    children: [
      const Expanded(
        child: Text(
          'Favorite Songs (Spotify / YouTube)',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      TextButton.icon(
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add Song'),
        onPressed: () async {
          final tCtrl = TextEditingController();
          final aCtrl = TextEditingController();
          final uCtrl = TextEditingController();
          await showDialog<void>(
            context: context,
            builder: (dCtx) => AlertDialog(
              title: const Text('Add Favorite Song'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: tCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Song Title',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: aCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Artist',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: uCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Spotify or YouTube URL (optional)',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (tCtrl.text.trim().isNotEmpty) {
                      {
                        songs.add(
                          FavoriteSong(
                            title: tCtrl.text.trim(),
                            artist: aCtrl.text.trim(),
                            spotifyUrl:
                                uCtrl.text.contains('spotify')
                                ? uCtrl.text.trim()
                                : '',
                            youtubeUrl:
                                !uCtrl.text.contains('spotify')
                                ? uCtrl.text.trim()
                                : '',
                          ),
                        );
                      }
                      onChanged();
                    }
                    Navigator.of(dCtx).pop();
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
          );
        },
      ),
    ],
  ),
  for (var idx = 0; idx < songs.length; idx++)
    ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.music_note_rounded),
      title: Text(songs[idx].title),
      subtitle: Text(songs[idx].artist),
      trailing: IconButton(
        icon: const Icon(
          Icons.delete_outline_rounded,
          size: 18,
        ),
        onPressed: () =>
            () { songs.removeAt(idx); onChanged(); }(),
      ),
    ),
  ];
}
