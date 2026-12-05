import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/dark_trust.dart';
import 'chat_list_metrics.dart';

/// Search field: 44 high, 12 radius, surface fill, hairline border.
class ChatListSearchPill extends StatelessWidget {
  const ChatListSearchPill({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    this.hint = 'Search or ask anything',
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: ChatListMetrics.searchHeight,
      decoration: BoxDecoration(
        color: DarkTrust.surface,
        borderRadius: BorderRadius.circular(ChatListMetrics.searchRadius),
        border: Border.all(color: DarkTrust.hairline),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          const Icon(Icons.search_rounded, size: 20, color: DarkTrust.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              cursorColor: DarkTrust.accent,
              style: const TextStyle(fontSize: 15, color: DarkTrust.text),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: hint,
                hintStyle: const TextStyle(fontSize: 15, color: DarkTrust.textTertiary),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox(width: 12)
                : IconButton(
                    tooltip: 'Clear',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 44),
                    padding: EdgeInsets.zero,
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
