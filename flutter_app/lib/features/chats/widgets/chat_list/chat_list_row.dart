import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/dark_trust_components.dart';
import '../../../../core/theme/dark_trust.dart';
import '../../../../core/widgets/user_avatar.dart' show isPhotoAvatar;
import 'chat_list_metrics.dart';

/// Immutable view of one conversation for the list.
///
/// There is deliberately no encryption field: rows carry no security badge.
class ChatListRowData {
  const ChatListRowData({
    required this.id,
    required this.name,
    required this.preview,
    required this.timestamp,
    this.avatar,
    this.unreadCount = 0,
    this.isPinned = false,
    this.isMuted = false,
  });

  final String id;
  final String name;
  final String preview;
  final DateTime? timestamp;

  /// An emoji or a photo URL, as stored on the conversation.
  final String? avatar;
  final int unreadCount;
  final bool isPinned;
  final bool isMuted;

  bool get unread => unreadCount > 0;
}

/// 48 square avatar with a 13.5 corner radius.
class ChatListAvatar extends StatelessWidget {
  const ChatListAvatar({super.key, required this.avatar, this.selected = false});

  final String? avatar;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final value = avatar?.trim() ?? '';
    const radius = BorderRadius.all(Radius.circular(ChatListMetrics.avatarRadius));
    Widget face;
    if (isPhotoAvatar(value)) {
      face = CachedNetworkImage(
        imageUrl: value,
        width: ChatListMetrics.avatarSize,
        height: ChatListMetrics.avatarSize,
        fit: BoxFit.cover,
        memCacheWidth: 144,
        placeholder: (_, __) => const SizedBox.shrink(),
        errorWidget: (_, __, ___) => const _Silhouette(),
      );
    } else if (value.isEmpty) {
      face = const _Silhouette();
    } else {
      face = Center(child: Text(value, style: const TextStyle(fontSize: 24)));
    }
    return SizedBox(
      width: ChatListMetrics.avatarSize,
      height: ChatListMetrics.avatarSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: DarkTrust.surface,
                borderRadius: radius,
                border: Border.all(
                  color: selected ? DarkTrust.accent : DarkTrust.hairline,
                ),
              ),
              child: ClipRRect(borderRadius: radius, child: face),
            ),
          ),
          if (selected)
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                key: const Key('chat-list-selected-check'),
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: DarkTrust.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: DarkTrust.canvas, width: 2),
                ),
                child: const Icon(Icons.check_rounded,
                    size: 12, color: DarkTrust.canvas),
              ),
            ),
        ],
      ),
    );
  }
}

class _Silhouette extends StatelessWidget {
  const _Silhouette();

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.person_rounded, size: 26, color: DarkTrust.textMuted);
}

/// One conversation row: 72 high, 16 horizontal padding, 48 avatar.
class ChatListRow extends StatelessWidget {
  const ChatListRow({
    super.key,
    required this.data,
    this.onTap,
    this.onLongPress,
    this.selected = false,
  });

  final ChatListRowData data;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  /// "8m", "2h", "3d", then a date.
  static String shortTime(DateTime when, {DateTime? now}) {
    final d = (now ?? DateTime.now()).difference(when);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    if (d.inDays < 7) return '${d.inDays}d';
    return DateFormat.Md().format(when);
  }

  @override
  Widget build(BuildContext context) {
    final time = data.timestamp == null ? '' : shortTime(data.timestamp!);
    return Semantics(
      button: true,
      selected: selected,
      label: data.preview.isEmpty ? data.name : '${data.name}, ${data.preview}',
      child: DarkTrustPressScale(
        scale: 0.985,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          key: const Key('chat-list-row'),
          height: ChatListMetrics.rowHeight,
          padding: const EdgeInsets.symmetric(
            horizontal: ChatListMetrics.rowPadding,
            vertical: (ChatListMetrics.rowHeight - ChatListMetrics.avatarSize) / 2,
          ),
          color: selected ? DarkTrust.accentGlow : DarkTrust.canvas,
          child: Row(
            children: [
              ChatListAvatar(avatar: data.avatar, selected: selected),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            data.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight:
                                  data.unread ? FontWeight.w700 : FontWeight.w600,
                              color: DarkTrust.text,
                            ),
                          ),
                        ),
                        if (time.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            time,
                            style: TextStyle(
                              fontSize: 12,
                              color: data.unread
                                  ? DarkTrust.accent
                                  : DarkTrust.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            data.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: data.unread
                                  ? DarkTrust.text
                                  : DarkTrust.textSecondary,
                            ),
                          ),
                        ),
                        if (data.isMuted) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.notifications_off_outlined,
                              size: 14, color: DarkTrust.textTertiary),
                        ],
                        if (data.isPinned) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.push_pin_outlined,
                              key: Key('chat-list-pin-mark'),
                              size: 14,
                              color: DarkTrust.textTertiary),
                        ],
                        if (data.unread) ...[
                          const SizedBox(width: 8),
                          Container(
                            constraints: const BoxConstraints(minWidth: 20),
                            height: 20,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: DarkTrust.accent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              data.unreadCount > 99 ? '99+' : '${data.unreadCount}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: DarkTrust.canvas,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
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
