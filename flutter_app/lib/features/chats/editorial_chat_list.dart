import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/editorial_tokens.dart';

/// Editorial presentation of the chat list.
///
/// Presentation only: the caller keeps every piece of state (filters, lock,
/// archive, remote search) and passes the already-filtered rows in. The layout
/// is print-inspired — dateline, oversized title, hairline rules and text-only
/// rows with no avatars or cards — so the glass dock stays the only material
/// surface on the screen.
class EditorialChatList extends StatelessWidget {
  const EditorialChatList({
    super.key,
    required this.rows,
    required this.title,
    required this.dateline,
    required this.countLine,
    required this.onTap,
    required this.onLongPress,
    this.empty,
    this.leading,
    this.scrollController,
  });

  /// Already-filtered, already-ordered rows.
  final List<EditorialChatRow> rows;

  /// Localized screen title ("Chats" / "المحادثات").
  final String title;

  /// Small-caps line above the title (date, in the app locale).
  final String dateline;

  /// Line under the title, e.g. "12 conversations · 3 unread".
  final String countLine;

  final void Function(int index) onTap;
  final void Function(int index) onLongPress;

  /// Shown in place of the rows when the active filter has nothing to show.
  final Widget? empty;

  /// Optional search field / filter chips, kept above the frozen header.
  final Widget? leading;

  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return ColoredBox(
      color: t.paper,
      child: CustomScrollView(
        controller: scrollController,
        slivers: [
          if (leading != null)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: leading)),
          SliverToBoxAdapter(
            child: _Header(title: title, dateline: dateline, countLine: countLine, tokens: t),
          ),
          if (rows.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: empty ?? const SizedBox.shrink())
          else
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, i) => EditorialChatTile(
                key: ValueKey('editorial-chat-${rows[i].id}'),
                row: rows[i],
                showDivider: i < rows.length - 1,
                tokens: t,
                onTap: () => onTap(i),
                onLongPress: () => onLongPress(i),
              ),
            ),
          // Rows scroll under the floating glass dock.
          const SliverToBoxAdapter(
            child: SizedBox(height: EditorialTokens.listBottomPadding),
          ),
        ],
      ),
    );
  }
}

/// Immutable view of one conversation, so the presentation layer never touches
/// the database models.
class EditorialChatRow {
  const EditorialChatRow({
    required this.id,
    required this.name,
    required this.preview,
    required this.timestamp,
    this.unreadCount = 0,
  });

  final String id;
  final String name;
  final String preview;
  final DateTime? timestamp;
  final int unreadCount;

  bool get unread => unreadCount > 0;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.dateline,
    required this.countLine,
    required this.tokens,
  });

  final String title;
  final String dateline;
  final String countLine;
  final EditorialTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        EditorialTokens.rowPaddingH,
        8,
        EditorialTokens.rowPaddingH,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dateline.toUpperCase(),
            style: TextStyle(
              color: tokens.accent,
              fontSize: EditorialTokens.datelineSize,
              letterSpacing: EditorialTokens.datelineTracking,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: TextStyle(
              color: tokens.ink,
              fontSize: EditorialTokens.titleSize,
              fontWeight: FontWeight.w300,
              letterSpacing: EditorialTokens.titleTracking,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            countLine,
            style: TextStyle(
              color: tokens.inkAt(EditorialTokens.previewOpacity),
              fontSize: 13,
              letterSpacing: 0.1,
            ),
          ),
          const SizedBox(height: 14),
          // The one hairline that spans the full width, under the header.
          Container(height: 1, color: tokens.ruleInk),
        ],
      ),
    );
  }
}

/// One text-only conversation row.
class EditorialChatTile extends StatelessWidget {
  const EditorialChatTile({
    super.key,
    required this.row,
    required this.tokens,
    this.showDivider = true,
    this.onTap,
    this.onLongPress,
  });

  final EditorialChatRow row;
  final EditorialTokens tokens;
  final bool showDivider;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final time = row.timestamp == null ? '' : DateFormat.Hm().format(row.timestamp!);
    return Semantics(
      button: true,
      label: row.preview.isEmpty ? row.name : '${row.name}, ${row.preview}',
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashColor: tokens.accent.withValues(alpha: 0.06),
        highlightColor: tokens.accent.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            EditorialTokens.rowPaddingH,
            EditorialTokens.rowPaddingV,
            EditorialTokens.rowPaddingH,
            EditorialTokens.rowPaddingV,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.ink,
                        fontSize: EditorialTokens.nameSize,
                        fontWeight: row.unread ? FontWeight.w700 : FontWeight.w500,
                        letterSpacing: EditorialTokens.nameTracking,
                        height: 1.15,
                      ),
                    ),
                  ),
                  if (time.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Text(
                      time,
                      style: TextStyle(
                        color: tokens.inkAt(0.55),
                        fontSize: EditorialTokens.timeSize,
                        letterSpacing: EditorialTokens.timeTracking,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  if (row.unread) ...[
                    Container(
                      width: EditorialTokens.unreadDotSize,
                      height: EditorialTokens.unreadDotSize,
                      decoration: BoxDecoration(
                        color: tokens.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      row.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.inkAt(EditorialTokens.previewOpacity),
                        fontSize: EditorialTokens.previewSize,
                        fontWeight: FontWeight.w400,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
              if (showDivider)
                Padding(
                  padding: const EdgeInsets.only(top: EditorialTokens.rowPaddingV),
                  // 0.5 px at 20% ink. The row's own 28 px start padding is the
                  // inset, so the rule lines up with the name and never reaches
                  // the screen edge.
                  child: Container(
                    height: EditorialTokens.dividerThickness,
                    color: tokens.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
