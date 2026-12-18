import 'package:material_ui/material_ui.dart';

import '../theme/editorial_tokens.dart';

/// The four states every Chat Pro screen can be in, in one place.
///
/// Before this file each screen answered "what do I show while I wait, what do I
/// show when there is nothing, and what do I show when it breaks" for itself, so
/// the answers differed screen by screen. Now there is one enum and one
/// resolver, and a screen only supplies its own words and its own populated body.
///
/// Colours and measurements come from [EditorialTokens], so a state cannot drift
/// away from the screen it belongs to. Every state is a plain box: the host
/// decides what scrolls, so this can be dropped into a ListView child, an
/// Expanded, or a Column without nesting a second scroll view.
enum EditorialPhase {
  /// First load, or a refresh with nothing to show yet.
  loading,

  /// Loaded, and there is genuinely nothing. Never a stand-in row.
  empty,

  /// Loaded, with content.
  populated,

  /// The load failed. The only state that offers a way out.
  failure,
}

/// Decides the phase from the three facts a data screen already holds.
///
/// Order matters and is the same on every screen: a failure outranks an empty
/// payload, and a first load shows the skeleton rather than an empty line that
/// is about to be replaced a frame later.
EditorialPhase resolveEditorialPhase({
  required bool loading,
  required bool empty,
  Object? error,
}) {
  if (error != null) return EditorialPhase.failure;
  if (loading) return EditorialPhase.loading;
  if (empty) return EditorialPhase.empty;
  return EditorialPhase.populated;
}

/// Switches between the four states.
///
/// [headline], [body] and [actionLabel] are resolved by the screen, in the
/// screen's own words and its own language, exactly like every other string in
/// this app: this file invents no copy, and shows no count, name or size it was
/// not given.
class EditorialStateView extends StatelessWidget {
  const EditorialStateView({
    super.key,
    required this.phase,
    required this.populated,
    this.headline,
    this.body,
    this.actionLabel,
    this.onAction,
    this.failureHeadline,
    this.failureBody,
    this.emptyActionLabel,
    this.emptyAction,
    this.loadingRows = 6,
    this.loadingIsThread = false,
  });

  final EditorialPhase phase;
  final Widget populated;

  /// Empty and failure: the short headline.
  final String? headline;

  /// Empty and failure: one line of body. On failure this stays a plain
  /// sentence, never an exception string.
  final String? body;

  /// Failure: its own headline, because "no calls yet" is a lie when the load
  /// failed. Falls back to [headline] when the screen has only one.
  final String? failureHeadline;

  /// Failure: its own line of body, same rule.
  final String? failureBody;

  /// Failure: the retry control's label. Never used on the empty state, because
  /// "retry" is not what a screen with nothing in it should offer.
  final String? actionLabel;

  /// Empty: an optional action of its own, only where the screen has something
  /// genuinely useful to offer. Most screens leave this null.
  final String? emptyActionLabel;

  /// Empty: what [emptyActionLabel] runs. Falls back to [onAction], which is the
  /// retry, so a screen with one useful action passes only that.
  final VoidCallback? emptyAction;

  final VoidCallback? onAction;

  /// How many skeleton rows to draw while loading.
  final int loadingRows;

  /// A conversation loads as bubbles, not as rows with a title and a subtitle.
  final bool loadingIsThread;

  @override
  Widget build(BuildContext context) {
    switch (phase) {
      case EditorialPhase.loading:
        return loadingIsThread
            ? EditorialThreadSkeleton(rows: loadingRows)
            : EditorialRowSkeleton(rows: loadingRows);
      case EditorialPhase.empty:
        return EditorialStateMessage(
          headline: headline,
          body: body,
          actionLabel: emptyActionLabel,
          onAction: emptyActionLabel == null ? null : (emptyAction ?? onAction),
        );
      case EditorialPhase.failure:
        return EditorialStateMessage(
          headline: failureHeadline ?? headline,
          body: failureBody ?? body,
          actionLabel: actionLabel,
          onAction: onAction,
          accentAction: true,
        );
      case EditorialPhase.populated:
        return populated;
    }
  }
}

/// Empty and failure share one shape, because they are the same moment: a screen
/// with nothing to list. Only the accent on the action differs.
class EditorialStateMessage extends StatelessWidget {
  const EditorialStateMessage({
    super.key,
    this.headline,
    this.body,
    this.actionLabel,
    this.onAction,
    this.accentAction = false,
  });

