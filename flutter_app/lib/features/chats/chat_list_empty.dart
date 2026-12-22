part of 'chat_list_screen.dart';

/// The chat list with nothing in it: the first run, and a filter, archive or
/// vault with no matches. Moved out of the screen file so the screen holds the
/// list and this holds the two empty pages.
class _FirstRunEmpty extends StatelessWidget {
  const _FirstRunEmpty({required this.onStart, required this.onPrompt});

  final VoidCallback onStart;
  final void Function(String fill) onPrompt;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 40, 28, 0),
      child: Text(
        ar
            ? 'لا توجد محادثات بعد.'
            : 'No chats yet. Tap New chat to start one.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: t.inkFaint),
      ),
    );
  }
}

/// A filtered, archived or locked list with nothing in it: the reason, no CTA.
class _EmptyNote extends StatelessWidget {
  const _EmptyNote({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        EditorialTokens.rowPaddingH,
        28,
        EditorialTokens.rowPaddingH,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: t.ink.withValues(alpha: 0.35)),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(
              fontSize: 15.5,
              height: 1.4,
              color: t.ink.withValues(alpha: EditorialTokens.previewOpacity),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom safe-area inset in logical pixels, read from the view rather than
/// MediaQuery: the shell strips bottom padding from the tab content so the dock
/// can sample the page behind it, and the button still has to clear the inset.
double _viewBottomInset(BuildContext context) {
  final view = View.of(context);
  return view.padding.bottom / view.devicePixelRatio;
}
