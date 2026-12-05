import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart'
    show HapticFeedback, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/dark_trust.dart';

/// Shared components for the Dark Trust identity.
///
/// Geometry follows the reference sheets: 44/22 tracks with a 36/18 thumb,
/// 36/12 squircle tiles, 3px rings with round caps, 6px typing dots 5px apart,
/// a 56/28 glass dock, a 48/24 composer. Every control draws at those sizes and
/// keeps a 48dp tap area, which is the Android minimum and larger than several
/// of the reference drawings.
class DarkTrustPressScale extends StatefulWidget {
  const DarkTrustPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<DarkTrustPressScale> createState() => _DarkTrustPressScaleState();
}

class _DarkTrustPressScaleState extends State<DarkTrustPressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.lightImpact();
            }
          : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Rounded card: 18 radius, surface fill, 10% hairline, 16 padding.
class DarkTrustCard extends StatelessWidget {
  const DarkTrustCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: DarkTrust.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: DarkTrust.hairline),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return DarkTrustPressScale(
      onTap: onTap,
      child: content,
    );
  }
}

/// Segmented control: 44 track, 4 padding, 36/18 thumb sliding in 240ms.
class DarkTrustSegmentedControl extends StatefulWidget {
  const DarkTrustSegmentedControl({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<DarkTrustSegmentedControl> createState() =>
      _DarkTrustSegmentedControlState();
}

class _DarkTrustSegmentedControlState extends State<DarkTrustSegmentedControl> {
  int? _focusedIndex;

  @override
  Widget build(BuildContext context) {
    final count = widget.labels.length;
    return SizedBox(
      height: DarkTrust.minTapTarget,
      child: Center(
        child: Container(
          height: 44,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: DarkTrust.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: DarkTrust.hairlineSoft),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final segment = constraints.maxWidth / count;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    // Mirrored by hand: the thumb follows the same direction
                    // the labels flow in, so Arabic puts it on the right.
                    left: Directionality.of(context) == TextDirection.rtl
                        ? segment * (count - 1 - widget.index)
                        : segment * widget.index,
                    top: 0,
                    width: segment,
                    height: 36,
                    child: Container(
                      decoration: BoxDecoration(
                        color: DarkTrust.accent,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: DarkTrust.accentGlow,
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == widget.index,
                            label: widget.labels[i],
                            child: FocusableActionDetector(
                              onShowFocusHighlight: (hasFocus) => setState(() {
                                if (hasFocus) {
                                  _focusedIndex = i;
                                } else if (_focusedIndex == i) {
                                  _focusedIndex = null;
                                }
                              }),
                              shortcuts: const {
                                SingleActivator(LogicalKeyboardKey.enter):
                                    ActivateIntent(),
                                SingleActivator(LogicalKeyboardKey.space):
                                    ActivateIntent(),
                              },
                              actions: {
                                ActivateIntent: CallbackAction<ActivateIntent>(
                                  onInvoke: (_) {
                                    if (i != widget.index) {
                                      HapticFeedback.selectionClick();
                                      widget.onChanged(i);
                                    }
                                    return null;
                                  },
                                ),
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (i == widget.index) return;
                                  HapticFeedback.selectionClick();
                                  widget.onChanged(i);
                                },
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        width: 2,
                                        // On the accent thumb an accent ring
                                        // would vanish, so the ring flips to
                                        // the canvas colour there.
                                        color: _focusedIndex != i
                                            ? Colors.transparent
                                            : (i == widget.index
                                                ? DarkTrust.canvas
                                                : DarkTrust.accent),
                                      ),
                                    ),
                                    child: AnimatedDefaultTextStyle(
                                      duration:
                                          const Duration(milliseconds: 240),
                                      style: TextStyle(
                                        fontSize: 14,
                                        // The bundled faces stop at Medium, so
                                        // w600 would be a faked bold.
                                        fontWeight: FontWeight.w500,
                                        color: i == widget.index
                                            ? DarkTrust.canvas
                                            : DarkTrust.textSecondary,
                                      ),
                                      child: Text(widget.labels[i]),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 36/12 squircle check tile inside a 48dp tap area.
class DarkTrustCheckTile extends StatelessWidget {
  const DarkTrustCheckTile({
    super.key,
    required this.checked,
    this.onChanged,
    this.semanticLabel,
  });

  final bool checked;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: checked ? DarkTrust.accent : DarkTrust.surface,
        borderRadius: BorderRadius.circular(12),
        border: checked ? null : Border.all(color: DarkTrust.hairline),
        boxShadow: checked
            ? const [
                BoxShadow(color: DarkTrust.accentGlow, blurRadius: 10),
              ]
            : null,
      ),
      child: Icon(
        Icons.check_rounded,
        size: 18,
        color: checked ? DarkTrust.canvas : DarkTrust.textMuted,
      ),
    );

    return Semantics(
      checked: checked,
      label: semanticLabel,
      child: SizedBox(
        width: DarkTrust.minTapTarget,
        height: DarkTrust.minTapTarget,
        child: Center(
          child: DarkTrustPressScale(
            onTap: onChanged == null ? null : () => onChanged!(!checked),
            child: tile,
          ),
        ),
      ),
    );
  }
}

/// 3px progress ring with round caps, determinate or indeterminate.
class DarkTrustProgressRing extends StatefulWidget {
  const DarkTrustProgressRing({
    super.key,
    this.value,
    this.size = 28,
    this.strokeWidth = 3,
    this.color = DarkTrust.accent,
  });

  final double? value;
  final double size;
  final double strokeWidth;
  final Color color;

  @override
  State<DarkTrustProgressRing> createState() => _DarkTrustProgressRingState();
}

class _DarkTrustProgressRingState extends State<DarkTrustProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.value == null) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant DarkTrustProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == null && !_controller.isAnimating) {
      _controller.repeat();
    } else if (widget.value != null && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final value = widget.value ?? _controller.value;
          return CustomPaint(
            painter: _RingPainter(
              progress: value,
              strokeWidth: widget.strokeWidth,
              color: widget.color,
              indeterminate: widget.value == null,
            ),
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.indeterminate,
  });

  final double progress;
  final double strokeWidth;
  final Color color;
  final bool indeterminate;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = DarkTrust.hairline;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;

    canvas.drawCircle(center, radius, track);

    if (indeterminate) {
      const sweep = math.pi * 0.9;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        progress * 2 * math.pi,
        sweep,
        false,
        arc,
      );
    } else {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        arc,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress ||
      old.strokeWidth != strokeWidth ||
      old.color != color ||
      old.indeterminate != indeterminate;
}

/// Three 6px dots, 5px apart, 900ms loop with a 150ms phase offset.
class DarkTrustTypingDots extends StatefulWidget {
  const DarkTrustTypingDots({super.key, this.color = DarkTrust.accent});

  final Color color;

  @override
  State<DarkTrustTypingDots> createState() => _DarkTrustTypingDotsState();
}

class _DarkTrustTypingDotsState extends State<DarkTrustTypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Transform.translate(
                offset: Offset(0, _offsetFor(i)),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: widget.color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  double _offsetFor(int index) {
    final phase = (_controller.value + index * (150 / 900)) % 1.0;
    return -4 * math.sin(phase * math.pi * 2) * 0.5 - 2 * math.sin(phase * math.pi);
  }
}

/// Floating glass dock: 56 high, 28 radius, 16 blur, 82% surface fill.
class DarkTrustGlassDock extends StatelessWidget {
  const DarkTrustGlassDock({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.sideMargin = 48,
    this.bottomMargin = 16,
  });

  final List<Widget> items;
  final int index;
  final ValueChanged<int> onChanged;
  final double sideMargin;
  final double bottomMargin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(sideMargin, 0, sideMargin, bottomMargin),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: DarkTrust.surface.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: DarkTrust.hairline),
            ),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconTheme.merge(
                              data: IconThemeData(
                                size: 22,
                                color: i == index
                                    ? DarkTrust.accent
                                    : DarkTrust.textSecondary,
                              ),
                              child: items[i],
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                color: i == index
                                    ? DarkTrust.accent
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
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

/// Composer: 48 minimum height, 24 radius, 16 blur, 36 send.
class DarkTrustComposer extends StatelessWidget {
  const DarkTrustComposer({
    super.key,
    required this.controller,
    this.hintText = 'Message',
    this.onSend,
    this.onAttach,
    this.focusNode,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback? onSend;
  final VoidCallback? onAttach;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: DarkTrust.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: DarkTrust.hairline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _ComposerButton(
                onTap: onAttach,
                child: const Icon(Icons.add_rounded,
                    size: 18, color: DarkTrust.text),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 5,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 21 / 15,
                    color: DarkTrust.text,
                  ),
                  cursorColor: DarkTrust.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: hintText,
                    hintStyle: const TextStyle(
                      fontSize: 15,
                      color: DarkTrust.textMuted,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Semantics(
                  button: true,
                  label: 'Send',
                  child: DarkTrustPressScale(
                    onTap: onSend,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: DarkTrust.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.arrow_upward_rounded,
                          size: 18, color: DarkTrust.canvas),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposerButton extends StatelessWidget {
  const _ComposerButton({this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: DarkTrust.minTapTarget,
      height: DarkTrust.minTapTarget,
      child: Center(
        child: DarkTrustPressScale(
          onTap: onTap,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: DarkTrust.canvas,
              borderRadius: BorderRadius.circular(10),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

enum DarkTrustBannerType { warning, verified }

/// Inline banner: 12 radius, 14% tint, matching border.
class DarkTrustBanner extends StatelessWidget {
  const DarkTrustBanner({
    super.key,
    required this.message,
    this.type = DarkTrustBannerType.warning,
    this.onTap,
  });

  final String message;
  final DarkTrustBannerType type;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final warning = type == DarkTrustBannerType.warning;
    final color = warning ? DarkTrust.danger : DarkTrust.accent;
    final fill = warning ? DarkTrust.dangerTint : const Color(0x2400D1A9);
    return DarkTrustPressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color),
        ),
        child: Row(
          children: [
            Icon(
              warning
                  ? Icons.error_outline_rounded
                  : Icons.verified_user_outlined,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13, height: 18 / 13, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Message bubble: 20 radius with a 4px tail corner, 76% max width.
class DarkTrustMessageBubble extends StatelessWidget {
  const DarkTrustMessageBubble({
    super.key,
    required this.text,
    this.outgoing = false,
    this.timestamp,
    this.onTap,
  });

  final String text;
  final bool outgoing;
  final String? timestamp;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(outgoing ? 20 : 4),
      bottomRight: Radius.circular(outgoing ? 4 : 20),
    );

    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width * 0.76),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: DarkTrust.surface,
            borderRadius: radius,
            border: Border.all(
              color: outgoing
                  ? DarkTrust.accent.withValues(alpha: 0.55)
                  : DarkTrust.hairlineSoft,
            ),
            gradient: outgoing
                ? const RadialGradient(
                    center: Alignment.bottomRight,
                    radius: 1.1,
                    colors: [DarkTrust.accentGlow, Color(0x00101418)],
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment:
                outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: const TextStyle(
                  fontSize: 15,
                  height: 21 / 15,
                  color: DarkTrust.text,
                ),
              ),
              if (timestamp != null) ...[
                const SizedBox(height: 4),
                Text(
                  timestamp!,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 14 / 11,
                    color: DarkTrust.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Discovery empty state: concentric rings around a 64px hub with 18 radius.
class DarkTrustOrbitalEmpty extends StatelessWidget {
  const DarkTrustOrbitalEmpty({
    super.key,
    this.size = 220,
    this.icon = Icons.forum_outlined,
  });

  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _OrbitalPainter(),
        child: Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: DarkTrust.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: DarkTrust.accent),
            ),
            child: Icon(icon, size: 28, color: DarkTrust.accent),
          ),
        ),
      ),
    );
  }
}

class _OrbitalPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = DarkTrust.hairline;
    for (final f in [0.32, 0.48, 0.64]) {
      canvas.drawCircle(center, size.shortestSide * f * 0.5, paint);
    }
    final slot = Paint()..color = DarkTrust.surface;
    final slotRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = DarkTrust.hairline;
    for (var i = 0; i < 8; i++) {
      final angle = (math.pi * 2 / 8) * i;
      final r = size.shortestSide * 0.32;
      final c = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      canvas.drawCircle(c, 10, slot);
      canvas.drawCircle(c, 10, slotRim);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
