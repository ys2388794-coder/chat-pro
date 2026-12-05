import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/user_avatar.dart';
import '../social/friend_service.dart';
import 'chat_screen.dart';

/// A stranger sees only "Add Friend". Message opens a thread, so it is offered
/// only once the relation is accepted.
bool showsMessageAction(FriendStatus status) => status == FriendStatus.friends;

/// "New Chat / Find Friends": live directory search over Supabase
/// `profiles` (username / display name / email) with Facebook-style
/// Add Friend / Cancel Request / Friends / Message actions.
class FindFriendsScreen extends ConsumerStatefulWidget {
  const FindFriendsScreen({super.key});

  @override
  ConsumerState<FindFriendsScreen> createState() => _FindFriendsScreenState();
}

class _FindFriendsScreenState extends ConsumerState<FindFriendsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _users = [];
  final Map<String, FriendStatus> _statuses = {};
  bool _loading = true;
  Timer? _debounce;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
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
      final users = query.trim().isEmpty
          ? await relay.listDiscoverableUsers(me.uid)
          : await relay.searchUsersByHandle(query, me.uid);
      final friends = ref.read(friendServiceProvider);
      for (final u in users) {
        try {
          _statuses[u['uid'] as String] =
              await friends.status(me.uid, u['uid'] as String);
        } catch (_) {
          _statuses[u['uid'] as String] = FriendStatus.none;
        }
      }
      if (mounted) {
        setState(() {
          _users = users;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(value));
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isArabic ? 'بحث عن أصدقاء رائعين' : 'Find Friends'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: _isArabic
                    ? 'ابحث بالاسم أو اسم المستخدم أو البريد'
                    : 'Search name, @username or email',
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _users.isEmpty
                    ? Center(
                        child: Text(
                          _isArabic
                              ? 'لا يوجد مستخدمون بعد. ادعُ أصدقاءك!'
                              : 'No users found yet. Invite your friends!',
                          style: theme.textTheme.bodyMedium,
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: _users.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final u = _users[i];
                          final status = _statuses[u['uid']] ?? FriendStatus.none;
                          return FlatSurfaceCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                UserAvatar(
                                  avatar: u['avatar'] as String? ?? '🦊',
                                  radius: 24,
                                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                                  emojiSize: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(u['displayName'] as String? ?? 'User',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(fontWeight: FontWeight.w700)),
                                      Text('@${u['username']}',
                                          style: theme.textTheme.bodySmall?.copyWith(
                                              color: AppTheme.accentBlue)),
                                      if ((u['bio'] as String? ?? '').isNotEmpty)
                                        Text(u['bio'] as String,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall?.copyWith(
                                                color: theme.colorScheme.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  children: [
                                    _statusButton(status, u),
                                    if (showsMessageAction(status)) ...[
                                      const SizedBox(height: 6),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 4),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () => _message(u),
                                        child: Text(_isArabic ? 'مراسلة' : 'Message'),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _statusButton(FriendStatus status, Map<String, dynamic> user) {
    final (label, filled) = switch (status) {
      FriendStatus.none => (_isArabic ? 'إضافة صديق' : 'Add Friend', true),
      FriendStatus.requestedOut => (_isArabic ? 'إلغاء الطلب' : 'Cancel Request', false),
      FriendStatus.requestedIn => (_isArabic ? 'قبول' : 'Accept', true),
      FriendStatus.friends => (_isArabic ? 'أصدقاء' : 'Friends', false),
    };
    return _StatusChip(label: label, filled: filled, onTap: () => _act(user));
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.filled, required this.onTap});
  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.accentBlue,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onTap,
        child: Text(label),
      );
    }
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        visualDensity: VisualDensity.compact,
      ),
      onPressed: onTap,
      child: Text(label),
    );
  }
}
