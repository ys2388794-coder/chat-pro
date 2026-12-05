import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'glass_backdrop.dart';
import 'glass_tier.dart';
import 'glass_tokens.dart';
import 'liquid_glass_surface.dart';
import 'motion_spec.dart';
import 'package_glass_surface.dart';

bool _isArabic(BuildContext c) => Localizations.localeOf(c).languageCode == 'ar';

/// One shared glass layer for all of the bottom chrome, so the whole dock costs
/// a single backdrop sample. Used by the tab shell, which owns the input field
/// and the send action itself.
///
/// The shapes melt when they come within [blend] logical pixels of each other,
/// which is why the gap between the bar and the pill closes to 2 px while the
/// message field has focus: they join like drops of water, as in the reel.
class GlassDockLayer extends StatelessWidget {
  const GlassDockLayer({super.key, required this.child, required this.brightness});

  final Widget child;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return LiquidGlassLayer(
      settings: reelGlassSettings(brightness),
      defaultAppearance: glassAppearance(tokens: tokens, brightness: brightness),
      child: child,
    );
  }
}

/// Bottom chrome: the message input bar and the nav pill, in one glass layer
/// and one blend group so the two shapes melt into each other when they meet.
class GlassDock extends StatefulWidget {
  const GlassDock({
    super.key,
    required this.textController,
    required this.hint,
    required this.onSend,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.focusNode,
  });

  /// Optional host-owned focus node, so a prompt row can focus the composer.
  final FocusNode? focusNode;

  final TextEditingController textController;
  final String hint;
  final VoidCallback onSend;
  final List<({IconData icon, String label})> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<GlassDock> createState() => _GlassDockState();
}

class _GlassDockState extends State<GlassDock> {
  late FocusNode _focus;
  late bool _ownsFocus;
  bool _focused = false;
  bool _anticipating = false;
  bool _sent = false;
  Timer? _anticipation;
  Timer? _sentTimer;

  @override
  void initState() {
    super.initState();
    _ownsFocus = widget.focusNode == null;
    _focus = widget.focusNode ?? FocusNode();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    final focused = _focus.hasFocus;
    _anticipation?.cancel();
    if (focused) {
      // Anticipation: the bar lifts before it drops into the pill.
      setState(() => _anticipating = true);
      _anticipation = Timer(MotionSpec.anticipation, () {
        if (!mounted || !_focus.hasFocus) return;
        setState(() {
          _anticipating = false;
          _focused = true;
        });
      });
    } else {
      setState(() {
        _anticipating = false;
        _focused = false;
      });
    }
  }

  /// Peak-end: the confirmation after send is the one deliberate peak. The
  /// send button itself stays animation-free (frequency of use).
  void _handleSend() {
    widget.onSend();
    setState(() => _sent = true);
    _sentTimer?.cancel();
    _sentTimer = Timer(MotionSpec.peakIn + MotionSpec.peakHold, () {
      if (mounted) setState(() => _sent = false);
    });
  }

  /// 12 px at rest, 14 px on the wind-up, 2 px once the field holds focus.
  double get _gap => _anticipating
      ? 12 + MotionSpec.anticipationLift
      : (_focused ? 2 : 12);

  @override
  void dispose() {
    _anticipation?.cancel();
    _sentTimer?.cancel();
    _focus.removeListener(_onFocus);
    if (_ownsFocus) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = GlassBackdropScope.maybeOf(context)?.controller;
    final brightness = Theme.of(context).brightness;
    final flat = controller == null ||
        controller.reduceEffects ||
        controller.tier == GlassTier.staticTexture;

    final bar = GlassInputBar(
      textController: widget.textController,
      hint: widget.hint,
      onSend: _handleSend,
      focusNode: _focus,
      grouped: !flat,
    );
    final pill = GlassNavPill(
      items: widget.items,
      selectedIndex: widget.selectedIndex,
      onSelected: widget.onSelected,
      grouped: !flat,
    );

    final dock = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (controller != null) GlassFallbackChip(controller: controller),
        if (flat) ...[
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: bar),
          const SizedBox(height: 10),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: pill),
        ] else
          GlassDockLayer(
            brightness: brightness,
            child: LiquidGlassBlendGroup(
              blend: 8,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: bar),
                  // Rubber banding and slow in slow out from MotionSpec, plus a
                  // one-beat stagger so the pill answers after the bar.
                  AnimatedContainer(
                    duration: _anticipating
                        ? MotionSpec.anticipation
                        : MotionSpec.staggered(1, MotionSpec.melt),
                    curve: MotionSpec.meltCurve,
                    height: _gap,
                  ),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: pill),
                ],
              ),
            ),
          ),
      ],
    );

    // The confirmation sits on the bar's top edge, not over a list row.
    // The dock is always bottom-anchored chrome: in the app it is the host's
    // overlay, but a bare parent must not be able to stretch it.
    return Align(
      alignment: AlignmentDirectional.bottomCenter,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          dock,
          Positioned(top: -15, child: SendConfirmation(visible: _sent)),
        ],
      ),
    );
  }
}

