import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/net/fetch_timeout.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/widgets/editorial_states.dart';

/// What this device has already shown and how it reacted.
///
/// Instants are viewed once: the popup opens on what is new, and a post that
/// has been seen does not come back. The record is local, like a read receipt
/// on the device, and is capped so it cannot grow without bound.
class InstantsSeen {
  const InstantsSeen._();

  static const String _seenKey = 'instants_seen_ids';
  static const String _reactionKey = 'instants_reacted';
  static const int _cap = 200;

  static Future<List<String>> _readList(AppDatabase db, String key) async {
    final raw = await db.settingsDao.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.whereType<String>().toList();
    } catch (_) {
      // A corrupt record is treated as empty rather than crashing a screen.
    }
    return const [];
  }

  static Future<Set<String>> seen(AppDatabase db) async =>
      (await _readList(db, _seenKey)).toSet();

  static Future<void> markSeen(AppDatabase db, Iterable<String> ids) async {
    if (ids.isEmpty) return;
    final current = await _readList(db, _seenKey);
    final merged = <String>[
      ...ids,
      ...current.where((id) => !ids.contains(id)),
    ];
    if (merged.length > _cap) merged.removeRange(_cap, merged.length);
    await db.settingsDao.setString(_seenKey, jsonEncode(merged));
  }

  static Future<Map<String, String>> reactions(AppDatabase db) async {
    final raw = await db.settingsDao.getString(_reactionKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final e in decoded.entries) e.key.toString(): e.value.toString(),
        };
      }
    } catch (_) {
      // Same rule as the seen list: bad data reads as no reactions.
    }
    return const {};
  }

  static Future<void> setReaction(
    AppDatabase db,
    String id,
    String emoji,
  ) async {
    final current = await reactions(db);
    current[id] = emoji;
    final trimmed = current.entries.take(_cap).toList();
    await db.settingsDao.setString(
      _reactionKey,
      jsonEncode({for (final e in trimmed) e.key: e.value}),
    );
  }
}

/// Loads the newest Instants and says how many of them this device has not
/// shown yet. Used by the Chats screen for the dot on its entry point; any
/// failure is "nothing new", never a blocking error.
Future<List<Map<String, dynamic>>> fetchInstants({int limit = 30}) async {
  await withFetchTimeout(
    supabaseService.ensureInitialized(),
    label: 'Instants',
  );
  final client = supabaseService.client;
  try {
    final rows = await withFetchTimeout(
      client
          .from('instants_posts')
          .select(
            '*, profiles!instants_posts_author_id_fkey(username, display_name, avatar_url)',
          )
          .order('created_at', ascending: false)
          .limit(limit),
      label: 'Instants',
    );
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  } catch (_) {
    // The profile join needs the foreign key; a database without it still
    // has the posts themselves.
    final rows = await withFetchTimeout(
      client
          .from('instants_posts')
          .select()
          .order('created_at', ascending: false)
          .limit(limit),
      label: 'Instants',
    );
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }
}

/// Number of Instants this device has not shown yet.
Future<int> unseenInstantsCount(AppDatabase db) async {
  try {
    final posts = await fetchInstants(limit: 30);
    final seen = await InstantsSeen.seen(db);
    return posts
        .map((p) => p['id'])
        .whereType<String>()
        .where((id) => !seen.contains(id))
        .length;
  } catch (_) {
    return 0;
  }
}

/// The Instants popup: a glance, a reaction, done.
///
/// It is deliberately not a feed page. It opens over whatever the person is
/// looking at, shows the new Instants one at a time, lets them leave one
/// reaction, and closes. What was shown is recorded on the way out.
class InstantsPopup {
  const InstantsPopup._();

  static Future<void> show(BuildContext context) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Instants',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, __, ___) => const _InstantsPopupPage(),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

class _InstantsPopupPage extends ConsumerStatefulWidget {
  const _InstantsPopupPage();

  @override
  ConsumerState<_InstantsPopupPage> createState() => _InstantsPopupPageState();
}

class _InstantsPopupPageState extends ConsumerState<_InstantsPopupPage> {
  static const List<String> _emojis = ['❤️', '😂', '🔥', '👏', '😮'];

