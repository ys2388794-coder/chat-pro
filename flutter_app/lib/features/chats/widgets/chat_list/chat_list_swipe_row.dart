import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/dark_trust.dart';
import 'chat_list_metrics.dart';

/// One action revealed behind a row. Drawn as a cell as tall as the row and
/// [ChatListMetrics.swipeActionWidth] wide, so the tap target is 72x72, above
/// the 48dp minimum.
class ChatListSwipeAction {
  const ChatListSwipeAction({
    required this.id,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  /// Stable id used for the widget key: `chat-swipe-<id>`.
  final String id;
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;
}

/// A row that slides toward its end edge to reveal [actions].
///
/// Direction follows the ambient text direction, so in Arabic the row slides
/// the other way. Screen readers get the same actions as custom semantics
/// actions, because a drag gesture is not reachable for them.
class ChatListSwipeRow extends StatefulWidget {
  const ChatListSwipeRow({
    super.key,
    required this.child,
    required this.actions,
    this.enabled = true,
  });

  final Widget child;
  final List<ChatListSwipeAction> actions;
  final bool enabled;

  @override
  State<ChatListSwipeRow> createState() => ChatListSwipeRowState();
}

class ChatListSwipeRowState extends State<ChatListSwipeRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  /// 0 closed, 1 fully open.
  double _open = 0;

  double get _extent => widget.actions.length * ChatListMetrics.swipeActionWidth;

  bool get isOpen => _open > 0.5;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void close() => _animateTo(0);

  void _animateTo(double target) {
    final from = _open;
    _ctrl
      ..stop()
      ..reset();
    final tween = Tween<double>(begin: from, end: target)
        .chain(CurveTween(curve: Curves.easeOut));
    void listener() => setState(() => _open = tween.evaluate(_ctrl));
    _ctrl.addListener(listener);
    _ctrl.forward().whenComplete(() => _ctrl.removeListener(listener));
  }

  @override
  void didUpdateWidget(ChatListSwipeRow old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _open != 0) {
      _ctrl.stop();
      _open = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.actions.isEmpty) return widget.child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Positive when the row travels toward the start edge to reveal actions
    // placed at the end edge.
    final sign = rtl ? 1.0 : -1.0;
    return Semantics(
      customSemanticsActions: {
        for (final a in widget.actions)
          CustomSemanticsAction(label: a.label): a.onPressed,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (d) {
          _ctrl.stop();
          setState(() {
            _open = (_open + (d.delta.dx * sign) / _extent).clamp(0.0, 1.0);
          });
        },
        onHorizontalDragEnd: (d) {
          final v = d.velocity.pixelsPerSecond.dx * sign;
          if (v > 300) {
            _animateTo(1);
          } else if (v < -300) {
            _animateTo(0);
          } else {
            _animateTo(_open > 0.4 ? 1 : 0);
          }
        },
        child: ClipRect(
          child: SizedBox(
            height: ChatListMetrics.rowHeight,
            child: Stack(
              children: [
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end: 0,
                  width: _extent,
                  child: Row(
                    children: [
                      for (final a in widget.actions)
                        _ActionCell(
                          action: a,
                          onDone: close,
                        ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(sign * _extent * _open, 0),
                    // While open, a tap on the row closes it instead of
                    // opening the chat underneath.
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _open > 0.05 ? close : null,
                      child: AbsorbPointer(
                        absorbing: _open > 0.05,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.action, required this.onDone});

  final ChatListSwipeAction action;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ChatListMetrics.swipeActionWidth,
      height: ChatListMetrics.rowHeight,
      child: Semantics(
        button: true,
        label: action.label,
        excludeSemantics: true,
        child: GestureDetector(
          key: Key('chat-swipe-${action.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            onDone();
            action.onPressed();
          },
          child: ColoredBox(
            color: DarkTrust.surface,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(action.icon, size: 22, color: action.color),
                const SizedBox(height: 4),
                Text(
                  action.label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 11, color: action.color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
