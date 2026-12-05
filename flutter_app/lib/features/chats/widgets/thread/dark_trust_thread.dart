import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';
import '../../../../core/theme/dark_trust.dart';
import '../../editorial_thread.dart' show EditorialDelivery, EditorialMessage;

/// The quoted message a reply points at, resolved by the screen that owns the
/// message list. Nothing here invents a name or a body: a reply with no parent
/// row in the local store gets no preview at all.
class DarkTrustQuote {
  const DarkTrustQuote({required this.sender, required this.body});

  final String sender;
  final String body;
}

/// Dark Trust conversation thread.
///
/// Bubbles are 20 radius with a 4px tail corner on the sender's side and never
/// wider than 76% of the viewport. Outgoing carries the accent border and the
/// radial glow; incoming is a plain surface with a hairline. Days are separated
/// by a ruled label, and the peer's typing dots sit where their next bubble
/// will land.
///
/// Presentation only. The caller owns the message stream, the retry action and
/// the reply/edit gestures, exactly as [EditorialThread] did.
class DarkTrustThread extends StatelessWidget {
  const DarkTrustThread({
    super.key,
    required this.messages,
    required this.isGroup,
    this.controller,
    this.onRetry,
    this.onLongPress,
    this.onSwipeReply,
    this.quotes = const {},
    this.peerTyping = false,
    this.isArabic = false,
    this.empty,
  });

  final List<EditorialMessage> messages;

  /// Groups name the sender above the message.
  final bool isGroup;

  final ScrollController? controller;

  final void Function(EditorialMessage message)? onRetry;
  final void Function(EditorialMessage message)? onLongPress;
  final void Function(EditorialMessage message)? onSwipeReply;

  /// Reply previews, keyed by the id of the message that replies.
  final Map<String, DarkTrustQuote> quotes;

  /// True while the peer is typing over the P2P control channel.
  final bool peerTyping;

  final bool isArabic;

  /// Shown instead of the list when there is no history.
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    if (messages.isEmpty) {
      return empty ?? const SizedBox.shrink();
    }
    final items = _items();
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 200),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        if (item is DateTime) {
          return Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 14),
            child: DarkTrustDateDivider(date: item, isArabic: isArabic),
          );
        }
        if (item is _TypingSlot) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: DarkTrustTypingRow(),
          );
        }
        final m = item as EditorialMessage;
        final row = DarkTrustBubble(
          id: m.id,
          body: m.body,
          mine: m.mine,
          state: m.state,
          createdAt: m.createdAt,
          senderName: m.senderName,
          showSender: isGroup && !m.mine,
          quote: quotes[m.id],
          isArabic: isArabic,
          onLongPress: onLongPress == null ? null : () => onLongPress!(m),
          onRetry: onRetry == null ? null : () => onRetry!(m),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: onSwipeReply == null
              ? row
              : Dismissible(
                  key: ValueKey('dark-trust-message-${m.id}'),
                  direction: DismissDirection.startToEnd,
                  confirmDismiss: (_) async {
                    onSwipeReply!(m);
                    return false;
                  },
                  background: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Icon(Icons.reply_rounded,
                        color: DarkTrust.accent, size: 18),
                  ),
                  child: row,
                ),
        );
      },
    );
  }

  /// Messages with a day label in front of the first message of each day.
  List<Object> _items() {
    final items = <Object>[];
    DateTime? lastDay;
    for (final m in messages) {
      final at = m.createdAt;
      if (at != null) {
        final day = DateTime(at.year, at.month, at.day);
        if (lastDay == null || day != lastDay) {
          items.add(day);
          lastDay = day;
        }
      }
      items.add(m);
    }
    if (peerTyping) items.add(const _TypingSlot());
    return items;
  }
}

/// Marker for the trailing typing row, so the builder keeps one item type.
class _TypingSlot {
  const _TypingSlot();
}

/// One message. Geometry is the Dark Trust bubble: 20 radius, 4px tail corner
/// on the sender's side, 76% max width, accent border and radial glow when
/// outgoing.
class DarkTrustBubble extends StatelessWidget {
  const DarkTrustBubble({
    super.key,
    required this.id,
    required this.body,
    required this.mine,
    this.state = EditorialDelivery.sent,
    this.createdAt,
    this.senderName,
    this.showSender = false,
    this.quote,
    this.isArabic = false,
    this.onTap,
    this.onLongPress,
    this.onRetry,
  });

  final String id;
  final String body;
  final bool mine;
  final EditorialDelivery state;
  final DateTime? createdAt;
  final String? senderName;
  final bool showSender;
  final DarkTrustQuote? quote;
  final bool isArabic;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onRetry;

  /// 20 everywhere, 4 on the tail corner of the sender's side.
  static BorderRadius radiusFor(bool mine) => BorderRadius.only(
        topLeft: const Radius.circular(20),
        topRight: const Radius.circular(20),
        bottomLeft: Radius.circular(mine ? 20 : 4),
        bottomRight: Radius.circular(mine ? 4 : 20),
      );

  static const double maxWidthFactor = 0.76;

  Color get _borderColor => mine
      ? DarkTrust.accent.withValues(alpha: 0.55)
      : DarkTrust.hairlineSoft;

