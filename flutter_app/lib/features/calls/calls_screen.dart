import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/net/fetch_timeout.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/widgets/editorial_states.dart';
import '../../core/theme/dark_trust.dart';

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
  const CallsPreviewPeer(this.peerUid, this.name, {this.avatar = '', this.favorite = false});
  final String peerUid;
  final String name;
  final String avatar;
  final bool favorite;
}

/// Calls tab, modelled on the WhatsApp Calls screen the user supplied: small
/// title with search and menu, round action buttons, Recent with avatars,
/// Start a call with a Hide pill, and a green phone-plus FAB. Weights stay at
/// w500 or below, targets are 48dp or more, strings are bilingual.
class CallsScreen extends ConsumerStatefulWidget {
  const CallsScreen({super.key}) : _preview = null;

  /// Renders fixed rows without touching the database or Supabase. Used by the
  /// render test only.
  @visibleForTesting
  const CallsScreen.preview({super.key, required CallsPreview preview}) : _preview = preview;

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

  bool get _isArabic => mounted && Localizations.localeOf(context).languageCode == 'ar';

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
        for (final c in preview.peers) _Peer(c.peerUid, c.name, '', c.avatar, c.favorite, 0),
      ];
      _loading = preview.loading;
      if (preview.failed) _error = StateError('preview');
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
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
              _Peer(c.peerUid, c.displayName, c.username, c.avatar, c.isCloseFriend, c.streakCount),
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
      final list = (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();

      final relay = ref.read(relayRepositoryProvider);
      final others = <String>{};
      for (final c in list) {
        final other = c['caller_id'] == me.uid ? c['callee_id'] : c['caller_id'];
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
          SnackBar(content: Text(_isArabic ? 'جارٍ الاتصال الآمن…' : 'Connecting securely…')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))));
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
    var peers = [..._peers];
    if (favoritesOnly) {
      peers = peers.where((p) => p.favorite).toList()..sort((a, b) => b.streak.compareTo(a.streak));
    }
    final picked = await showModalBottomSheet<_Peer>(
      context: context,
      isScrollControlled: true,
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
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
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
                          onChanged: (v) => setSheet(() => query = v.trim().toLowerCase()),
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
                                    : (ar ? 'لا توجد جهات اتصال' : 'No contacts found'),
                                style: Theme.of(ctx).textTheme.bodyMedium
                                    ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                for (final c in shown)
                                  ListTile(
                                    minVerticalPadding: 8,
                                    leading: _avatar(ctx, c.name, c.avatar, 44),
                                    title: Text(c.name),
                                    subtitle: c.username.isEmpty ? null : Text('@${c.username}'),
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

  /// Round avatar. TODO(avatars): swap for the shared UserAvatar once it is in
  /// the tree; this is the only call site on this screen. Until then an http(s)
  /// value falls back to the initial rather than printing the URL.
  Widget _avatar(BuildContext context, String name, String value, double size) {
    final scheme = Theme.of(context).colorScheme;
    final isUrl = value.startsWith('http://') || value.startsWith('https://');
    final Widget child;
    if (value.isEmpty) {
      child = Icon(Icons.person_rounded, size: size * 0.5, color: scheme.onSurfaceVariant);
    } else if (isUrl) {
      final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
      child = Text(
        initial,
        style: TextStyle(fontSize: size * 0.4, color: scheme.onSurface),
      );
    } else {
      child = Text(value, style: TextStyle(fontSize: size * 0.45));
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, shape: BoxShape.circle),
      child: child,
    );
  }

  /// intl writes Arabic-Indic digits for 'ar'; the rest of the screen uses
  /// Latin digits, so dates match times, durations and counts.
  String _latin(String v) => v.replaceAllMapped(
    RegExp('[\u0660-\u0669]'),
    (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0x0660 + 0x30),
  );

  String _whenLabel(DateTime at) =>
      _latin(DateFormat('MMM d, h:mm a', _isArabic ? 'ar' : 'en').format(at));

  String _durationLabel(int sec) {
    final m = sec ~/ 60;
    final r = sec % 60;
    if (m == 0) return _isArabic ? '$rث' : '${r}s';
    return _isArabic ? '$mد $rث' : '${m}m ${r}s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ar = _isArabic;
    final sectionStyle = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          ar ? 'المكالمات' : 'Calls',
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w500),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: ar ? 'المزيد' : 'More',
            child: const SizedBox(width: 48, height: 48, child: Icon(Icons.more_vert_rounded)),
            onSelected: (_) => _load(),
            itemBuilder: (_) => [
              PopupMenuItem<String>(value: 'refresh', child: Text(ar ? 'تحديث' : 'Refresh')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: DarkTrust.accent,
        tooltip: ar ? 'مكالمة جديدة' : 'New call',
        onPressed: () => _pickContactAndCall(),
        child: const Icon(Icons.add_call, color: DarkTrust.canvas),
      ),
      body: RefreshIndicator(
        color: DarkTrust.accent,
        onRefresh: _refresh,
        child: ListView(
        // Always scrollable so a pull works from the failure and empty states
        // as well: the pull is the way out of a stuck screen.
        physics: const AlwaysScrollableScrollPhysics(),
        // Clears the floating glass navigation pill.
        padding: const EdgeInsets.only(bottom: 116),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                _action(context, Icons.call_rounded, ar ? 'اتصال' : 'Call', _pickContactAndCall),
                _action(
                  context,
                  Icons.search_rounded,
                  ar ? 'بحث' : 'Search',
                  () => _pickContactAndCall(searchable: true),
                ),
                _action(
                  context,
                  Icons.favorite_rounded,
                  ar ? 'المفضلة' : 'Favorites',
                  () => _pickContactAndCall(favoritesOnly: true),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 4),
            child: Text(ar ? 'الأخيرة' : 'Recent', style: sectionStyle),
          ),
          if (_loading || _error != null || _calls.isEmpty)
            EditorialStateView(
              phase: resolveEditorialPhase(loading: _loading, empty: _calls.isEmpty, error: _error),
              headline: ar ? 'لا مكالمات بعد' : 'No calls yet',
              body: ar
                  ? 'المكالمات التي تجريها وتستقبلها ستظهر هنا.'
                  : 'Calls you make and receive will appear here.',
              failureHeadline: ar ? 'تعذّر تحميل المكالمات' : "Couldn't load calls",
              failureBody: ar
                  ? 'تحقّق من الاتصال وحاول مرة أخرى.'
                  : 'Check your connection and try again.',
              actionLabel: ar ? 'إعادة المحاولة' : 'Retry',
              onAction: _retry,
              populated: const SizedBox.shrink(),
            )
          else
            for (final call in _calls) _callTile(context, call),
          if (_peers.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 12, 4),
              child: Row(
                children: [
                  Expanded(child: Text(ar ? 'ابدأ مكالمة' : 'Start a call', style: sectionStyle)),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(() => _hideContacts = !_hideContacts),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        _hideContacts ? (ar ? 'إظهار' : 'Show') : (ar ? 'إخفاء' : 'Hide'),
                        style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!_hideContacts)
              for (final p in _peers)
                ListTile(
                  minVerticalPadding: 8,
                  leading: _avatar(context, p.name, p.avatar, 44),
                  title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    tooltip: ar ? 'اتصال' : 'Call',
                    icon: const Icon(Icons.call_rounded),
                    onPressed: () => _startCall(p.peerUid, 'voice'),
                  ),
                ),
          ],
        ],
        ),
      ),
    );
  }

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              LiquidGlassSurface(
                borderRadius: 32,
                width: 64,
                height: 64,
                child: Icon(icon, color: scheme.onSurface, size: 26),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _callTile(BuildContext context, Map<String, dynamic> call) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ar = _isArabic;
    final meUid = _meUid ?? '';
    final outgoing = call['caller_id'] == meUid;
    final other = (outgoing ? call['callee_id'] : call['caller_id']) as String? ?? '';
    final kind = call['kind'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'completed';
    final created = DateTime.tryParse(call['created_at'] as String? ?? '')?.toLocal();
    final missed = status == 'missed' || status == 'declined';
    final sec = call['duration_sec'] as int? ?? 0;
    // A duration only when the call has one; otherwise the status stands alone.
    final statusWord = switch (status) {
      'failed' => ar ? 'فشلت' : 'Failed',
      'cancelled' || 'canceled' => ar ? 'أُلغيت' : 'Cancelled',
      _ => null,
    };
    final detail = [
      if (created != null) _whenLabel(created),
      if (statusWord != null) statusWord else if (!missed && sec > 0) _durationLabel(sec),
    ].join(' · ');
    final name = _nameFor(other);
    final avatar = _profiles[other]?['avatar'] as String? ?? '';

    return ListTile(
      minVerticalPadding: 8,
      leading: _avatar(context, name, avatar, 48),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w500,
          color: missed && !outgoing ? scheme.error : null,
        ),
      ),
      subtitle: Row(
        children: [
          Icon(
            outgoing ? Icons.call_made_rounded : Icons.call_received_rounded,
            size: 15,
            color: missed ? DarkTrust.danger : DarkTrust.accent,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
      trailing: IconButton(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: kind == 'video' ? (ar ? 'مكالمة فيديو' : 'Video call') : (ar ? 'اتصال' : 'Call'),
        icon: Icon(kind == 'video' ? Icons.videocam_rounded : Icons.call_rounded),
        onPressed: () => _startCall(other, kind),
      ),
    );
  }
}

class _Peer {
  const _Peer(this.peerUid, this.name, this.username, this.avatar, this.favorite, this.streak);
  final String peerUid;
  final String name;
  final String username;
  final String avatar;
  final bool favorite;
  final int streak;
}