/// Says plainly when the package is drawing FakeGlass, which has no refraction,
/// so a downgraded device is never a guess.
class GlassFallbackChip extends StatelessWidget {
  const GlassFallbackChip({super.key, required this.controller});

  final GlassController controller;

  @override
  Widget build(BuildContext context) {
    final ar = _isArabic(context);
    return ValueListenableBuilder<bool?>(
      valueListenable: controller.realGlass,
      builder: (context, real, _) {
        if (real != false) return const SizedBox(height: 8);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xCC8C2F1E),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                ar ? 'FakeGlass - بدون انكسار' : 'FakeGlass - no refraction',
                style: const TextStyle(
                  color: Color(0xFFFFF3E8),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The peak: a short confirmation right after send.
///
/// It is the only generous beat in the app, and it is deliberately not on the
/// button, which never animates.
class SendConfirmation extends StatelessWidget {
  const SendConfirmation({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final ar = _isArabic(context);
    final scheme = Theme.of(context).colorScheme;
    final duration = visible ? MotionSpec.peakIn : MotionSpec.peakOut;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: MotionSpec.peakCurve,
        child: AnimatedSlide(
          offset: Offset(0, visible ? 0 : 0.4),
          duration: duration,
          curve: MotionSpec.peakCurve,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, size: 16, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      ar ? 'تم الإرسال' : 'Sent',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Message input/send bar.
///
/// Two shapes: the real chat composer (own text field, attachment row, camera
/// and the send button beside it) and the dock's compact bar. Both render the
/// same glass; the extra widgets are optional so the composer keeps its
/// behaviour while the dock stays a single line.
class GlassInputBar extends StatelessWidget {
  const GlassInputBar({
    super.key,
    this.textController,
    this.hint,
    this.onSend,
    this.focusNode,
    this.grouped = false,
    this.minLines = 1,
    this.maxLines = 4,
    this.textInputAction,
    this.leading,
    this.trailing = const [],
    this.showSendButton = true,
    this.child,
  });

  final TextEditingController? textController;
  final String? hint;
  final VoidCallback? onSend;
  final FocusNode? focusNode;
  final bool grouped;
  final int minLines;
  final int maxLines;
  final TextInputAction? textInputAction;
  final Widget? leading;
  final List<Widget> trailing;
  final bool showSendButton;

  /// Extra content below the field (reply preview, recording row, ...).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final extra = child;
    final hasExtra = extra != null && extra is! SizedBox;
    return LiquidGlassSurface(
      borderRadius: 28,
      grouped: grouped,
      padding: EdgeInsetsDirectional.fromSTEB(textController == null ? 16 : 2, 6, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasExtra) extra,
          Row(
            children: [
              if (leading != null) leading!,
              if (textController != null)
                Expanded(
                  child: TextField(
                    controller: textController,
                    focusNode: focusNode,
                    minLines: minLines,
                    maxLines: maxLines,
                    textInputAction: textInputAction,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: hint,
                    ),
                  ),
                )
              else
                Expanded(child: Text(hint ?? '')),
              ...trailing,
              if (showSendButton && textController != null)
                IconButton.filled(
                  onPressed: onSend,
                  icon: const Icon(Icons.send_rounded),
                  // Concentric rule: 28 bar radius - 8 side padding - 6
                  // vertical = 14 inside the bar, floored at half the parent.
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        GlassTokens.nestedRadius(28, 14),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Height of the dock's nav pill. The pill paints at exactly this height.
const double kGlassNavPillHeight = 64;

/// Vertical footprint of the bottom dock above the safe area: the nav pill, the
/// 14pt gap this shell leaves under it, and the 8pt slot the fallback chip
/// keeps when real glass is on. A screen that floats a control near the bottom
/// insets by this much so the dock never paints over it.
const double kGlassDockClearance = kGlassNavPillHeight + 14 + 8;

/// Bottom safe-area inset in logical pixels, read from the view rather than
/// MediaQuery: the shell strips bottom padding from the tab content so the dock
/// can sample the page behind it, and a floating control still has to clear it.
double viewBottomInset(BuildContext context) {
  final view = View.of(context);
  return view.padding.bottom / view.devicePixelRatio;
}

/// Floating bottom navigation pill. Items are laid out with directional
/// semantics, so the order mirrors automatically in RTL.
///
/// The selection travels between items along a short arc instead of popping in
/// place, and it grows out of the item that was tapped. A second tap retargets
/// a travel that is still in flight, so nothing queues.
class GlassNavPill extends StatefulWidget {
  const GlassNavPill({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.grouped = false,
  });

  final List<({IconData icon, String label})> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool grouped;

  @override
  State<GlassNavPill> createState() => _GlassNavPillState();
}

class _GlassNavPillState extends State<GlassNavPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _travel =
      AnimationController(vsync: this, duration: MotionSpec.select);
  late double _from = widget.selectedIndex.toDouble();
  late double _to = widget.selectedIndex.toDouble();

  @override
  void didUpdateWidget(GlassNavPill old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex) {
      // Start from wherever the highlight is right now.
      _from = _position;
      _to = widget.selectedIndex.toDouble();
      _travel.forward(from: 0);
    }
  }

  double get _position {
    final eased = MotionSpec.selectCurve.transform(_travel.value.clamp(0.0, 1.0));
    return _from + (_to - _from) * eased;
  }

  @override
  void dispose() {
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LiquidGlassSurface(
      borderRadius: 28,
      grouped: widget.grouped,
      height: kGlassNavPillHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = widget.items.length;
          final itemWidth = constraints.maxWidth / count;
          final rtl = Directionality.of(context) == TextDirection.rtl;
          return AnimatedBuilder(
            animation: _travel,
            builder: (context, _) {
              final t = _travel.value.clamp(0.0, 1.0);
              final distance = (_to - _from).abs() * itemWidth;
              // Arcs: the highlight bows along its travel instead of sliding on
              // a straight line.
              final lift = math.sin(math.pi * t) * distance * MotionSpec.arcBow;
              final center = (_position + 0.5) * itemWidth;
              final left =
                  (rtl ? constraints.maxWidth - center : center) - itemWidth / 2;
              // The pill is a rounded surface; an unclipped highlight paints
              // over the 28px end caps and, mid-arc, above the top edge. Clip
              // to the same radius and keep the travelling rect inside.
              return ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(
                children: [
                  Positioned(
                    key: const ValueKey('nav-highlight'),
                    // The travel curve overshoots its target, so mid-arc the
                    // rect can pass the pill's end. Keep it inside too.
                    left: (left + 6).clamp(
                        0.0,
                        math.max(0.0,
                            constraints.maxWidth - math.max(0.0, itemWidth - 12) - 6)),
                    top: (8 - lift).clamp(0.0, 16.0),
                    width: math.max(0, itemWidth - 12),
                    height: 48,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.09),
                        borderRadius:
                            BorderRadius.circular(GlassTokens.nestedRadius(28, 14)),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == widget.selectedIndex,
                              label: widget.items[i].label,
                              // The ripple needs a Material ancestor; the glass
                              // shapes are not Material, so provide a
                              // transparent one instead of inheriting the page.
                              child: Material(
                                type: MaterialType.transparency,
                                // Concentric rule: 28 - 8 = 20 inside the pill.
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                      GlassTokens.nestedRadius(28, 8)),
                                  child: InkResponse(
                                    onTap: () => widget.onSelected(i),
                                    radius: GlassTokens.nestedRadius(28, 8),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(widget.items[i].icon,
                                            color: i == widget.selectedIndex
                                                ? scheme.primary
                                                : scheme.onSurface
                                                    .withValues(alpha: 0.75)),
                                        const SizedBox(height: 2),
                                        Text(
                                          widget.items[i].label,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontWeight: i == widget.selectedIndex
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: i == widget.selectedIndex
                                                    ? scheme.primary
                                                    : scheme.onSurface
                                                        .withValues(alpha: 0.8),
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The settings row for "Reduce visual effects". Kept configurable so the
/// settings screen can pass its own labels.
class ReduceEffectsTile extends StatelessWidget {
  const ReduceEffectsTile({
    super.key,
    required this.controller,
    this.titleEn = 'Reduce visual effects',
    this.titleAr = 'تقليل المؤثرات البصرية',
    this.subtitleEn = 'Use flat Material 3 surfaces instead of liquid glass',
    this.subtitleAr = 'أسطح مسطحة بتصميم Material 3 بدلًا من الزجاج السائل',
  });

  final GlassController controller;
  final String titleEn;
  final String titleAr;
  final String subtitleEn;
  final String subtitleAr;

  @override
  Widget build(BuildContext context) {
    final ar = _isArabic(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.blur_on_rounded),
        title: Text(ar ? titleAr : titleEn),
        subtitle: Text(ar ? subtitleAr : subtitleEn),
        value: controller.reduceEffects,
        onChanged: (v) => controller.reduceEffects = v,
      ),
    );
  }
}
