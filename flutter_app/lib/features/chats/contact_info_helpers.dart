part of 'contact_info_screen.dart';

// ── Shared helpers ──────────────────────────────────────────────────────────
//
// The photo provider and the small formatters the contact screen and the
// shared-media list both use. Moved out of the screen's file unchanged.

// Only keep photo bytes while a tile is visible. Rebuilding the contact
// screen must not issue a new signing request for every thumbnail.
final _galleryPhoto = FutureProvider.autoDispose
    .family<Uint8List?, (String, String)>((ref, key) {
      return ChatAttachmentReader(
        ref.watch(supabaseServiceProvider),
        key.$1,
      ).photo(key.$2);
    });

// Limited photos are only available through the counted thread viewer.
Widget _privatePhoto(
  Message message,
  bool arabic, {
  ValueChanged<Widget>? open,
}) {
  final path = cachedAttachmentPath(message.metadataJson);
  final unavailable = Center(
    child: Text(
      attachmentUnavailable(arabic),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 11),
    ),
  );
  if (message.maxViews > 0 || path == null) return unavailable;
  return Consumer(
    builder: (_, ref, _) {
      final result = ref.watch(_galleryPhoto((message.ownerUid, path)));
      if (result.isLoading) return const SizedBox.shrink();
      final bytes = result.valueOrNull;
      if (bytes == null) return unavailable;
      return GestureDetector(
        onTap: open == null
            ? null
            : () => open(
                Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => unavailable,
                ),
              ),
        child: Image.memory(
          bytes,
          cacheWidth: 320,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => unavailable,
        ),
      );
    },
  );
}

bool _isMedia(Message message) {
  if (message.maxViews > 0) return false;
  return message.type == 'image' ||
      message.type == 'video' ||
      message.type == 'video_note';
}

String? _mediaUrl(Message message) {
  try {
    final meta = jsonDecode(message.metadataJson) as Map<String, dynamic>;
    final url = meta['mediaUrl'] as String?;
    if (url != null && url.isNotEmpty) return url;
  } catch (_) {
    // No usable metadata: the caller falls back to a placeholder tile.
  }
  return null;
}

/// Keeps an LTR run (phone number, URL, size) in its own order inside an RTL
/// paragraph, without changing which edge the row aligns to.
String _ltr(String value) {
  if (value.isEmpty) return value;
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(value)) return value;
  return '\u2066$value\u2069';
}

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Writes the conversation out as a plain-text transcript and hands it to the
/// system share sheet. Used by the chat overflow menu's Export chat.
Future<void> exportChatTranscript({
  required AppDatabase db,
  required String myUid,
  required String conversationId,
  required String title,
  required bool isArabic,
}) async {
  final messages = await db.messagesDao
      .watchMessages(myUid, conversationId)
      .first;
  final buffer = StringBuffer()
    ..writeln(title)
    ..writeln(isArabic ? 'تصدير محادثة Chat Pro' : 'Chat Pro chat export')
    ..writeln();
  String two(int value) => value.toString().padLeft(2, '0');
  for (final message in messages) {
    final at = message.createdAt;
    final stamp =
        '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}';
    final body = message.type == 'text'
        ? message.body
        : '[${message.type}] ${message.fileName ?? message.body}';
    buffer.writeln('[$stamp] ${message.senderName}: $body');
  }
  final directory = await getTemporaryDirectory();
  final file = File(
    '${directory.path}/chat_export_${DateTime.now().millisecondsSinceEpoch}.txt',
  );
  await file.writeAsString(buffer.toString());
  await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path)], subject: title, text: title),
  );
}
