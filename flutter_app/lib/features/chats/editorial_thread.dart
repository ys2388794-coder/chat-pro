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

/// The message this one replies to, as the bubble shows it.
class EditorialQuote {
  const EditorialQuote({
    required this.messageId,
    required this.sender,
    required this.text,
  });

  final String messageId;

  /// Who wrote the quoted message, in the words the thread already uses.
  final String sender;

  /// One or two lines of what it said.
  final String text;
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
    this.durationMs,
    this.playing = false,
    this.replyTo,
  });

  final String id;
  final String body;
  final bool mine;
  final EditorialDelivery state;
  final DateTime? createdAt;
  final String? senderName;

  /// Message kind (text|image|video|voice|file|location|...). The thread uses
  /// it to decide whether the bubble is tappable and how it reads.
  final String type;

  /// Replaces the text inside the bubble when the message has a richer
  /// surface (a location map, a photo thumbnail).
  final Widget? preview;

  /// Tap on the bubble: play a voice note, open media, open a location.
  final VoidCallback? onTap;

  /// Length of a voice note. Null on everything else.
  final int? durationMs;

  /// A voice note that is playing right now: its bubble shows pause instead of
  /// play.
  final bool playing;

  /// What this message replies to, when it does.
  final EditorialQuote? replyTo;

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
        durationMs: durationMs,
        playing: playing,
        replyTo: replyTo,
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
    this.highlightQuery,
    this.activeId,
    this.keyFor,
    this.onQuoteTap,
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

  /// The search term to mark inside every bubble, or null.
  final String? highlightQuery;

  /// The one hit the reader is standing on, drawn with an accent edge.
  final String? activeId;

  /// Stable key per message, so the host can scroll to one it has found.
  final Key? Function(EditorialMessage message)? keyFor;

  /// Tapping the quoted message inside a bubble.
  final void Function(EditorialMessage message)? onQuoteTap;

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
          query: highlightQuery,
          active: activeId != null && activeId == m.id,
          onRetry: onRetry,
          onLongPress: onLongPress,
          onQuoteTap: onQuoteTap,
        );
        return Padding(
          key: keyFor?.call(m),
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
    this.query,
    this.active = false,
    this.onRetry,
    this.onLongPress,
    this.onQuoteTap,
  });

  final EditorialMessage message;
  final EditorialTokens tokens;
  final bool isGroup;

  /// Search term to mark in the body.
  final String? query;

  /// This is the hit the reader jumped to.
  final bool active;

  final void Function(EditorialMessage message)? onRetry;
  final void Function(EditorialMessage message)? onLongPress;
  final void Function(EditorialMessage message)? onQuoteTap;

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
    // The shape is the user's choice from the customisation screen; the
    // default is the capsule this thread always drew.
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
                    border: active
                        ? Border.all(color: tokens.accent, width: 1.2)
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (message.replyTo != null) _quote(message.replyTo!),
                      if (message.type == 'voice')
                        _voiceNote()
                      else
                        _body(context, ar),
                    ],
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
                                  ar ? 'حاول تاني' : 'Retry',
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

  /// The quoted message, inside the bubble. Tapping it goes back to the
  /// original in the thread.
  Widget _quote(EditorialQuote quote) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onQuoteTap == null ? null : () => onQuoteTap!(message),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 5, 8, 6),
        constraints: const BoxConstraints(minWidth: 120),
        decoration: BoxDecoration(
          color: tokens.ink.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(8),
          border: BorderDirectional(
            start: BorderSide(color: tokens.accent, width: 2.5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              quote.sender,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tokens.accent,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              quote.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, height: 1.3, color: tokens.inkFaint),
            ),
          ],
        ),
      ),
    );
  }

  /// A voice note: play/pause, a waveform that belongs to this message, and its
  /// real length. The tap that plays it is the bubble's own [onTap].
  Widget _voiceNote() {
    final seconds = ((message.durationMs ?? 0) / 1000).round();
    final label = seconds <= 0
        ? '—'
        : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          message.playing
              ? Icons.pause_circle_filled_rounded
              : Icons.play_circle_fill_rounded,
          size: 26,
          color: tokens.accent,
        ),
        const SizedBox(width: 8),
        _VoiceWave(seed: message.id, tokens: tokens, playing: message.playing),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: tokens.inkFaint),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, bool ar) {
    final text = message.body;
    final term = query?.trim() ?? '';
    if (term.isEmpty) {
      return Text(
        text,
        style: TextStyle(fontSize: 17, height: 1.3, color: tokens.ink),
      );
    }
    // A raw span tree does not inherit the theme's font fallback, and without
    // it Arabic renders as empty boxes.
    final base = DefaultTextStyle.of(context).style;
    return RichText(
      text: TextSpan(
        style: base.copyWith(fontSize: 17, height: 1.3, color: tokens.ink),
        children: _spans(text, term),
      ),
    );
  }

  /// The body split around the search term, so every hit is marked where it
  /// actually sits.
  List<TextSpan> _spans(String text, String term) {
    final spans = <TextSpan>[];
    final lower = text.toLowerCase();
    final needle = term.toLowerCase();
    var start = 0;
    while (true) {
      final at = lower.indexOf(needle, start);
      if (at < 0) break;
      if (at > start) spans.add(TextSpan(text: text.substring(start, at)));
      spans.add(
        TextSpan(
          text: text.substring(at, at + needle.length),
          style: TextStyle(
            backgroundColor: tokens.accent.withValues(alpha: 0.35),
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      start = at + needle.length;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    if (spans.isEmpty) spans.add(TextSpan(text: text));
    return spans;
  }
}

/// A small waveform that belongs to one voice note: the same bars every time,
/// derived from the message id, so the bubble looks the same on every open.
class _VoiceWave extends StatelessWidget {
  const _VoiceWave({
    required this.seed,
    required this.tokens,
    required this.playing,
  });

  final String seed;
  final EditorialTokens tokens;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    const bars = 22;
    var hash = 7;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < bars; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Container(
              width: 2,
              height: 4 + ((hash >> (i % 12)) % 13).toDouble(),
              decoration: BoxDecoration(
                color: playing
                    ? tokens.accent
                    : tokens.ink.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
      ],
    );
  }
}