  Widget? _tick() {
    final (icon, color) = switch (state) {
      EditorialDelivery.sending => (Icons.schedule_rounded, DarkTrust.textMuted),
      EditorialDelivery.sent => (Icons.done_rounded, DarkTrust.textMuted),
      EditorialDelivery.delivered => (Icons.done_all_rounded, DarkTrust.textMuted),
      EditorialDelivery.deliveredRead => (Icons.done_all_rounded, DarkTrust.accent),
      EditorialDelivery.failed => (Icons.error_outline_rounded, DarkTrust.danger),
    };
    return Icon(icon, size: 14, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * maxWidthFactor;
    final failed = state.isFailed;
    final bubble = Container(
      key: ValueKey('dt-bubble-$id'),
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DarkTrust.surface,
        borderRadius: radiusFor(mine),
        border: Border.all(color: _borderColor),
        gradient: mine
            ? const RadialGradient(
                center: Alignment.bottomRight,
                radius: 1.1,
                colors: [DarkTrust.accentGlow, Color(0x00101418)],
              )
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (showSender && senderName != null && senderName!.isNotEmpty) ...[
            Text(
              senderName!.toUpperCase(),
              style: const TextStyle(
                fontSize: 10.5,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w500,
                color: DarkTrust.accent,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (quote != null) ...[
            DarkTrustReplyQuote(quote: quote!),
            const SizedBox(height: 6),
          ],
          Text(
            body,
            style: const TextStyle(
              fontSize: 15,
              height: 21 / 15,
              color: DarkTrust.text,
            ),
          ),
          if (createdAt != null || mine) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (createdAt != null)
                  Text(
                    DateFormat('HH:mm').format(createdAt!),
                    style: const TextStyle(
                      fontSize: 11,
                      height: 14 / 11,
                      color: DarkTrust.textTertiary,
                    ),
                  ),
                if (mine && !failed) ...[
                  const SizedBox(width: 4),
                  _tick()!,
                ],
              ],
            ),
          ],
          if (failed) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isArabic ? 'لم يُرسل' : 'Not sent',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: DarkTrust.danger,
                  ),
                ),
                if (onRetry != null)
                  // Inline retry on the message itself, 48dp target.
                  InkWell(
                    onTap: onRetry,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                          minWidth: DarkTrust.minTapTarget,
                          minHeight: DarkTrust.minTapTarget),
                      child: Center(
                        child: Text(
                          isArabic ? 'إعادة المحاولة' : 'Retry',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            decoration: TextDecoration.underline,
                            decorationColor: DarkTrust.accent,
                            color: DarkTrust.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    final aligned = Align(
      alignment:
          mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: bubble,
    );
    if (onTap == null && onLongPress == null) return aligned;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: aligned,
    );
  }
}

/// The quoted strip inside a bubble: 3px accent rule on the start edge.
class DarkTrustReplyQuote extends StatelessWidget {
  const DarkTrustReplyQuote({super.key, required this.quote});

  final DarkTrustQuote quote;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('dt-bubble-quote'),
      padding: const EdgeInsetsDirectional.fromSTEB(8, 5, 10, 5),
      decoration: BoxDecoration(
        color: DarkTrust.canvas.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: const BorderDirectional(
          start: BorderSide(
            color: DarkTrust.accentGlass,
            width: 3,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            quote.sender,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              height: 14 / 11,
              fontWeight: FontWeight.w500,
              color: DarkTrust.accent,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            quote.body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 17 / 13,
              color: DarkTrust.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Day separator: a hairline either side of an 11px label.
class DarkTrustDateDivider extends StatelessWidget {
  const DarkTrustDateDivider({
    super.key,
    required this.date,
    this.isArabic = false,
  });

  final DateTime date;
  final bool isArabic;

  static String labelFor(DateTime date, {bool isArabic = false, DateTime? now}) {
    final today = now ?? DateTime.now();
    final day = DateTime(date.year, date.month, date.day);
    final startOfToday = DateTime(today.year, today.month, today.day);
    final days = startOfToday.difference(day).inDays;
    if (days == 0) return isArabic ? 'اليوم' : 'TODAY';
    if (days == 1) return isArabic ? 'أمس' : 'YESTERDAY';
    if (isArabic) return DateFormat('d/M/yyyy').format(day);
    return DateFormat('d MMMM').format(day).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider(color: DarkTrust.hairline, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            labelFor(date, isArabic: isArabic),
            style: const TextStyle(
              fontSize: 11,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w500,
              color: DarkTrust.textMuted,
            ),
          ),
        ),
        const Expanded(child: Divider(color: DarkTrust.hairline, height: 1)),
      ],
    );
  }
}

/// The peer's typing dots, in an incoming-shaped bubble.
class DarkTrustTypingRow extends StatelessWidget {
  const DarkTrustTypingRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        key: const Key('dt-typing-row'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: DarkTrust.surface,
          borderRadius: DarkTrustBubble.radiusFor(false),
          border: Border.all(color: DarkTrust.hairlineSoft),
        ),
        child: const DarkTrustTypingDots(),
      ),
    );
  }
}