  final String? headline;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool accentAction;

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        EditorialTokens.rowPaddingH,
        40,
        EditorialTokens.rowPaddingH,
        40,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (headline != null)
            Text(
              headline!,
              style: TextStyle(
                fontSize: 26,
                height: 1.15,
                fontWeight: FontWeight.w300,
                letterSpacing: -0.6,
                color: tokens.ink,
              ),
            ),
          if (body != null) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                body!,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.45,
                  color: tokens.inkFaint,
                ),
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            EditorialStateAction(
              label: actionLabel!,
              onTap: onAction!,
              accent: accentAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// The one control an empty or failed screen offers.
///
/// Small caps at w500, and a real 48dp target: the label sits in a box that is at
/// least 48 tall and 48 wide, and the whole box takes the tap.
class EditorialStateAction extends StatelessWidget {
  const EditorialStateAction({
    super.key,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    // Arabic is cursive: the tracking the caps style uses pulls the joins apart,
    // so it is applied for Latin only.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 2),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: EditorialTokens.datelineSize,
              letterSpacing: rtl ? 0 : 1.8,
              fontWeight: FontWeight.w500,
              color: accent ? tokens.accent : tokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Loading for a list: bars where a row puts its title and subtitle, at the same
/// padding and over the same hairline. No avatar, because Editorial rows have
/// none, and no spinner, because a spinner makes the screen jump when rows land.
class EditorialRowSkeleton extends StatefulWidget {
  const EditorialRowSkeleton({
    super.key,
    this.rows = 6,
    this.inset = EditorialTokens.rowPaddingH,
  });

  final int rows;

  /// Left and right gutter. Defaults to the editorial row gutter so the bones
  /// land on the same text edge as the rows that replace them; a screen whose
  /// own rows sit on a different gutter passes its own value.
  final double inset;

  @override
  State<EditorialRowSkeleton> createState() => _EditorialRowSkeletonState();
}

class _EditorialRowSkeletonState extends State<EditorialRowSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final bone = tokens.ink.withValues(
            alpha: 0.05 + (0.03 * _pulse.value),
          );
          // Both columns stretch: without it the bars shrink to their own
          // intrinsic width and the row centres itself, which puts the bones
          // ~84pt in from the gutter instead of on it.
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < widget.rows; i++)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        widget.inset,
                        16,
                        widget.inset - 8,
                        16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SkeletonBar(
                            colour: bone,
                            widthFactor: i.isEven ? 0.52 : 0.42,
                            height: 12,
                          ),
                          const SizedBox(height: 9),
                          _SkeletonBar(
                            colour: bone,
                            widthFactor: i.isEven ? 0.30 : 0.36,
                            height: 9,
                          ),
                        ],
                      ),
                    ),
                    _EditorialRule(tokens: tokens),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Loading for a conversation: bubbles at the thread's own measure, alternating
/// sides, with the delivery label's slot left empty. No words: a skeleton is the
/// one place where inventing text would be most tempting and most wrong.
class EditorialThreadSkeleton extends StatefulWidget {
  const EditorialThreadSkeleton({super.key, this.rows = 6});

  final int rows;

  @override
  State<EditorialThreadSkeleton> createState() =>
      _EditorialThreadSkeletonState();
}

class _EditorialThreadSkeletonState extends State<EditorialThreadSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  /// width factor, height, mine (1 = trailing side, 0 = leading side).
  static const List<List<double>> _bubbles = [
    [0.94, 44, 0],
    [0.72, 32, 0],
    [0.84, 56, 1],
    [0.60, 32, 1],
    [1.0, 44, 0],
    [0.52, 32, 1],
  ];

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    final bubbles = _bubbles.take(widget.rows).toList();
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final bone = tokens.ink.withValues(
            alpha: 0.05 + (0.03 * _pulse.value),
          );
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              EditorialTokens.rowPaddingH,
              18,
              EditorialTokens.rowPaddingH,
              18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final b in bubbles)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(bottom: 20),
                    child: Align(
                      alignment: b[2] == 1
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: FractionallySizedBox(
                          alignment: b[2] == 1
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          widthFactor: b[0],
                          child: _SkeletonBar(
                            colour: bone,
                            widthFactor: 1,
                            height: b[1],
                            radius: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.colour,
    required this.widthFactor,
    required this.height,
    this.radius = 3,
  });

  final Color colour;
  final double widthFactor;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: colour,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

/// The hairline under a row: rule ink at 20%, half a point, inset to the row text.
class _EditorialRule extends StatelessWidget {
  const _EditorialRule({required this.tokens});

  final EditorialTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: EditorialTokens.dividerThickness,
      margin: const EdgeInsetsDirectional.symmetric(
        horizontal: EditorialTokens.dividerInset,
      ),
      color: tokens.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
    );
  }
}
