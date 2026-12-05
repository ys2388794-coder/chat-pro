import 'package:material_ui/material_ui.dart';

import '../../core/design/dark_trust_components.dart';
import '../../core/glass/glass_widgets.dart' show kGlassDockClearance, viewBottomInset;
import '../../core/theme/dark_trust.dart';

/// Gap between the top edge of the glass dock and the bottom of the button.
const double kCallsNewCallButtonGap = 24;

/// Diameter of the new-call button.
const double kCallsNewCallButtonSize = 56;

/// Distance from the bottom of the screen to the bottom of the new-call button.
///
/// The shell's dock is an overlay: it paints above the tab content, so
/// anything pinned to the bottom of the tab sits behind it. The dock occupies
/// [kGlassDockClearance] plus the device inset (read from the view, because
/// the shell strips bottom padding from the tab). The button goes above that
/// plus [kCallsNewCallButtonGap].
double callsNewCallButtonBottom(BuildContext context) =>
    kGlassDockClearance + viewBottomInset(context) + kCallsNewCallButtonGap - 8;

/// Round accent button that starts a new call. Place it in a [Stack] that
/// fills the tab; it positions itself above the dock.
class CallsNewCallButton extends StatelessWidget {
  const CallsNewCallButton({super.key, required this.onPressed, required this.tooltip});

  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return PositionedDirectional(
      end: 20,
      bottom: callsNewCallButtonBottom(context),
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Tooltip(
          message: tooltip,
          child: DarkTrustPressScale(
            onTap: onPressed,
            child: Container(
              key: const ValueKey('calls-new-call-button'),
              width: kCallsNewCallButtonSize,
              height: kCallsNewCallButtonSize,
              decoration: BoxDecoration(
                color: DarkTrust.accent,
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(color: DarkTrust.accentGlass, blurRadius: 20, offset: Offset(0, 6)),
                ],
              ),
              child: const Icon(Icons.add_call, color: DarkTrust.canvas, size: 26),
            ),
          ),
        ),
      ),
    );
  }
}
