import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/theme/editorial_tokens.dart';

/// Delivery state of one message, as the thread shows it.
///
/// The database stores the letter of the state (`pending`, `sent`,
/// `delivered`, `read`); this is the presentation vocabulary, so a new backend
/// state cannot silently render as "sent".
enum EditorialDelivery {
  /// Handed to the network, nothing back yet.
  sending,

  /// The server has it.
  sent,

  /// The other side has it.
  delivered,

  /// They read it.
  deliveredRead,

  /// Failed. The one state that earns an inline, insistent treatment.
  failed;

  /// Maps a `delivery_status` column value onto the view state.
  static EditorialDelivery parse(String? raw) => switch (raw) {
        'pending' || 'queued' || 'sending' => EditorialDelivery.sending,
        'delivered' => EditorialDelivery.delivered,
        'read' => EditorialDelivery.deliveredRead,
        'failed' || 'error' => EditorialDelivery.failed,
        _ => EditorialDelivery.sent,
      };

  bool get isFailed => this == EditorialDelivery.failed;
}

/// One message in the Editorial thread.
class EditorialMessage {
  const EditorialMessage({
    required this.id,
    required this.body,
    required this.mine,
    this.state = EditorialDelivery.sent,
    this.createdAt,
    this.senderName,
    this.type = 'text',
    this.preview,
    this.onTap,
  });

  final String id;
  final String body;
  final bool mine;
  final EditorialDelivery state;
  final DateTime? createdAt;
  final String? senderName;

  /// Message kind (text|image|video|voice|file|location|...). The thread only
  /// uses it to decide whether the bubble is tappable and how it reads.
  final String type;

  /// Replaces the text inside the bubble when the message has a richer
  /// surface (a location map, a photo thumbnail).
  final Widget? preview;

  /// Tap on the bubble: play a voice note, open media, open a location.
  final VoidCallback? onTap;

  EditorialMessage withState(EditorialDelivery s) => EditorialMessage(
        id: id,
        body: body,
        mine: mine,
        state: s,
        createdAt: createdAt,
        senderName: senderName,
        type: type,
        preview: preview,
        onTap: onTap,
      );
}

/// Editorial conversation list.
///
/// Bubbles are flat soft surfaces: no tails, no solid accent block. Delivery is
/// a tick beside the time, and a failed send becomes a Not sent line with an
/// inline Retry on the message itself. Never a SnackBar: a failure is a
/// negative peak and it has to sit where the message is.
///
/// Presentation only. The caller owns the message stream, the retry action and
/// the reply/edit gestures.
class EditorialThread extends StatelessWidget {
  const EditorialThread({
    super.key,
    required this.messages,
    required this.isGroup,
    this.controller,
    this.onRetry,
    this.onLongPress,
    this.onSwipeReply,
    this.empty,
  });

  final List<EditorialMessage> messages;

  /// Groups name the sender above the message.
  final bool isGroup;

  final ScrollController? controller;

  /// Host hook: retry a failed send through the real pipeline.
  final void Function(EditorialMessage message)? onRetry;

  final void Function(EditorialMessage message)? onLongPress;

  /// Swipe start-to-end on a row (reply), as the flat list has no bubble menu.
  final void Function(EditorialMessage message)? onSwipeReply;

  /// Shown instead of the list when there is no history.
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    if (messages.isEmpty) {
      return empty ?? const SizedBox.shrink();
    }
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 200),
      itemCount: messages.length,
      itemBuilder: (context, i) {
        final m = messages[i];
        final row = _MessageRow(
          message: m,
          tokens: t,
          isGroup: isGroup,
          onRetry: onRetry,
          onLongPress: onLongPress,
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: onSwipeReply == null
              ? row
              : Dismissible(
                  key: ValueKey('editorial-message-${m.id}'),
                  direction: DismissDirection.startToEnd,
                  confirmDismiss: (_) async {
                    onSwipeReply!(m);
                    return false;
                  },
                  background: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Icon(Icons.reply_rounded, color: t.accent, size: 18),
                  ),
                  child: row,
                ),
        );
      },
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.tokens,
    required this.isGroup,
    this.onRetry,
    this.onLongPress,
  });

  final EditorialMessage message;
  final EditorialTokens tokens;
  final bool isGroup;
  final void Function(EditorialMessage message)? onRetry;
  final void Function(EditorialMessage message)? onLongPress;

  /// The tick for an outgoing message. Read is the accent, everything before
  /// it is faint ink. Failed has its own line, so it shows no tick.
  Widget? _tick() {
    final (icon, color) = switch (message.state) {
      EditorialDelivery.sending => (Icons.schedule_rounded, tokens.inkFaint),
      EditorialDelivery.sent => (Icons.done_rounded, tokens.inkFaint),
      EditorialDelivery.delivered => (Icons.done_all_rounded, tokens.inkFaint),
      EditorialDelivery.deliveredRead => (Icons.done_all_rounded, tokens.accent),
      EditorialDelivery.failed => (Icons.error_outline_rounded, tokens.accent),
    };
    return Icon(icon, size: 15, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final failed = message.state.isFailed;
    final mine = message.mine;
    final corners = tokens.bubbleCorners(
      mine: mine,
      direction: Directionality.of(context),
    );
    // Flat soft surfaces. The accent shows only at low alpha, never solid.
    final fill = mine
        ? tokens.accent.withValues(alpha: 0.14)
        : tokens.ink.withValues(alpha: 0.06);
    final tick = mine ? _tick() : null;
    return Align(
      alignment:
          mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.74,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: message.onTap,
          onLongPress:
              onLongPress == null ? null : () => onLongPress!(message),
          child: Column(
            crossAxisAlignment:
                mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (isGroup && !mine && message.senderName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3, left: 4, right: 4),
                  child: Text(
                    message.senderName!.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w500,
                      color: tokens.accent,
                    ),
                  ),
                ),
              if (message.preview != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.bubbleRadius),
                  child: message.preview,
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: corners,
                  ),
                  child: Text(
                    message.body,
                    style:
                        TextStyle(fontSize: 17, height: 1.3, color: tokens.ink),
                  ),
                ),
              if (message.createdAt != null || mine || failed)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (message.createdAt != null)
                        Text(
                          DateFormat('HH:mm').format(message.createdAt!),
                          style: TextStyle(fontSize: 11, color: tokens.inkFaint),
                        ),
                      if (tick != null) ...[
                        const SizedBox(width: 4),
                        tick,
                      ],
                      if (failed) ...[
                        const SizedBox(width: 6),
                        Text(
                          ar ? 'لم يُرسل' : 'Not sent',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tokens.accent,
                          ),
                        ),
                        if (onRetry != null)
                          // Inline retry on the message itself, 48dp target.
                          InkWell(
                            onTap: () => onRetry!(message),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                  minWidth: 48, minHeight: 48),
                              child: Center(
                                child: Text(
                                  ar ? 'إعادة المحاولة' : 'Retry',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    decoration: TextDecoration.underline,
                                    decorationColor: tokens.accent,
                                    color: tokens.accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
