part of 'chat_list_screen.dart';

/// The list's search field: one line, the app's own shape, and the same three
/// callbacks it always had. Moved out of the screen's build so the screen file
/// holds the list itself.
Widget _chatListSearchField({
  required TextEditingController controller,
  required Color surface,
  required bool showClear,
  required ValueChanged<String> onChanged,
  required ValueChanged<String> onSubmitted,
  required VoidCallback onClear,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
    child: TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: 'Search or ask anything',
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: showClear
            ? IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: onClear,
              )
            : null,
      ),
    ),
  );
}
