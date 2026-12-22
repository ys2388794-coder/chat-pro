part of 'chat_list_screen.dart';

/// The chat list's app bar actions: communities, instants, and the menu behind
/// them.
///
/// Moved out of the screen's build so the screen file holds the list and this
/// holds the three controls. It is the same list of the same widgets in the
/// same order; the screen passes in what each one shows and what it runs, so
/// the state still owns every change.
List<Widget> _chatListActions({
  required BuildContext context,
  required Color accent,
  required int unseenInstants,
  required bool showArchived,
  required bool showLockedVault,
  required Future<void> Function() onInstants,
  required VoidCallback onStarred,
  required VoidCallback onArchived,
  required Future<void> Function() onVault,
  required VoidCallback onSettings,
}) {
  return [
    IconButton(
      tooltip: 'Communities & Groups',
      icon: const Icon(Icons.diversity_3_outlined),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const CommunitiesHubScreen(),
        ),
      ),
    ),
    // Instants is a popup here now, not a tab: you glance once, leave a
    // reaction, and it is done. The dot is only for posts this device has not
    // shown yet.
    IconButton(
      tooltip: 'Instants',
      onPressed: onInstants,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.bolt_rounded),
          if (unseenInstants > 0)
            Positioned(
              right: -1,
              top: -1,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    ),
    PopupMenuButton<String>(
      tooltip: 'More',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'starred':
            onStarred();
          case 'archived':
            onArchived();
          case 'vault':
            await onVault();
          case 'settings':
            onSettings();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'starred',
          child: Text('Starred messages'),
        ),
        PopupMenuItem(
          value: 'archived',
          child: Text(showArchived ? 'Back to chats' : 'Archived'),
        ),
        PopupMenuItem(
          value: 'vault',
          child: Text(showLockedVault ? 'Hide locked chats' : 'Locked chats'),
        ),
        const PopupMenuItem(
          value: 'settings',
          child: Text('Settings'),
        ),
      ],
    ),
    const SizedBox(width: 4),
  ];
}