  List<Map<String, dynamic>> _posts = const [];
  Map<String, String> _reactions = const {};
  bool _loading = true;
  Object? _error;
  int _index = 0;
  String? _sentEmoji;
  LocalAccount? _me;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final db = ref.read(appDatabaseProvider);
    try {
      final posts = await fetchInstants();
      _me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
      final seen = await InstantsSeen.seen(db);
      final reactions = await InstantsSeen.reactions(db);
      // What is new comes first; a second open in the same session still has
      // something to show rather than an empty popup.
      final unseen = posts.where((p) => !seen.contains(p['id'])).toList();
      final ordered = unseen.isEmpty
          ? posts
          : [...unseen, ...posts.where((p) => seen.contains(p['id']))];
      if (!mounted) return;
      setState(() {
        _posts = ordered;
        _reactions = reactions;
        _loading = false;
        _index = 0;
      });
      _markCurrentSeen();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _markCurrentSeen() {
    if (_posts.isEmpty) return;
    final id = _posts[_index.clamp(0, _posts.length - 1)]['id'];
    if (id is String) {
      InstantsSeen.markSeen(ref.read(appDatabaseProvider), [id]);
    }
  }

  /// Posting still exists, it just lives where the popup is: one text box, no
  /// feed page to land on afterwards.
  Future<void> _compose() async {
    final me = _me;
    if (me == null) return;
    final ctrl = TextEditingController();
    final post = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DarkTrust.surface,
        title: Text(
          _isArabic ? 'لقطة جديدة' : 'New Instant',
          style: const TextStyle(color: DarkTrust.text),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          maxLength: 500,
          style: const TextStyle(color: DarkTrust.text),
          decoration: InputDecoration(
            hintText: _isArabic
                ? 'شارك تحديثًا مع شبكتك'
                : 'Share an update with your network',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(_isArabic ? 'نشر' : 'Post'),
          ),
        ],
      ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (post != true || text.isEmpty) return;
    try {
      await withFetchTimeout(
        supabaseService.client.from('instants_posts').insert({
          'author_id': me.uid,
          'text': text,
          'like_count': 0,
        }),
        label: 'Instant',
      );
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isArabic
                  ? 'تعذّر النشر. حاول مرة أخرى.'
                  : "Couldn't post. Try again.",
            ),
          ),
        );
      }
    }
  }

  Future<void> _react(String emoji) async {
    final post = _posts.isEmpty
        ? null
        : _posts[_index.clamp(0, _posts.length - 1)];
    final id = post?['id'];
    if (id is! String) return;
    setState(() => _sentEmoji = emoji);
    final db = ref.read(appDatabaseProvider);
    await InstantsSeen.setReaction(db, id, emoji);
    // The reaction is the app's existing one-per-post acknowledgement; the
    // emoji itself stays on this device.
    try {
      await withFetchTimeout(
        supabaseService.client.rpc('like_instant', params: {'p_post_id': id}),
        label: 'Reaction',
      );
    } catch (_) {
      // Offline or rate limited: the local record still shows the reaction.
    }
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    _next();
  }

  void _next() {
    if (_index + 1 >= _posts.length) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _index += 1;
      _sentEmoji = null;
    });
    _markCurrentSeen();
  }

  void _previous() {
    if (_index == 0) return;
    setState(() {
      _index -= 1;
      _sentEmoji = null;
    });
  }

  Future<void> _close() async {
    final db = ref.read(appDatabaseProvider);
    await InstantsSeen.markSeen(
      db,
      _posts.map((p) => p['id']).whereType<String>(),
    );
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Container(
                decoration: BoxDecoration(
                  color: DarkTrust.surface,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: DarkTrust.hairline),
                ),
                child: RefreshIndicator(
                  color: DarkTrust.accent,
                  backgroundColor: DarkTrust.surface,
                  onRefresh: _load,
                  child: ListView(
                    // Always scrollable so the pull works on the error state
                    // and on a single short post too.
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    children: [SizedBox(height: 520, child: _body())],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      // A first load draws the list's own skeleton: the rows are about to be
      // here, so the screen shows their shape instead of a spinner.
      return const EditorialRowSkeleton(rows: 4);
    }
    if (_error != null) {
      return _ErrorState(
        arabic: _isArabic,
        message: _isArabic ? 'تعذّر تحميل اللقطات.' : "Couldn't load Instants.",
        onRetry: _load,
      );
    }
    if (_posts.isEmpty) {
      return _EmptyState(arabic: _isArabic, onClose: _close);
    }

    final post = _posts[_index.clamp(0, _posts.length - 1)];
    final profile = post['profiles'] as Map<String, dynamic>?;
    final author =
        profile?['display_name'] as String? ??
        profile?['username'] as String? ??
        (profile == null ? (post['author_id'] as String? ?? '') : '');
    final when = DateTime.tryParse(post['created_at'] as String? ?? '')
        ?.toLocal();
    final text = post['text'] as String? ?? '';
    final reacted = _reactions[post['id']];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
          child: Row(
            children: [
              for (var i = 0; i < _posts.length.clamp(1, 8); i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Container(
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: i <= _index
                            ? DarkTrust.accent
                            : DarkTrust.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: _isArabic ? 'لقطة جديدة' : 'New Instant',
                icon: const Icon(Icons.edit_outlined, size: 20),
                color: DarkTrust.text,
                onPressed: _compose,
              ),
              IconButton(
                tooltip: _isArabic ? 'إغلاق' : 'Close',
                icon: const Icon(Icons.close_rounded, size: 20),
                color: DarkTrust.text,
                onPressed: _close,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: DarkTrust.canvas,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  (profile?['avatar_url'] as String?) ?? '🦊',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author.isEmpty
                          ? (_isArabic ? 'مستخدم' : 'Someone')
                          : author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: DarkTrust.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (when != null)
                      Text(
                        DateFormat.yMMMd().add_jm().format(when),
                        style: TextStyle(
                          color: DarkTrust.text.withValues(alpha: 0.55),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final width = context.size?.width ?? 0;
              if (details.localPosition.dx < width / 3) {
                _previous();
              } else {
                _next();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Center(
                child: SingleChildScrollView(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: DarkTrust.text,
                      fontSize: 22,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_sentEmoji != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              _isArabic
                  ? 'تم إرسال التفاعل $_sentEmoji'
                  : 'Reaction sent $_sentEmoji',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: DarkTrust.text.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final emoji in _emojis)
                _ReactionButton(
                  emoji: emoji,
                  selected: reacted == emoji,
                  onTap: () => _react(emoji),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReactionButton extends StatelessWidget {
  const _ReactionButton({
    required this.emoji,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: emoji,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? DarkTrust.accent.withValues(alpha: 0.18)
                : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? DarkTrust.accent : Colors.transparent,
            ),
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 20)),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.arabic,
    required this.message,
    required this.onRetry,
  });

  final bool arabic;
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: DarkTrust.text.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 10),
          Text(message, style: const TextStyle(color: DarkTrust.text)),
          const SizedBox(height: 4),
          Text(
            arabic ? 'اسحب للأسفل للمحاولة مرة أخرى' : 'Pull down to try again',
            style: TextStyle(
              color: DarkTrust.text.withValues(alpha: 0.5),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => onRetry(),
            child: Text(arabic ? 'إعادة المحاولة' : 'Retry'),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.arabic, required this.onClose});

  final bool arabic;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bolt_rounded,
            size: 40,
            color: DarkTrust.text.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 10),
          // The feed is your friends' posts (the server returns only those),
          // so the empty line says whose posts are missing.
          Text(
            arabic
                ? 'لا توجد لقطات من أصدقائك بعد'
                : 'No Instants from your friends yet',
            textAlign: TextAlign.center,
            style: const TextStyle(color: DarkTrust.text),
          ),
          const SizedBox(height: 10),
          TextButton(onPressed: onClose, child: Text(arabic ? 'تم' : 'Done')),
        ],
      ),
    );
  }
}
