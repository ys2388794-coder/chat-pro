import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/net/fetch_timeout.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/router/app_router.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/editorial_rows.dart';
import '../../core/widgets/editorial_states.dart';

@visibleForTesting
class CallsPreview {
  const CallsPreview({
    required this.meUid,
    required this.calls,
    required this.names,
    this.peers = const [],
    this.loading = false,
    this.failed = false,
  });
  final bool loading;
  final bool failed;
  final String meUid;
  final List<Map<String, dynamic>> calls;
  final Map<String, String> names;
  final List<CallsPreviewPeer> peers;
}

@visibleForTesting
class CallsPreviewPeer {
  const CallsPreviewPeer(
    this.peerUid,
    this.name, {
    this.avatar = '',
    this.favorite = false,
  });
  final String peerUid;
  final String name;
  final String avatar;
  final bool favorite;
}

/// Calls tab, modelled on the WhatsApp Calls screen the user supplied: a small
/// title with search and menu, three round actions, Recent rows, and a Start a
/// call section with a Hide pill.
///
/// The rows and the round actions are drawn in the Editorial language the chat
/// list uses (see editorial_rows.dart): flat surfaces, hairlines, 17/w500 names
/// and one faint detail line. Glass stays on the dock and the composer only.
class CallsScreen extends ConsumerStatefulWidget {
  const CallsScreen({super.key}) : _preview = null;

  /// Renders fixed rows without touching the database or Supabase. Used by the
  /// render test only.
  @visibleForTesting
  const CallsScreen.preview({super.key, required CallsPreview preview})
    : _preview = preview;

  final CallsPreview? _preview;

