import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/dark_trust.dart';
import 'chat_list_metrics.dart';
import 'chat_list_row.dart';
import 'chat_list_swipe_row.dart';

/// The scrolling list: Requests entry, swipeable rows, empty state.
///
/// State stays with the screen. This widget gets already-filtered rows and
/// reports what the user did.
class ChatListView extends StatelessWidget {
  const ChatListView({
    super.key,
    required this.rows,
    required this.selectedIds,
    required this.onTap,
    required this.onLongPress,
    required this.onPin,
    required this.onArchive,
    required this.onDelete,
    required this.bottomPadding,
    this.empty,
    this.onRequests,
    this.requestsLabel = 'Requests',
    this.pinLabel = 'Pin',
    this.unpinLabel = 'Unpin',
    this.archiveLabel = 'Archive',
    this.unarchiveLabel = 'Unarchive',
    this.deleteLabel = 'Delete',
    this.archivedView = false,
  });

  final List<ChatListRowData> rows;
  final Set<String> selectedIds;
  final void Function(ChatListRowData row) onTap;
  final void Function(ChatListRowData row) onLongPress;
  final void Function(ChatListRowData row) onPin;
  final void Function(ChatListRowData row) onArchive;
  final void Function(ChatListRowData row) onDelete;

  /// Space under the last row so it can scroll clear of the dock and the
  /// New Chat button.
  final double bottomPadding;
  final Widget? empty;
  final VoidCallback? onRequests;
  final String requestsLabel;
  final String pinLabel;
  final String unpinLabel;
  final String archiveLabel;
  final String unarchiveLabel;
  final String deleteLabel;

  /// True when the rows are the archive, so the archive action restores.
  final bool archivedView;

  bool get selecting => selectedIds.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        if (onRequests != null)
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: InkWell(
                onTap: onRequests,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: ChatListMetrics.rowPadding),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        requestsLabel,
                        style: const TextStyle(
                          color: DarkTrust.accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (rows.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: empty ?? const SizedBox.shrink(),
            ),
          )
        else
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              return ChatListSwipeRow(
                key: ValueKey('chat-list-swipe-${row.id}'),
                enabled: !selecting,
                actions: [
                  ChatListSwipeAction(
                    id: 'pin',
                    icon: row.isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    label: row.isPinned ? unpinLabel : pinLabel,
                    color: DarkTrust.accent,
                    onPressed: () => onPin(row),
                  ),
                  ChatListSwipeAction(
                    id: 'archive',
                    icon: archivedView
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                    label: archivedView ? unarchiveLabel : archiveLabel,
                    color: DarkTrust.text,
                    onPressed: () => onArchive(row),
                  ),
                  ChatListSwipeAction(
                    id: 'delete',
                    icon: Icons.delete_outline_rounded,
                    label: deleteLabel,
                    color: DarkTrust.danger,
                    onPressed: () => onDelete(row),
                  ),
                ],
                child: ChatListRow(
                  data: row,
                  selected: selectedIds.contains(row.id),
                  onTap: () => onTap(row),
                  onLongPress: () => onLongPress(row),
                ),
              );
            },
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
      ],
    );
  }
}
