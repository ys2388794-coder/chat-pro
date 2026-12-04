import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_backdrop.dart';
import 'glass_settings.dart';

/// Hosts the glass pipeline for the whole app.
///
/// Without a [GlassBackdropScope] above them, every [LiquidGlassSurface] finds
/// no controller and paints flat Material 3, and the reduce-effects switch and
/// the quality tiers have nothing to act on. One host in the app builder fixes
/// both, and keeps the wallpaper it samples identical to the app background.
class GlassHost extends ConsumerWidget {
  const GlassHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(glassSettingsProvider);
    return GlassBackdropScope(
      controller: controller,
      wallpaper: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
      content: child,
    );
  }
}
