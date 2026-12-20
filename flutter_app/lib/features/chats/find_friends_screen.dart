import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/editorial_rows.dart';
import '../../core/widgets/editorial_states.dart';
import '../social/friend_service.dart';
import 'chat_screen.dart';

/// The Search tab: live directory search over Supabase `profiles`
/// (username / display name / email), with Add friend / Cancel request /
/// Accept / Message.
///
/// Dressed in the Editorial language the chat list uses: a small title, an
/// underlined field, text rows with hairlines and one small-caps action per row.
/// The Message action only appears for friends, which is the app's rule.
class FindFriendsScreen extends ConsumerStatefulWidget {
  const FindFriendsScreen({super.key}) : _preview = null;

  /// Renders fixed rows without touching the database or Supabase. Used by the
  /// render test only.
  @visibleForTesting
  const FindFriendsScreen.preview({
    super.key,
    required FindFriendsPreview preview,
  }) : _preview = preview;

  final FindFriendsPreview? _preview;

  @override
  ConsumerState<FindFriendsScreen> createState() => _FindFriendsScreenState();
}

/// Fixed rows for the render test: the four friend states in one screen.
@visibleForTesting
class FindFriendsPreview {
  const FindFriendsPreview({
    required this.users,
    this.statuses = const {},
    this.loading = false,
    this.failed = false,
  });

  final List<Map<String, dynamic>> users;
  final Map<String, FriendStatus> statuses;
  final bool loading;
  final bool failed;
}

