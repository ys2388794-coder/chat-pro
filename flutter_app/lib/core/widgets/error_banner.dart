import 'package:material_ui/material_ui.dart';

import '../theme/dark_trust.dart';

/// The one way this app tells someone that something went wrong.
///
/// The old surfaces were unreadable on a phone: the thread put its errors in a
/// 12 px line at 55 % ink with no background, so over a wallpaper they were
/// effectively invisible, and the rest of the app used a floating SnackBar that
/// could sit under the bottom bar with the keyboard open. Both are replaced by
/// [ErrorBanner], which is opaque, high-contrast and always laid out in the
/// flow where the person is already looking.
///
/// Rules this widget keeps, and the tests enforce:
///  * the message is at least [minFontSize] so it is readable on a phone;
///  * the text sits on an opaque surface, never straight on the wallpaper;
///  * it wraps instead of clipping, so a long sentence is still whole;
///  * it can be dismissed with one tap.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.message,
    this.onDismiss,
    this.action,
    this.compact = false,
  });

  final String message;
  final VoidCallback? onDismiss;

  /// Optional single action, e.g. "Retry".
  final Widget? action;

  /// Slightly tighter padding for the thread, where it sits between the
  /// messages and the composer.
  final bool compact;

  /// Nothing smaller than this is readable on a phone held at arm's length.
  static const double minFontSize = 14;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Container(
      margin: EdgeInsets.fromLTRB(16, compact ? 4 : 8, 16, compact ? 6 : 8),
      padding: EdgeInsets.fromLTRB(12, compact ? 8 : 10, 8, compact ? 8 : 10),
      decoration: BoxDecoration(
        // Opaque, not a tint over the wallpaper: the text has to be readable
        // over a photo.
        color: const Color(0xFF1B2027),
        borderRadius: radius,
        border: Border.all(color: DarkTrust.danger.withValues(alpha: 0.55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.error_outline_rounded,
              size: 20,
              color: DarkTrust.danger,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              // Wrap, never ellipsize: an error the person cannot finish
              // reading is the bug this widget exists to fix.
              softWrap: true,
              style: const TextStyle(
                color: DarkTrust.text,
                fontSize: minFontSize,
                height: 1.35,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
          if (onDismiss != null)
            IconButton(
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded, size: 18),
              color: DarkTrust.textSecondary,
              visualDensity: VisualDensity.compact,
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            ),
        ],
      ),
    );
  }
}

/// Shows [message] as an error bar that cannot be missed.
///
/// Used where there is no natural place in the layout (the chat list, settings,
/// dialogs). It clears any bar already showing so two errors never stack, sits
/// above the keyboard and above the bottom bar, and stays for [duration].
void showAppError(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 6),
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
  final safeBottom = MediaQuery.paddingOf(context).bottom;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 20,
              color: DarkTrust.danger,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                softWrap: true,
                style: const TextStyle(
                  color: DarkTrust.text,
                  fontSize: ErrorBanner.minFontSize,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        // Opaque: the theme's floating bar is a translucent raised surface
        // over whatever is behind it.
        backgroundColor: const Color(0xFF1B2027),
        behavior: SnackBarBehavior.floating,
        elevation: 8,
        // Above the keyboard and the bottom bar, never behind either.
        margin: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset + safeBottom),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: DarkTrust.danger.withValues(alpha: 0.55)),
        ),
        duration: duration,
        action: action,
      ),
    );
}
