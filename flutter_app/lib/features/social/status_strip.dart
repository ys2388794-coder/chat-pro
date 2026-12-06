import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/editorial_tokens.dart';
import 'stories_screen.dart';
import 'story_viewer.dart';

/// The 24h statuses, as a strip that lives at the top of the Groups tab.
///
/// Statuses used to be a page of their own; they are now part of Groups, so
/// this is the whole surface: your own ring to post, then every active status
/// from someone you can see. Tapping a ring opens the shared viewer.
class StatusStrip extends ConsumerWidget {
  const StatusStrip({super.key});

  static const double ringSize = 58;
  static const double itemWidth = 78;
  static const double stripHeight = 98;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);
    final t = EditorialTokens.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        return StreamBuilder<List<LocalStory>>(
          stream: db.socialDao.watchActiveStories(),
          builder: (context, snap) {
            final stories = snap.data ?? const <LocalStory>[];
            final mine = me == null
                ? const <LocalStory>[]
                : stories.where((s) => s.authorUid == me.uid).toList();
            final others =
                stories.where((s) => me == null || s.authorUid != me.uid).toList();

            return SizedBox(
              height: stripHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: EditorialTokens.rowPaddingH,
                  vertical: 6,
                ),
                itemCount: 1 + others.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return _StatusRing(
                      label: ar ? 'حالتك' : 'Your status',
                      child: Center(
                        child: Icon(Icons.add_rounded, size: 26, color: t.ink),
                      ),
                      hasStory: mine.isNotEmpty,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const StoriesScreen()),
                      ),
                      accent: t.accent,
                      ink: t.ink,
                      ring: t.ruleInk,
                    );
                  }
                  final story = others[i - 1];
                  return _StatusRing(
                    label: story.authorName,
                    child: Center(
                      child: Text(story.authorAvatar, style: const TextStyle(fontSize: 26)),
                    ),
                    hasStory: true,
                    onTap: me == null
                        ? null
                        : () => openStoryViewer(context, ref, me, story),
                    accent: t.accent,
                    ink: t.ink,
                    ring: t.ruleInk,
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _StatusRing extends StatelessWidget {
  const _StatusRing({
    required this.label,
    required this.child,
    required this.hasStory,
    required this.onTap,
    required this.accent,
    required this.ink,
    required this.ring,
  });

  final String label;
  final Widget child;
  final bool hasStory;
  final VoidCallback? onTap;
  final Color accent;
  final Color ink;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: StatusStrip.itemWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: StatusStrip.ringSize,
                height: StatusStrip.ringSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ring,
                  border: Border.all(
                    color: hasStory ? accent : ring,
                    width: hasStory ? 2 : 1,
                  ),
                ),
                child: child,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, height: 1.2, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
