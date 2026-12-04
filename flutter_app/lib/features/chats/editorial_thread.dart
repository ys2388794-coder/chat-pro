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
  });

  final String id;
  final String body;
  final bool mine;
  final EditorialDelivery state;
  final DateTime? createdAt;
  final String? senderName;

  EditorialMessage withState(EditorialDelivery s) => EditorialMessage(
        id: id,
        body: body,
        mine: mine,
        state: s,
        createdAt: createdAt,
        senderName: senderName,
      );
}

/// Editorial conversation list.
///
/// Bubbles stay flat: no cards, no tails, no coloured outgoing block. Delivery
/// states are quiet small-caps text, and a failed send becomes a NOT SENT line
/// with an inline RETRY on the message itself. Never a SnackBar: a failure is a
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
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 200),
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
          padding: const EdgeInsets.only(bottom: 20),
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

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final failed = message.state.isFailed;
    final label = switch (message.state) {
      EditorialDelivery.sending => ar ? 'جارٍ الإرسال' : 'SENDING',
      EditorialDelivery.sent => ar ? 'تم الإرسال' : 'SENT',
      EditorialDelivery.delivered => ar ? 'تم التسليم' : 'DELIVERED',
      EditorialDelivery.deliveredRead => ar ? 'تمت القراءة' : 'READ',
      EditorialDelivery.failed => ar ? 'لم يُرسل' : 'NOT SENT',
    };
    // Only an outgoing message has a delivery state worth showing.
    final showState = message.mine;
    return Align(
      alignment: message.mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress:
              onLongPress == null ? null : () => onLongPress!(message),
          child: Column(
            crossAxisAlignment: message.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (isGroup && !message.mine && message.senderName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    message.senderName!.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w700,
                      color: tokens.accent,
                    ),
                  ),
                ),
              Text(
                message.body,
                textAlign: message.mine ? TextAlign.end : TextAlign.start,
                style: TextStyle(fontSize: 17, height: 1.35, color: tokens.ink),
              ),
              if (showState) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        letterSpacing: 1.3,
                        fontWeight: FontWeight.w600,
                        color: failed ? tokens.accent : tokens.inkFaint,
                      ),
                    ),
                    if (failed && onRetry != null) ...[
                      const SizedBox(width: 10),
                      // Inline retry, on the message itself.
                      InkWell(
                        onTap: () => onRetry!(message),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 2, vertical: 2),
                          child: Text(
                            ar ? 'إعادة المحاولة' : 'RETRY',
                            style: TextStyle(
                              fontSize: 10.5,
                              letterSpacing: 1.3,
                              fontWeight: FontWeight.w800,
                              decoration: TextDecoration.underline,
                              decorationColor: tokens.accent,
                              color: tokens.accent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              if (message.createdAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    DateFormat('HH:mm').format(message.createdAt!),
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 0.6,
                      color: tokens.inkFaint,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