  @override
  ConsumerState<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends ConsumerState<CallsScreen> {
  List<Map<String, dynamic>> _calls = [];
  final Map<String, Map<String, dynamic>> _profiles = {};
  bool _loading = true;
  String? _meUid;
  Object? _error;
  List<_Peer> _peers = [];
  bool _hideContacts = false;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    final preview = widget._preview;
    if (preview != null) {
      _meUid = preview.meUid;
      _calls = preview.calls;
      for (final e in preview.names.entries) {
        _profiles[e.key] = {'displayName': e.value};
      }
      _peers = [
        for (final c in preview.peers)
          _Peer(c.peerUid, c.name, '', c.avatar, c.favorite, 0),
      ];
      _loading = preview.loading;
      if (preview.failed) _error = StateError('preview');
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final me = await ref
          .read(appDatabaseProvider)
          .accountsDao
          .getActiveAccount();
      if (me == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      _meUid = me.uid;
      try {
        final contacts = await ref
            .read(appDatabaseProvider)
            .contactsDao
            .watchContacts(me.uid)
            .first;
        _peers = [
          for (final c in contacts)
            if (!c.isBlocked)
              _Peer(
                c.peerUid,
                c.displayName,
                c.username,
                c.avatar,
                c.isCloseFriend,
                c.streakCount,
              ),
        ];
      } catch (_) {
        // The contact list is secondary: calls still load without it.
      }
      final supabase = ref.read(supabaseServiceProvider);
      await withFetchTimeout(supabase.ensureInitialized(), label: 'calls');
      final rows = await withFetchTimeout(
        supabase.client
            .from('calls')
            .select()
            .or('caller_id.eq.${me.uid},callee_id.eq.${me.uid}')
            .order('created_at', ascending: false)
            .limit(60),
        label: 'calls',
      );
      final list = (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();

      final relay = ref.read(relayRepositoryProvider);
      final others = <String>{};
      for (final c in list) {
        final other = c['caller_id'] == me.uid
            ? c['callee_id']
            : c['caller_id'];
        if (other is String) others.add(other);
      }
      for (final uid in others) {
        final profile = await relay.fetchAndCachePeerProfile(me.uid, uid);
        if (profile != null) _profiles[uid] = profile;
      }
      if (mounted) {
        setState(() {
          _calls = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          // A failed background refresh must not blank rows already on screen.
          if (_calls.isEmpty) _error = e;
          _loading = false;
        });
      }
    }
  }

  String _nameFor(String uid) =>
      _profiles[uid]?['displayName'] as String? ??
      _profiles[uid]?['username'] as String? ??
      (_isArabic ? 'مستخدم' : 'User');

  /// Pull-to-refresh. Same fetch as first load, and it works from the failure
  /// state: clearing the error first means the retry is the pull itself.
  Future<void> _refresh() async {
    if (mounted) setState(() => _error = null);
    await _load();
  }

  /// Retry from the failure state: clear the error, show the skeleton, reload
  /// through the existing [_load].
  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _load();
  }

  Future<void> _startCall(String peerUid, String kind) async {
    final meUid = _meUid;
    if (meUid == null) return;
    try {
      await ref.read(webRtcP2pServiceProvider).connectToPeer(meUid, peerUid);
      final supabase = ref.read(supabaseServiceProvider);
      await supabase.ensureInitialized();
      await supabase.client.from('calls').insert({
        'caller_id': meUid,
        'callee_id': peerUid,
        'kind': kind,
        'direction': 'outgoing',
        'status': 'completed',
      });
      unawaited(_load());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isArabic ? 'جارٍ الاتصال الآمن…' : 'Connecting securely…',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  /// Contact sheet. [favoritesOnly] lists close friends, longest streak first;
  /// [searchable] adds a field that filters by name or username.
  Future<void> _pickContactAndCall({
    String kind = 'voice',
    bool favoritesOnly = false,
    bool searchable = false,
  }) async {
    if (_meUid == null) return;
    final ar = _isArabic;
    final t = EditorialTokens.of(context);
    var peers = [..._peers];
    if (favoritesOnly) {
      peers = peers.where((p) => p.favorite).toList()
        ..sort((a, b) => b.streak.compareTo(a.streak));
    }
    final picked = await showModalBottomSheet<_Peer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.paper,
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final shown = peers
                .where(
                  (p) =>
                      query.isEmpty ||
                      p.name.toLowerCase().contains(query) ||
                      p.username.toLowerCase().contains(query),
                )
                .toList();
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.75,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Text(
                        favoritesOnly
                            ? (ar ? 'المفضلة' : 'Favorites')
                            : (ar ? 'اختر جهة اتصال' : 'Choose a contact'),
                        style: Theme.of(ctx).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (searchable)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: TextField(
                          autofocus: true,
                          onChanged: (v) =>
                              setSheet(() => query = v.trim().toLowerCase()),
                          decoration: InputDecoration(
                            hintText: ar
                                ? 'ابحث بالاسم أو اسم المستخدم'
                                : 'Search name or username',
                            prefixIcon: const Icon(Icons.search_rounded),
                          ),
                        ),
                      ),
                    Flexible(
                      child: shown.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                favoritesOnly && peers.isEmpty
                                    ? (ar
                                          ? 'لا مفضلة بعد. أضف أصدقاء مقرّبين من معلومات جهة الاتصال.'
                                          : 'No favorites yet. Add close friends from a contact\'s info.')
                                    : (ar
                                          ? 'لا توجد جهات اتصال'
                                          : 'No contacts found'),
                                style: Theme.of(ctx).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(ctx)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                for (final c in shown)
                                  ListTile(
                                    minVerticalPadding: 8,
                                    leading: EditorialAvatarTile(
                                      value: c.avatar,
                                      size: 44,
                                      radius: 14,
                                    ),
                                    title: Text(c.name),
                                    subtitle: c.username.isEmpty
                                        ? null
                                        : Text('@${c.username}'),
                                    onTap: () => Navigator.of(ctx).pop(c),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (picked != null) await _startCall(picked.peerUid, kind);
  }

  /// intl writes Arabic-Indic digits for 'ar'; the rest of the screen uses
  /// Latin digits, so dates match times, durations and counts.
  String _latin(String v) => v.replaceAllMapped(
    RegExp('[\u0660-\u0669]'),
    (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0x0660 + 0x30),
  );

  /// Short, WhatsApp-style: the time for today, "Yesterday" for yesterday, the
  /// date for anything older. A full date and time on every row was longer than
  /// the line and ellipsized the duration away.
  String _whenLabel(DateTime at) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    final time = _latin(
      DateFormat('h:mm a', _isArabic ? 'ar' : 'en').format(at),
    );
    if (diff <= 0) return time;
    if (diff == 1) return _isArabic ? 'أمس $time' : 'Yesterday $time';
    final sameYear = at.year == now.year;
    return _latin(
      DateFormat(
        sameYear ? 'd MMM' : 'd MMM y',
        _isArabic ? 'ar' : 'en',
      ).format(at),
    );
  }

  String _durationLabel(int sec) {
    final m = sec ~/ 60;
    final r = sec % 60;
    if (m == 0) return _isArabic ? '$rث' : '${r}s';
    return _isArabic ? '$mد $rث' : '${m}m ${r}s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = EditorialTokens.of(context);
    final ar = _isArabic;
    return Scaffold(
      backgroundColor: t.paper,
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          ar ? 'المكالمات' : 'Calls',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            tooltip: ar ? 'بحث' : 'Search',
            // 48dp of real tap area: the app bar's default is 40.
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.search_rounded),
            onPressed: () => _pickContactAndCall(searchable: true),
          ),
          PopupMenuButton<String>(
            tooltip: ar ? 'المزيد' : 'More',
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.more_vert_rounded),
            ),
            onSelected: (v) {
              if (v == 'refresh') unawaited(_refresh());
            },
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                value: 'refresh',
                child: Text(ar ? 'تحديث' : 'Refresh'),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: Padding(
        // The shell's glass dock paints above this Scaffold, so the button has
        // to sit clear of it instead of behind it.
        padding: EdgeInsets.only(
          bottom: kGlassDockClearance + _viewBottomInset(context),
        ),
        child: FloatingActionButton(
          backgroundColor: t.accent,
          foregroundColor: t.paper,
          tooltip: ar ? 'مكالمة جديدة' : 'New call',
          onPressed: () => _pickContactAndCall(),
          child: const Icon(Icons.add_call),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: t.accent,
          backgroundColor: t.paper,
          onRefresh: _refresh,
          child: CustomScrollView(
            // Always scrollable so a pull works from the failure and empty
            // states as well: the pull is the way out of a stuck screen.
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 2, 14, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: EditorialActionTile(
                          icon: Icons.call_rounded,
                          label: ar ? 'اتصال' : 'Call',
                          onTap: () => _pickContactAndCall(),
                        ),
                      ),
                      Expanded(
                        child: EditorialActionTile(
                          icon: Icons.search_rounded,
                          label: ar ? 'بحث' : 'Search',
                          onTap: () => _pickContactAndCall(searchable: true),
                        ),
                      ),
                      Expanded(
                        child: EditorialActionTile(
                          icon: Icons.favorite_rounded,
                          label: ar ? 'المفضلة' : 'Favorites',
                          onTap: () => _pickContactAndCall(favoritesOnly: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: EditorialSectionLabel(ar ? 'الأخيرة' : 'Recent'),
              ),
              if (_loading || _error != null || _calls.isEmpty)
                SliverToBoxAdapter(
                  child: EditorialStateView(
                    phase: resolveEditorialPhase(
                      loading: _loading,
                      empty: _calls.isEmpty,
                      error: _error,
                    ),
                    headline: ar ? 'لا مكالمات بعد' : 'No calls yet',
                    body: ar
                        ? 'المكالمات التي تجريها وتستقبلها ستظهر هنا.'
                        : 'Calls you make and receive will appear here.',
                    failureHeadline: ar
                        ? 'تعذّر تحميل المكالمات'
                        : "Couldn't load calls",
                    failureBody: ar
                        ? 'تحقّق من الاتصال وحاول مرة أخرى.'
                        : 'Check your connection and try again.',
                    actionLabel: ar ? 'إعادة المحاولة' : 'Retry',
                    onAction: _retry,
                    // The empty state offers the one useful thing on this
                    // screen: starting a call.
                    emptyActionLabel: ar ? 'مكالمة جديدة' : 'New call',
                    populated: const SizedBox.shrink(),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: _calls.length,
                  itemBuilder: (_, i) =>
                      _callRow(_calls[i], i == _calls.length - 1),
                ),
              if (_peers.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      EditorialTokens.rowPaddingH,
                      24,
                      EditorialTokens.rowPaddingH - 6,
                      0,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            (ar ? 'ابدأ مكالمة' : 'Start a call').toUpperCase(),
                            style: TextStyle(
                              fontSize: EditorialTokens.datelineSize,
                              fontWeight: FontWeight.w500,
                              letterSpacing: EditorialTokens.datelineTracking,
                              color: t.inkFaint,
                            ),
                          ),
                        ),
                        EditorialTextAction(
                          label: _hideContacts
                              ? (ar ? 'إظهار' : 'Show')
                              : (ar ? 'إخفاء' : 'Hide'),
                          accent: false,
                          onTap: () =>
                              setState(() => _hideContacts = !_hideContacts),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!_hideContacts)
                  SliverList.builder(
                    itemCount: _peers.length,
                    itemBuilder: (_, i) {
                      final p = _peers[i];
                      return EditorialRow(
                        avatar: p.avatar,
                        seed: p.peerUid,
                        title: p.name,
                        subtitle: Text(
                          // LRM keeps the @ on the left of the handle in an RTL
                          // paragraph, where a neutral mark jumps to the end.
                          p.username.isEmpty
                              ? (ar ? 'جهة اتصال' : 'Contact')
                              : '\u200E@${p.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: editorialPreviewStyle(t),
                        ),
                        showDivider: i < _peers.length - 1,
                        trailing: IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          tooltip: ar ? 'اتصال' : 'Call',
                          icon: Icon(Icons.call_rounded, color: t.ink),
                          onPressed: () => _startCall(p.peerUid, 'voice'),
                        ),
                      );
                    },
                  ),
              ],
              const SliverToBoxAdapter(
                child: SizedBox(height: EditorialTokens.listBottomPadding),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _callRow(Map<String, dynamic> call, bool last) {
    final t = EditorialTokens.of(context);
    final ar = _isArabic;
    final meUid = _meUid ?? '';
    final outgoing = call['caller_id'] == meUid;
    final other =
        (outgoing ? call['callee_id'] : call['caller_id']) as String? ?? '';
    final kind = call['kind'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'completed';
    final created = DateTime.tryParse(call['created_at'] as String? ?? '')
        ?.toLocal();
    final missed = status == 'missed' || status == 'declined';
    final sec = call['duration_sec'] as int? ?? 0;
    // A duration only when the call has one; otherwise the status stands alone.
    final statusWord = switch (status) {
      'failed' => ar ? 'فشلت' : 'Failed',
      'cancelled' || 'canceled' => ar ? 'أُلغيت' : 'Cancelled',
      _ => null,
    };
    final detail =
        statusWord ?? ((!missed && sec > 0) ? _durationLabel(sec) : null);
    final name = _nameFor(other);
    final avatar = _profiles[other]?['avatar'] as String? ?? '';
    final typeLabel = kind == 'video'
        ? (ar ? 'فيديو' : 'Video')
        : (ar ? 'صوت' : 'Voice');

    return EditorialRow(
      avatar: avatar,
      seed: other,
      title: name,
      // An unanswered incoming call is the one row that earns the danger colour.
      titleColor: missed && !outgoing ? DarkTrust.danger : null,
      showDivider: !last,
      subtitle: detail == null
          ? null
          : Row(
              children: [
                Icon(
                  outgoing
                      ? Icons.call_made_rounded
                      : Icons.call_received_rounded,
                  size: 14,
                  color: missed ? DarkTrust.danger : t.accent,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: editorialPreviewStyle(t),
                  ),
                ),
              ],
            ),
      // Time and call type share one fixed column, so the eye reads name, then
      // time, then type. The column is the control: tapping it starts that call,
      // which is what the lone far-edge icon used to do.
      trailing: Semantics(
        button: true,
        label: kind == 'video'
            ? (ar ? 'مكالمة فيديو' : 'Video call')
            : (ar ? 'اتصال' : 'Call'),
        child: InkWell(
          onTap: () => _startCall(other, kind),
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68, minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  created == null ? '' : _whenLabel(created),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: editorialMetaStyle(t),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      kind == 'video'
                          ? Icons.videocam_rounded
                          : Icons.call_rounded,
                      size: 14,
                      color: t.inkFaint,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      typeLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.1,
                        color: t.inkFaint,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

double _viewBottomInset(BuildContext context) {
  final view = View.of(context);
  return view.padding.bottom / view.devicePixelRatio;
}

class _Peer {
  const _Peer(
    this.peerUid,
    this.name,
    this.username,
    this.avatar,
    this.favorite,
    this.streak,
  );
  final String peerUid;
  final String name;
  final String username;
  final String avatar;
  final bool favorite;
  final int streak;
}
