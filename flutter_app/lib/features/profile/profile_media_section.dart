part of 'profile_screen.dart';

/// The profile's own media: the stories highlights strip and the posts/stories
/// grid, with the legacy colour map it reads. It used the screen's state for
/// one thing only — which grid tab is showing — so that is now a value and a
/// callback, and the rest moved out unchanged.
Widget _ownMediaSection(
  BuildContext context,
  AppDatabase db,
  LocalAccount me,
  String gridTab,
  ValueChanged<String> onTabSelected,
) {
  return StreamBuilder<List<LocalStory>>(
    stream: db.socialDao.watchActiveStories(),
    builder: (context, snap) {
      final mine = (snap.data ?? [])
          .where((s) => s.authorUid == me.uid)
          .toList();
      final imageStories = mine
          .where((s) => s.localMediaPath != null)
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (mine.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Highlights',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: mine.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final s = mine[i];
                  return Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2.4),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          // Accent ring: two alpha steps of the one accent,
                          // never the old multi-hue story gradient.
                          gradient: LinearGradient(
                            colors: [
                              DarkTrust.accent,
                              DarkTrust.accentGlass,
                            ],
                            begin: Alignment.bottomLeft,
                            end: Alignment.topRight,
                          ),
                        ),
                        child: UserAvatar(
                          avatar: s.authorAvatar,
                          radius: 27,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHigh,
                          emojiSize: 24,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.mediaType == 'text' ? 'Status' : 'Story',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final tab in const [
                  ('posts', Icons.grid_view_rounded),
                  ('stories', Icons.auto_awesome_motion_rounded),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: Icon(tab.$2, size: 16),
                      label: Text(tab.$1 == 'posts' ? 'Posts' : 'Stories'),
                      selected: gridTab == tab.$1,
                      onSelected: (_) => onTabSelected(tab.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (gridTab == 'stories' && mine.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No active stories. Add one from the Stories tab!',
                ),
              ),
            )
          else if (gridTab == 'posts' && imageStories.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('Your photo posts will appear here.'),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: (gridTab == 'stories' ? mine : imageStories).length,
              itemBuilder: (_, i) {
                final s = (gridTab == 'stories' ? mine : imageStories)[i];
                if (s.localMediaPath != null) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(s.localMediaPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Container(color: DarkTrust.surface),
                    ),
                  );
                }
                return Container(
                  decoration: BoxDecoration(
                    color: _hexToColor(s.bgColorHex),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: Text(
                      s.textContent,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: DarkTrust.text,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 16),
        ],
      );
    },
  );
}

/// Legacy rows stored the old indigo / green / red story colours. They are
/// mapped onto Dark Trust so no old palette shows up in the grid.
const Map<String, Color> _legacyStoryColors = {
  '#5B4BDB': DarkTrust.canvas,
  '#1E2433': DarkTrust.surface,
  '#00A884': DarkTrust.accent,
  '#E53935': DarkTrust.danger,
};

Color _hexToColor(String hex) {
  final legacy = _legacyStoryColors[hex.toUpperCase()];
  if (legacy != null) return legacy;
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return DarkTrust.accent;
}
