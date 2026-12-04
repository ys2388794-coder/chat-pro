import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'glass_backdrop.dart';
import 'glass_tier.dart';
import 'glass_tokens.dart';
import 'liquid_glass_surface.dart';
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
  });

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
  final FocusNode _focus = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (_focus.hasFocus != _focused) setState(() => _focused = _focus.hasFocus);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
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
      onSend: widget.onSend,
      focusNode: _focus,
      grouped: !flat,
    );
    final pill = GlassNavPill(
      items: widget.items,
      selectedIndex: widget.selectedIndex,
      onSelected: widget.onSelected,
      grouped: !flat,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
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
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    height: _focused ? 2 : 12,
                  ),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: pill),
                ],
              ),
            ),
          ),
      ],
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
                ar ? 'FakeGlass — بدون انكسار' : 'FakeGlass — no refraction',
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

/// Floating bottom navigation pill. Items are laid out with directional
/// semantics, so the order mirrors automatically in RTL.
class GlassNavPill extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LiquidGlassSurface(
      borderRadius: 28,
      grouped: grouped,
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selectedIndex,
                label: items[i].label,
                // Concentric rule: 28 - 8 = 20 inside the pill.
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(GlassTokens.nestedRadius(28, 8)),
                  child: InkResponse(
                    onTap: () => onSelected(i),
                    radius: GlassTokens.nestedRadius(28, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(items[i].icon,
                            color: i == selectedIndex
                                ? scheme.primary
                                : scheme.onSurface.withValues(alpha: 0.75)),
                        const SizedBox(height: 2),
                        Text(items[i].label,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontWeight:
                                    i == selectedIndex ? FontWeight.w700 : FontWeight.w500,
                                color: i == selectedIndex
                                    ? scheme.primary
                                    : scheme.onSurface.withValues(alpha: 0.8))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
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