class _FindFriendsScreenState extends ConsumerState<FindFriendsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _users = [];
  final Map<String, FriendStatus> _statuses = {};
  bool _loading = true;
  Object? _error;
  Timer? _debounce;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    final preview = widget._preview;
    if (preview != null) {
      _users = preview.users;
      _statuses.addAll(preview.statuses);
      _loading = preview.loading;
      if (preview.failed) _error = StateError('preview');
      return;
    }
    unawaited(_load(''));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<LocalAccount?> _me() =>
      ref.read(appDatabaseProvider).accountsDao.getActiveAccount();

  Future<void> _load(String query) async {
    final me = await _me();
    if (me == null) return;
    setState(() => _loading = true);
    try {
      final relay = ref.read(relayRepositoryProvider);
      // An address is looked up exactly, through the rate-limited function;
      // names and usernames go through the directory search.
      final users = query.trim().isEmpty
          ? await relay.listDiscoverableUsers(me.uid)
          : query.contains('@')
          ? await relay.findUserByEmail(query, me.uid)
          : await relay.searchUsersByHandle(query, me.uid);
      final friends = ref.read(friendServiceProvider);
      for (final u in users) {
        try {
          _statuses[u['uid'] as String] = await friends.status(
            me.uid,
            u['uid'] as String,
          );
        } catch (_) {
          _statuses[u['uid'] as String] = FriendStatus.none;
        }
      }
      if (mounted) {
        setState(() {
          _users = users;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          // A failed search says so where the results would be, with a retry,
          // instead of a SnackBar over rows that are now wrong.
          _error = e;
        });
      }
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(value));
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _error = null);
    await _load(_searchCtrl.text);
  }

  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _load(_searchCtrl.text);
  }

  void _clearSearch() {
    _searchCtrl.clear();
    unawaited(_load(''));
  }

  Future<void> _act(Map<String, dynamic> user) async {
    final me = await _me();
    if (me == null) return;
    final peerUid = user['uid'] as String;
    final friends = ref.read(friendServiceProvider);
    final current = _statuses[peerUid] ?? FriendStatus.none;
    try {
      switch (current) {
        case FriendStatus.none:
          await friends.sendRequest(myUid: me.uid, peerProfile: user);
          _statuses[peerUid] = FriendStatus.requestedOut;
        case FriendStatus.requestedOut:
        case FriendStatus.friends:
          await friends.removeRelation(me.uid, peerUid);
          _statuses[peerUid] = FriendStatus.none;
        case FriendStatus.requestedIn:
          await friends.acceptRequest(me.uid, peerUid);
          _statuses[peerUid] = FriendStatus.friends;
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  void _message(Map<String, dynamic> user) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          peerUid: user['uid'] as String,
          title: user['displayName'] as String?,
          avatar: user['avatar'] as String?,
          kind: 'direct',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final ar = _isArabic;
    return Scaffold(
      backgroundColor: t.paper,
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          ar ? 'بحث' : 'Search',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                8,
                EditorialTokens.rowPaddingH,
                4,
              ),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                cursorColor: t.accent,
                style: TextStyle(fontSize: 17, color: t.ink),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: t.inkFaint,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: ar ? 'مسح' : 'Clear',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: t.inkFaint,
                          ),
                          onPressed: _clearSearch,
                        ),
                  hintText: ar
                      ? 'ابحث بالاسم أو اسم المستخدم أو البريد'
                      : 'Search name, @username or email',
                  hintStyle: TextStyle(fontSize: 15.5, color: t.inkFaint),
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: t.ruleInk.withValues(
                        alpha: EditorialTokens.dividerOpacity,
                      ),
                      width: EditorialTokens.dividerThickness,
                    ),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: t.ruleInk.withValues(
                        alpha: EditorialTokens.dividerOpacity,
                      ),
                      width: EditorialTokens.dividerThickness,
                    ),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: t.accent, width: 1),
                  ),
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: t.accent,
                backgroundColor: t.paper,
                onRefresh: _refresh,
                child: ListView(
                  // Always scrollable so the pull works from the empty and
                  // failure states too.
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(
                    bottom: EditorialTokens.listBottomPadding,
                  ),
                  children: [
                    if (_loading || _error != null || _users.isEmpty)
                      EditorialStateView(
                        phase: resolveEditorialPhase(
                          loading: _loading && _users.isEmpty,
                          empty: _users.isEmpty,
                          error: _error,
                        ),
                        headline: ar ? 'لا نتائج' : 'No matches',
                        body: ar
                            ? 'ابحث بالاسم أو باسم المستخدم أو بالبريد الإلكتروني.'
                            : 'Search by name, @username or email address.',
                        failureHeadline: ar ? 'تعذّر البحث' : "Couldn't search",
                        failureBody: ar
                            ? 'تحقّق من الاتصال وحاول مرة أخرى.'
                            : 'Check your connection and try again.',
                        actionLabel: ar ? 'إعادة المحاولة' : 'Retry',
                        onAction: _retry,
                        // Empty offers the field's own two ways out: refresh the
                        // directory, or clear the query that found nothing.
                        emptyActionLabel: _searchCtrl.text.trim().isEmpty
                            ? (ar ? 'تحديث' : 'Refresh')
                            : (ar ? 'مسح البحث' : 'Clear search'),
                        emptyAction: _searchCtrl.text.trim().isEmpty
                            ? () => unawaited(_refresh())
                            : _clearSearch,
                        populated: const SizedBox.shrink(),
                      )
                    else
                      for (var i = 0; i < _users.length; i++)
                        _userRow(_users[i], last: i == _users.length - 1),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _userRow(Map<String, dynamic> user, {required bool last}) {
    final t = EditorialTokens.of(context);
    final ar = _isArabic;
    final uid = user['uid'] as String? ?? '';
    final status = _statuses[uid] ?? FriendStatus.none;
    final name = user['displayName'] as String? ?? (ar ? 'مستخدم' : 'User');
    final username = user['username'] as String? ?? '';
    final bio = user['bio'] as String? ?? '';
    final isFriend = status == FriendStatus.friends;

    final (label, action) = switch (status) {
      FriendStatus.none => (ar ? 'إضافة' : 'Add', () => _act(user)),
      FriendStatus.requestedOut => (ar ? 'إلغاء' : 'Cancel', () => _act(user)),
      FriendStatus.requestedIn => (ar ? 'قبول' : 'Accept', () => _act(user)),
      // Message only exists for friends: the app does not open a chat with a
      // stranger, so the action is not drawn for one.
      FriendStatus.friends => (ar ? 'مراسلة' : 'Message', () => _message(user)),
    };

    return EditorialRow(
      avatar: user['avatar'] as String?,
      seed: uid,
      title: name,
      showDivider: !last,
      onTap: isFriend ? () => _message(user) : null,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (username.isNotEmpty)
            Text(
              // LRM keeps the @ on the left of the handle in an RTL paragraph,
              // where a neutral mark would otherwise jump to the end.
              '\u200E@$username',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: editorialPreviewStyle(t),
            ),
          if (bio.isNotEmpty)
            Text(
              bio,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.25,
                color: t.inkAt(EditorialTokens.previewOpacity),
              ),
            ),
        ],
      ),
      // A pill instead of caps: the action reads as a button you can press.
      trailing: EditorialPillAction(label: label, onTap: action),
    );
  }
}
