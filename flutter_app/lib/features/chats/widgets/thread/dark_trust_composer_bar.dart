import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';
import '../../../../core/theme/dark_trust.dart';

/// Dark Trust composer: a 48-high bar at 24 radius with a 36 circular send and
/// a 32 attach tile. Every control draws at those sizes and keeps a 48dp tap
/// area, so the bar stays usable one-handed without breaking the geometry.
///
/// The screen owns the state and the actions: this widget draws the bar, the
/// reply chip above it and the recording row, and calls back for everything
/// else. Nothing here sends, records or schedules on its own.
class DarkTrustComposerBar extends StatelessWidget {
  const DarkTrustComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.hasText,
    this.sending = false,
    this.videoNoteMode = false,
    this.onSend,
    this.onAttach,
    this.onCamera,
    this.onEmoji,
    this.onModeTap,
    this.onLongPressSend,
    this.onRecordStart,
    this.onRecordEnd,
    this.replyPreview,
    this.recordingBanner,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final bool hasText;
  final bool sending;
  final bool videoNoteMode;

  final VoidCallback? onSend;
  final VoidCallback? onAttach;
  final VoidCallback? onCamera;
  final VoidCallback? onEmoji;

  /// Tap on the send circle while the field is empty: toggles voice/video note.
  final VoidCallback? onModeTap;

  /// Long-press on the send circle while there is text: schedule the message.
  final VoidCallback? onLongPressSend;

  /// Long-press on the send circle while the field is empty: record.
  final VoidCallback? onRecordStart;
  final VoidCallback? onRecordEnd;

  final Widget? replyPreview;
  final Widget? recordingBanner;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (replyPreview != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: replyPreview,
          ),
        if (recordingBanner != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: recordingBanner,
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              key: const Key('dt-composer-bar'),
              constraints: const BoxConstraints(minHeight: 48),
              // No vertical padding: the 48 tap tiles set the bar's height, so
              // a single-line composer is exactly 48 high at 24 radius.
              padding: const EdgeInsetsDirectional.only(start: 2, end: 6),
              decoration: BoxDecoration(
                color: DarkTrust.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(24),
              ),
              // The hairline is drawn as a foreground so it costs no layout:
              // the bar's height stays exactly the 48 of its tap tiles.
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: DarkTrust.hairline),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _ComposerTile(
                    tileKey: const Key('dt-composer-emoji'),
                    icon: Icons.emoji_emotions_outlined,
                    onTap: onEmoji,
                  ),
                  _ComposerTile(
                    tileKey: const Key('dt-composer-attach'),
                    icon: Icons.attach_file_rounded,
                    onTap: onAttach,
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('dt-composer-field'),
                      controller: controller,
                      focusNode: focusNode,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 21 / 15,
                        color: DarkTrust.text,
                      ),
                      cursorColor: DarkTrust.accent,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: hintText,
                        hintStyle: const TextStyle(
                          fontSize: 15,
                          color: DarkTrust.textMuted,
                        ),
                        // 10 + 10 + a 21px line keeps the field under the
                        // 48 tap tiles, so a single line leaves the bar at 48.
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  _ComposerTile(
                    tileKey: const Key('dt-composer-camera'),
                    icon: Icons.camera_alt_rounded,
                    onTap: onCamera,
                  ),
                  _SendButton(
                    hasText: hasText,
                    sending: sending,
                    videoNoteMode: videoNoteMode,
                    onSend: onSend,
                    onModeTap: onModeTap,
                    onLongPressSend: onLongPressSend,
                    onRecordStart: onRecordStart,
                    onRecordEnd: onRecordEnd,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A 32 tile inside a 48 tap area.
class _ComposerTile extends StatelessWidget {
  const _ComposerTile({
    required this.tileKey,
    required this.icon,
    this.onTap,
  });

  final Key tileKey;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: DarkTrust.minTapTarget,
      height: DarkTrust.minTapTarget,
      child: Center(
        child: DarkTrustPressScale(
          onTap: onTap,
          child: Container(
            key: tileKey,
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: DarkTrust.canvas,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: DarkTrust.text),
          ),
        ),
      ),
    );
  }
}

/// 36 circular send inside a 48 tap area. Long-press schedules when there is
/// text and records when there is not, as the screen's composer always did.
class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.hasText,
    required this.sending,
    required this.videoNoteMode,
    this.onSend,
    this.onModeTap,
    this.onLongPressSend,
    this.onRecordStart,
    this.onRecordEnd,
  });

  final bool hasText;
  final bool sending;
  final bool videoNoteMode;
  final VoidCallback? onSend;
  final VoidCallback? onModeTap;
  final VoidCallback? onLongPressSend;
  final VoidCallback? onRecordStart;
  final VoidCallback? onRecordEnd;

  @override
  Widget build(BuildContext context) {
    final icon = hasText
        ? Icons.arrow_upward_rounded
        : videoNoteMode
            ? Icons.videocam_rounded
            : Icons.mic_rounded;
    return SizedBox(
      width: DarkTrust.minTapTarget,
      height: DarkTrust.minTapTarget,
      child: Center(
        child: Semantics(
          button: true,
          label: 'Send',
          child: GestureDetector(
            onLongPress: hasText ? onLongPressSend : null,
            onLongPressStart: hasText ? null : (_) => onRecordStart?.call(),
            onLongPressEnd: hasText ? null : (_) => onRecordEnd?.call(),
            child: DarkTrustPressScale(
              onTap: sending ? null : (hasText ? onSend : onModeTap),
              child: Container(
                key: const Key('dt-composer-send'),
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: DarkTrust.accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: DarkTrust.canvas),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reply chip above the composer: 3px accent rule on the start edge, one line
/// of quoted text, and a 48dp clear target.
class DarkTrustReplyChip extends StatelessWidget {
  const DarkTrustReplyChip({
    super.key,
    required this.label,
    this.sender,
    required this.onClear,
    this.clearLabel = 'Cancel reply',
  });

  final String label;
  final String? sender;
  final VoidCallback onClear;
  final String clearLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('dt-composer-reply'),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: DarkTrust.surface,
        borderRadius: BorderRadius.circular(12),
        border: const BorderDirectional(
          start: BorderSide(color: DarkTrust.accent, width: 3),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sender != null && sender!.isNotEmpty)
                  Text(
                    sender!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 14 / 11,
                      fontWeight: FontWeight.w500,
                      color: DarkTrust.accent,
                    ),
                  ),
                Text(
                  label,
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
          ),
          SizedBox(
            width: DarkTrust.minTapTarget,
            height: DarkTrust.minTapTarget,
            child: IconButton(
              tooltip: clearLabel,
              icon: const Icon(Icons.close_rounded,
                  size: 18, color: DarkTrust.textSecondary),
              onPressed: onClear,
            ),
          ),
        ],
      ),
    );
  }
}
