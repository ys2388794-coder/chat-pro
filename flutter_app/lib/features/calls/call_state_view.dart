import 'package:material_ui/material_ui.dart';

import '../../core/design/dark_trust_components.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/widgets/user_avatar.dart';

/// The five states a call screen can be in.
enum CallPhase { incoming, calling, active, ended, error }

/// One round control on the call screen (mute, speaker, end, accept...).
class CallControl {
  const CallControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.tone = CallControlTone.neutral,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A toggle that is on (muted, speaker on, sharing).
  final bool selected;
  final CallControlTone tone;
}

enum CallControlTone { neutral, accept, danger }

/// Presentation of a call in Dark Trust: canvas, surface avatar ring, accent
/// for live and accept, danger for decline and end. It owns no WebRTC state so
/// every phase can be built and tested without a media stack.
class CallStateView extends StatelessWidget {
  const CallStateView({
    super.key,
    required this.phase,
    required this.name,
    required this.statusText,
    required this.controls,
    this.avatar,
    this.video = false,
    this.background,
    this.pip,
    this.tip,
  });

  final CallPhase phase;
  final String name;

  /// Localized status line: "Incoming call", "Calling", "02:31", "Call ended".
  final String statusText;
  final List<CallControl> controls;
  final String? avatar;
  final bool video;

  /// Remote video, painted behind everything.
  final Widget? background;

  /// Local preview, pinned top-end.
  final Widget? pip;
  final Widget? tip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = switch (phase) {
      CallPhase.active => DarkTrust.accent,
      CallPhase.error => DarkTrust.danger,
      CallPhase.ended => DarkTrust.textTertiary,
      _ => DarkTrust.textSecondary,
    };
    return ColoredBox(
      color: DarkTrust.canvas,
      child: SafeArea(
        child: Stack(
          children: [
            if (background != null) Positioned.fill(child: background!),
            Column(
              children: [
                const SizedBox(height: 40),
                _Halo(
                  pulsing: phase == CallPhase.incoming || phase == CallPhase.calling,
                  dimmed: phase == CallPhase.ended,
                  child: UserAvatar(
                    avatar: avatar ?? '🦊',
                    radius: 48,
                    backgroundColor: DarkTrust.surface,
                    emojiSize: 42,
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: DarkTrust.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        statusText,
                        key: const ValueKey('call-status'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (phase == CallPhase.calling) ...[
                      const SizedBox(width: 8),
                      const DarkTrustTypingDots(color: DarkTrust.textSecondary),
                    ],
                  ],
                ),
                if (tip != null && phase == CallPhase.active) tip!,
                const Spacer(),
                if (controls.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 20,
                      runSpacing: 20,
                      children: [for (final c in controls) _ControlButton(control: c)],
                    ),
                  )
                else
                  const SizedBox(height: 40),
              ],
            ),
            if (pip != null)
              PositionedDirectional(
                top: 16,
                end: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(width: 96, height: 132, child: pip),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Halo extends StatelessWidget {
  const _Halo({required this.child, required this.pulsing, required this.dimmed});
  final Widget child;
  final bool pulsing;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pulsing ? DarkTrust.accentGlow : Colors.transparent,
          border: Border.all(color: pulsing ? DarkTrust.accentGlass : DarkTrust.hairline),
        ),
        child: child,
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({required this.control});
  final CallControl control;

  @override
  Widget build(BuildContext context) {
    final (fill, fg, border) = switch (control.tone) {
      CallControlTone.accept => (DarkTrust.accent, DarkTrust.canvas, DarkTrust.accent),
      CallControlTone.danger => (DarkTrust.danger, DarkTrust.canvas, DarkTrust.danger),
      CallControlTone.neutral when control.selected => (
        DarkTrust.accentGlass,
        DarkTrust.text,
        DarkTrust.accent,
      ),
      CallControlTone.neutral => (DarkTrust.surface, DarkTrust.text, DarkTrust.hairline),
    };
    return SizedBox(
      width: 76,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: control.label,
            selected: control.selected,
            child: DarkTrustPressScale(
              onTap: control.onTap,
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: fill,
                  shape: BoxShape.circle,
                  border: Border.all(color: border),
                ),
                child: Icon(control.icon, color: fg, size: 26),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            control.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: DarkTrust.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
