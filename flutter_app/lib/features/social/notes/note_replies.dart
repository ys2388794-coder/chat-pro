import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/supabase_service.dart';
import '../../../core/theme/dark_trust.dart';
import '../../settings/settings_ui.dart' show tr;
import 'note_profiles.dart';

/// One reply left on a note: `public.note_replies`.
///
/// A reply is written twice by design: once into the 1:1 chat with the note's
/// author (that is the message the author actually receives) and once here, so
/// the author can read the replies on the note itself the way Instagram shows
/// them. This row is the note-side copy.
@immutable
class NoteReplyEntry {
  const NoteReplyEntry({
    required this.id,
    required this.noteAuthorId,
    required this.userId,
    required this.body,
    required this.createdAt,
  });

  final String id;

  /// Whose note was replied to (`note_author_id`, the note's key).
  final String noteAuthorId;

  /// Who replied (`user_id`, the signed-in Supabase user).
  final String userId;

  final String body;
  final DateTime createdAt;

  factory NoteReplyEntry.fromRow(Map<String, dynamic> row) => NoteReplyEntry(
        id: row['id'] as String? ?? '',
        noteAuthorId: row['note_author_id'] as String? ?? '',
        userId: row['user_id'] as String? ?? '',
        body: row['body'] as String? ?? '',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now(),
      );
}

/// Reads and writes note replies. Both sides are injectable so the rules
/// (newest first, optimistic add, rollback on failure) can be tested without a
/// backend.
typedef NoteRepliesFetch = Future<List<Map<String, dynamic>>> Function(List<String> noteAuthorIds);
typedef NoteRepliesInsert = Future<void> Function(Map<String, dynamic> row);

class NoteRepliesRepo extends ChangeNotifier {
  NoteRepliesRepo({NoteRepliesFetch? fetch, NoteRepliesInsert? insert})
      : _fetch = fetch ?? _supabaseFetch,
        _insert = insert ?? _supabaseInsert;

  /// The one instance the UI listens to.
  static final NoteRepliesRepo instance = NoteRepliesRepo();

  final NoteRepliesFetch _fetch;
  final NoteRepliesInsert _insert;

  final Map<String, List<NoteReplyEntry>> _byAuthor = {};

  /// Replies on [authorId]'s note, newest first.
  List<NoteReplyEntry> repliesOf(String authorId) =>
      List<NoteReplyEntry>.unmodifiable(_byAuthor[authorId] ?? const <NoteReplyEntry>[]);

  int count(String authorId) => _byAuthor[authorId]?.length ?? 0;

  /// Loads replies for the given note authors. A failure keeps whatever is
  /// already in memory: the section then shows the last known replies rather
  /// than emptying itself because the network blinked.
  Future<void> load(Iterable<String> authorIds) async {
    final ids = authorIds.where((e) => e.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    try {
      final rows = await _fetch(ids);
      final fresh = <String, List<NoteReplyEntry>>{for (final id in ids) id: <NoteReplyEntry>[]};
      for (final row in rows) {
        final entry = NoteReplyEntry.fromRow(row);
        final list = fresh[entry.noteAuthorId];
        if (list == null || entry.userId.isEmpty) continue;
        list.add(entry);
      }
      for (final list in fresh.values) {
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      }
      _byAuthor.addAll(fresh);
    } catch (e) {
      debugPrint('note replies: load failed: $e');
    }
    notifyListeners();
  }

  /// Adds a reply: shown at once, written to `note_replies` behind it, and
  /// removed again with the error rethrown if the write is refused, so the UI
  /// never shows a reply that was not saved.
  Future<NoteReplyEntry> add({
    required String noteAuthorId,
    required String userId,
    required String body,
  }) async {
    final clean = body.trim();
    if (clean.isEmpty) throw ArgumentError('empty reply');
    final entry = NoteReplyEntry(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      noteAuthorId: noteAuthorId,
      userId: userId,
      body: clean,
      createdAt: DateTime.now(),
    );
    final before = List<NoteReplyEntry>.from(_byAuthor[noteAuthorId] ?? const <NoteReplyEntry>[]);
    _byAuthor[noteAuthorId] = [entry, ...before];
    notifyListeners();
    try {
      await _insert({
        'note_author_id': noteAuthorId,
        'user_id': userId,
        'body': clean,
      });
    } catch (e) {
      _byAuthor[noteAuthorId] = before;
      notifyListeners();
      rethrow;
    }
    return entry;
  }

  /// Drops a note's replies from memory (the note was deleted or replaced).
  void forget(String authorId) {
    if (_byAuthor.remove(authorId) == null) return;
    notifyListeners();
  }

  static Future<List<Map<String, dynamic>>> _supabaseFetch(List<String> ids) async {
    await supabaseService.ensureInitialized();
    final rows = await supabaseService.client
        .from('note_replies')
        .select('id,note_author_id,user_id,body,created_at')
        .inFilter('note_author_id', ids)
        .order('created_at', ascending: false);
    return (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  static Future<void> _supabaseInsert(Map<String, dynamic> row) async {
    await supabaseService.ensureInitialized();
    await supabaseService.client.from('note_replies').insert(row);
  }
}

/// The replies block on your own note: who replied, what they said, and a tap
/// to open the chat with them. Plain and quiet, in the app's own colours.
class NoteRepliesSection extends StatelessWidget {
  const NoteRepliesSection({
    super.key,
    required this.replies,
    required this.nameFor,
    required this.avatarFor,
    required this.onOpen,
    this.onReply,
  });

  final List<NoteReplyEntry> replies;
  final String Function(String userId) nameFor;
  final String Function(String userId) avatarFor;
  final void Function(NoteReplyEntry reply) onOpen;

  /// Optional per-reply "answer in chat" control.
  final void Function(NoteReplyEntry reply)? onReply;

  @override
  Widget build(BuildContext context) {
    if (replies.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '${tr(context, ar: 'الردود', en: 'Replies')} · ${replies.length}',
            style: const TextStyle(
                fontSize: 12, color: DarkTrust.textTertiary, fontWeight: FontWeight.w500),
          ),
        ),
        for (final r in replies)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onOpen(r),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: DarkTrust.hairlineSoft))),
              child: Row(children: [
                NotePhotoAvatar(avatar: avatarFor(r.userId), radius: 18, emojiSize: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                            nameFor(r.userId).isEmpty
                                ? tr(context, ar: 'مستخدم', en: 'User')
                                : nameFor(r.userId),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13.5,
                                color: DarkTrust.text,
                                fontWeight: FontWeight.w500),
                          ),
                        ),
                        Text(
                          _age(r.createdAt),
                          style: const TextStyle(fontSize: 11, color: DarkTrust.textTertiary),
                        ),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                        r.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: DarkTrust.textSecondary, height: 1.25),
                      ),
                    ],
                  ),
                ),
                if (onReply != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onReply!(r),
                    child: const SizedBox(
                      width: DarkTrust.minTapTarget,
                      height: DarkTrust.minTapTarget,
                      child: Icon(Icons.send_outlined, size: 20, color: DarkTrust.textSecondary),
                    ),
                  ),
              ]),
            ),
          ),
      ],
    );
  }

  static String _age(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '1d';
  }
}
