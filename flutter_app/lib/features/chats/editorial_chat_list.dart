import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/user_avatar.dart';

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
    this.onNewChat,
    this.onRequests,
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

  /// Header action, right-aligned on the title baseline. Null hides it.
  final VoidCallback? onNewChat;

  /// Opens the message requests inbox. Null hides the entry point.
  final VoidCallback? onRequests;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    return ColoredBox(
      color: t.paper,
      child: Stack(
        children: [
          CustomScrollView(
        controller: scrollController,
        slivers: [
          if (leading != null)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: leading)),
          SliverToBoxAdapter(
            child: _Header(
              title: title,
              dateline: dateline,
              countLine: countLine,
              tokens: t,
              onNewChat: onNewChat,
              onRequests: onRequests,
            ),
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
          // Rows fade under the composer instead of being cut in half by it.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 210,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      t.paper.withValues(alpha: 0),
                      t.paper,
                      t.paper,
                    ],
                    stops: const [0, 0.32, 1],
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

/// Immutable view of one conversation, so the presentation layer never touches
/// the database models.
class EditorialChatRow {
  const EditorialChatRow({
    required this.id,
    required this.name,
    required this.preview,
    required this.timestamp,
    this.unreadCount = 0,
    this.photoUrl,
  });

  final String id;
  final String name;
  final String preview;
  final DateTime? timestamp;
  final int unreadCount;

  /// The contact's photo, when the screen has one.
  final String? photoUrl;

  bool get unread => unreadCount > 0;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.dateline,
    required this.countLine,
    required this.tokens,
    this.onNewChat,
    this.onRequests,
  });

  final String title;
  final String dateline;
  final String countLine;
  final EditorialTokens tokens;
  final VoidCallback? onNewChat;
  /// Opens the message requests inbox. Null hides the entry point.
  final VoidCallback? onRequests;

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: tokens.ink,
                    fontSize: EditorialTokens.titleSize,
                    fontWeight: FontWeight.w300,
                    letterSpacing: EditorialTokens.titleTracking,
                    height: 1.0,
                  ),
                ),
              ),
              // Requests sits on the title baseline, left of compose.
              if (onRequests != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12, right: 14),
                  child: GestureDetector(
                    onTap: onRequests,
                    child: Text(
                      Localizations.localeOf(context).languageCode == 'ar' ? 'الطلبات' : 'Requests',
                      style: TextStyle(
                        color: tokens.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              // Findable in the header, not behind a floating button.
              if (onNewChat != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: NewChatAction(
                    onTap: onNewChat!,
                    accent: tokens.accent,
                  ),
                ),
            ],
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
/// One conversation row: a circular photo, the name, the last line and, when
/// there is something waiting, a dot at the far edge.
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
    final time = row.timestamp == null ? '' : _shortTime(row.timestamp!);
    final second = time.isEmpty ? row.preview : '${row.preview} · $time';
    return Semantics(
      button: true,
      label: row.preview.isEmpty ? row.name : '${row.name}, ${row.preview}',
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashColor: tokens.accent.withValues(alpha: 0.06),
        highlightColor: tokens.accent.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
          child: Row(
            children: [
              UserAvatar(avatar: row.photoUrl, radius: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.1,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      second,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.inkAt(EditorialTokens.previewOpacity),
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              if (row.unread) ...[
                const SizedBox(width: 8),
                Container(
                  width: EditorialTokens.unreadDotSize,
                  height: EditorialTokens.unreadDotSize,
                  decoration: BoxDecoration(color: tokens.accent, shape: BoxShape.circle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// "8m", "2h", "3d": short enough to sit on the second line.
  static String _shortTime(DateTime when) {
    final d = DateTime.now().difference(when);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    if (d.inDays < 7) return '${d.inDays}d';
    return DateFormat.Md().format(when);
  }
}

class NewChatAction extends StatelessWidget {
  const NewChatAction({
    super.key,
    required this.onTap,
    required this.accent,
    this.underlined = false,
  });

  final VoidCallback onTap;
  final Color accent;
  final bool underlined;

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ar ? 'محادثة جديدة' : 'NEW CHAT',
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 1.6,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            if (underlined) ...[
              const SizedBox(height: 4),
              Container(
                height: 1,
                width: 96,
                color: accent.withValues(alpha: 0.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One starter prompt: a full-width hairline-ruled row in the list's own type.
///
/// It fills the composer, it never sends: the user can edit before sending.
class StarterPromptRow extends StatelessWidget {
  const StarterPromptRow({
    super.key,
    required this.label,
    required this.tokens,
    required this.onTap,
  });

  final String label;
  final EditorialTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
          EditorialTokens.rowPaddingH,
          15,
          EditorialTokens.rowPaddingH,
          15,
        ),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: tokens.ruleInk, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.3,
                  color: tokens.ink,
                  letterSpacing: -0.1,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Icon(Icons.north_east_rounded, size: 15, color: tokens.inkFaint),
          ],
        ),
      ),
    );
  }
}
