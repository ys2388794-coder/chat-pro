import 'package:flutter/foundation.dart';

import '../../../core/supabase/supabase_service.dart';

class NoteReaction {
  const NoteReaction(this.userId, this.createdAt);
  final String userId;
  final DateTime createdAt;
}

/// The one place reactions are read from. The tray pill and the note sheet's
/// reaction rows both listen to this, so a like and an unlike show up in both
/// at once and they cannot disagree.
///
/// Reactions live in `note_reactions`. A note written before that table existed
/// still carries `liked_by`; those uids are merged in for display only, and are
/// never copied across.
class NoteReactionsRepo extends ChangeNotifier {
  NoteReactionsRepo._();
  static final NoteReactionsRepo instance = NoteReactionsRepo._();

  final Map<String, List<NoteReaction>> _rows = {};
  final Map<String, Set<String>> _legacy = {};

  /// Reactors of a note, newest first. The author is never counted: nobody
  /// reacts to their own note, and an old liked_by array can hold the author.
  List<NoteReaction> reactors(String authorId) {
    final rows = List<NoteReaction>.from(_rows[authorId] ?? const []);
    final seen = rows.map((r) => r.userId).toSet();
    for (final uid in _legacy[authorId] ?? const <String>{}) {
      if (!seen.contains(uid)) rows.add(NoteReaction(uid, DateTime.fromMillisecondsSinceEpoch(0)));
    }
    rows.removeWhere((r) => r.userId == authorId);
    rows.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rows;
  }

  int count(String authorId) => reactors(authorId).length;

  bool reactedBy(String authorId, String uid) =>
      reactors(authorId).any((r) => r.userId == uid);

  /// Loads reactions for [authorIds]. [legacyLikedBy] maps an author to the
  /// liked_by array on their note row.
  Future<void> load(
    Iterable<String> authorIds, {
    Map<String, List<String>> legacyLikedBy = const {},
  }) async {
    final ids = authorIds.toSet().toList();
    if (ids.isEmpty) return;
    for (final e in legacyLikedBy.entries) {
      _legacy[e.key] = e.value.toSet();
    }
    try {
      await supabaseService.ensureInitialized();
      final data = await supabaseService.client
          .from('note_reactions')
          .select('note_author_id,user_id,created_at')
          .inFilter('note_author_id', ids);
      final fresh = <String, List<NoteReaction>>{for (final id in ids) id: []};
      for (final r in data as List) {
        final m = Map<String, dynamic>.from(r as Map);
        fresh[m['note_author_id'] as String]?.add(NoteReaction(
          m['user_id'] as String,
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
        ));
      }
      _rows.addAll(fresh);
    } catch (e) {
      // Table not there yet (migration not applied) or no session. The legacy
      // array above still renders.
      debugPrint('note reactions: load failed, showing liked_by only: $e');
    }
    notifyListeners();
  }

  /// Toggles my reaction. Optimistic; on failure it is put back and the error
  /// is rethrown so the caller can say so.
  Future<void> toggle(String authorId, String myUid) async {
    final had = reactedBy(authorId, myUid);
    final before = List<NoteReaction>.from(_rows[authorId] ?? const []);
    final legacyBefore = Set<String>.from(_legacy[authorId] ?? const <String>{});
    if (had) {
      _rows[authorId] = before.where((r) => r.userId != myUid).toList();
      _legacy[authorId] = legacyBefore..remove(myUid);
    } else {
      _rows[authorId] = [NoteReaction(myUid, DateTime.now()), ...before];
    }
    notifyListeners();
    try {
      await supabaseService.ensureInitialized();
      final table = supabaseService.client.from('note_reactions');
      if (had) {
        await table.delete().eq('note_author_id', authorId).eq('user_id', myUid);
        // An old like also sits in liked_by. Best effort; the RPC only exists
        // once the auth migration is applied.
        try {
          await supabaseService.client.rpc('note_set_flag', params: {
            'p_author': authorId,
            'p_column': 'liked_by',
            'p_add': false,
          });
        } catch (_) {}
      } else {
        // A plain insert, never an upsert: authenticated has no UPDATE privilege on
        // this table, and upsert needs it. A duplicate key (23505) means the
        // reaction is already there, which is what the user asked for.
        try {
          await table.insert({'note_author_id': authorId, 'user_id': myUid, 'reaction': 'heart'});
        } catch (e) {
          if (!e.toString().contains('23505')) rethrow;
        }
      }
    } catch (e) {
      _rows[authorId] = before;
      _legacy[authorId] = legacyBefore;
      notifyListeners();
      rethrow;
    }
  }

  void forget(String authorId) {
    _rows.remove(authorId);
    _legacy.remove(authorId);
    notifyListeners();
  }
}
