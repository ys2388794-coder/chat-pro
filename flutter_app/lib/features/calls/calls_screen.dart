import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../core/design/dark_trust_components.dart';
import '../../core/network/relay_repository.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import 'call_screen.dart';
import 'new_call_button.dart';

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
  const CallsScreen({super.key})
    : _preview = null,
      _callBuilder = null;

  /// Renders fixed rows without touching the database or Supabase. Used by the
  /// render test only.
  @visibleForTesting
  const CallsScreen.preview({
    super.key,
    required CallsPreview preview,
    Widget Function(String peerUid, String name, String avatar, bool video)? callBuilder,
  }) : _preview = preview,
       _callBuilder = callBuilder;

  final CallsPreview? _preview;
  final Widget Function(String peerUid, String name, String avatar, bool video)? _callBuilder;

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
      await supabase.ensureInitialized();
      final rows = await supabase.client
          .from('calls')
          .select()
          .or('caller_id.eq.${me.uid},callee_id.eq.${me.uid}')
          .order('created_at', ascending: false)
          .limit(60);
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

  /// Retry from the failure state: clear the error, show the skeleton, reload
  /// through the existing [_load].
  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _load();
  }

  /// Opens the real call screen. It places the call, shows ringing, active and
  /// ended states, and writes the call log row itself when the call connected.
  Future<void> _startCall(String peerUid, String kind, {String? name, String avatar = ''}) async {
    if (_meUid == null) return;
    final video = kind == 'video';
    final title = name ?? _nameFor(peerUid);
    final custom = widget._callBuilder;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => custom != null
            ? custom(peerUid, title, avatar, video)
            : CallScreen(peerUid: peerUid, title: title, avatar: avatar, video: video),
      ),
    );
    if (mounted && widget._preview == null) unawaited(_load());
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
      backgroundColor: DarkTrust.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                            ?.copyWith(fontWeight: FontWeight.w500, color: DarkTrust.text),
                      ),
                    ),
                    if (searchable)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: TextField(
                          autofocus: true,
                          style: const TextStyle(color: DarkTrust.text),
                          onChanged: (v) => setSheet(() => query = v.trim().toLowerCase()),
                          decoration: InputDecoration(
                            hintText: ar
                                ? 'ابحث بالاسم أو اسم المستخدم'
                                : 'Search name or username',
                            hintStyle: const TextStyle(color: DarkTrust.textTertiary),
                            prefixIcon: const Icon(Icons.search_rounded, color: DarkTrust.textSecondary),
                            filled: true,
                            fillColor: DarkTrust.canvas,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: DarkTrust.hairline),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: DarkTrust.hairline),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: DarkTrust.accent),
                            ),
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
                                    ?.copyWith(color: DarkTrust.textSecondary),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                for (final c in shown)
                                  ListTile(
                                    minVerticalPadding: 8,
                                    leading: _avatar(ctx, c.name, c.avatar, 44),
                                    title: Text(c.name, style: const TextStyle(color: DarkTrust.text)),
                                    subtitle: c.username.isEmpty
                                        ? null
                                        : Text(
                                            '@${c.username}',
                                            style: const TextStyle(color: DarkTrust.textSecondary),
                                          ),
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
    if (picked != null) {
      await _startCall(picked.peerUid, kind, name: picked.name, avatar: picked.avatar);
    }
  }

  /// Round avatar. TODO(avatars): swap for the shared UserAvatar once it is in
  /// the tree; this is the only call site on this screen. Until then an http(s)
  /// value falls back to the initial rather than printing the URL.
  Widget _avatar(BuildContext context, String name, String value, double size) {
    final isUrl = value.startsWith('http://') || value.startsWith('https://');
    final Widget child;
    if (value.isEmpty) {
      child = Icon(Icons.person_rounded, size: size * 0.5, color: DarkTrust.textSecondary);
    } else if (isUrl) {
      final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
      child = Text(
        initial,
        style: TextStyle(fontSize: size * 0.4, color: DarkTrust.text),
      );
    } else {
      child = Text(value, style: TextStyle(fontSize: size * 0.45));
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: DarkTrust.surface,
        shape: BoxShape.circle,
        border: Border.all(color: DarkTrust.hairline),
      ),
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
    final ar = _isArabic;
    final sectionStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w500,
      color: DarkTrust.text,
    );
    final empty = _calls.isEmpty;
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      appBar: AppBar(
        backgroundColor: DarkTrust.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DarkTrust.text,
        title: Text(
          ar ? 'المكالمات' : 'Calls',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w500,
            color: DarkTrust.text,
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: ar ? 'المزيد' : 'More',
            color: DarkTrust.surface,
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.more_vert_rounded, color: DarkTrust.text),
            ),
            onSelected: (_) => _load(),
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                value: 'refresh',
                child: Text(ar ? 'تحديث' : 'Refresh', style: const TextStyle(color: DarkTrust.text)),
              ),
            ],
          ),
        ],
      ),
      // The button lives in the body, not in Scaffold.floatingActionButton: the
      // shell's dock paints above the tab, so it is positioned from the dock's
      // own footprint (see callsNewCallButtonBottom).
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 116),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    _action(Icons.call_rounded, ar ? 'اتصال' : 'Call', 'calls-action-call',
                        _pickContactAndCall),
                    _action(
                      Icons.videocam_rounded,
                      ar ? 'فيديو' : 'Video',
                      'calls-action-video',
                      () => _pickContactAndCall(kind: 'video'),
                    ),
                    _action(
                      Icons.search_rounded,
                      ar ? 'بحث' : 'Search',
                      'calls-action-search',
                      () => _pickContactAndCall(searchable: true),
                    ),
                    _action(
                      Icons.favorite_rounded,
                      ar ? 'المفضلة' : 'Favorites',
                      'calls-action-favorites',
                      () => _pickContactAndCall(favoritesOnly: true),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 8),
                child: Text(ar ? 'الأخيرة' : 'Recent', style: sectionStyle),
              ),
              if (_loading && empty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: DarkTrustProgressRing(size: 32)),
                )
              else if (_error != null && empty)
                _failure(ar)
              else if (empty)
                _emptyState(ar)
              else
                for (final call in _calls) _callTile(context, call),
              if (_peers.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(ar ? 'ابدأ مكالمة' : 'Start a call', style: sectionStyle),
                      ),
                      DarkTrustPressScale(
                        onTap: () => setState(() => _hideContacts = !_hideContacts),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: DarkTrust.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: DarkTrust.hairline),
                          ),
                          child: Text(
                            _hideContacts ? (ar ? 'إظهار' : 'Show') : (ar ? 'إخفاء' : 'Hide'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: DarkTrust.text,
                            ),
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
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: DarkTrust.text),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            tooltip: ar ? 'مكالمة فيديو' : 'Video call',
                            icon: const Icon(Icons.videocam_rounded, color: DarkTrust.accent),
                            onPressed: () =>
                                _startCall(p.peerUid, 'video', name: p.name, avatar: p.avatar),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            tooltip: ar ? 'اتصال' : 'Call',
                            icon: const Icon(Icons.call_rounded, color: DarkTrust.accent),
                            onPressed: () =>
                                _startCall(p.peerUid, 'voice', name: p.name, avatar: p.avatar),
                          ),
                        ],
                      ),
                    ),
              ],
            ],
          ),
          CallsNewCallButton(
            tooltip: ar ? 'مكالمة جديدة' : 'New call',
            onPressed: () => _pickContactAndCall(),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(bool ar) => Padding(
    key: const ValueKey('calls-empty'),
    padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
    child: Column(
      children: [
        const DarkTrustOrbitalEmpty(size: 200, icon: Icons.call_outlined),
        const SizedBox(height: 16),
        Text(
          ar ? 'لا مكالمات بعد' : 'No calls yet',
          style: const TextStyle(
            color: DarkTrust.text,
            fontSize: 18,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          ar
              ? 'المكالمات التي تجريها وتستقبلها ستظهر هنا.'
              : 'Calls you make and receive will appear here.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: DarkTrust.textSecondary, fontSize: 14),
        ),
      ],
    ),
  );

  Widget _failure(bool ar) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
    child: Column(
      children: [
        DarkTrustBanner(
          message: ar ? 'تعذّر تحميل المكالمات' : "Couldn't load calls",
        ),
        const SizedBox(height: 12),
        DarkTrustPressScale(
          onTap: _retry,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 120),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DarkTrust.accent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              ar ? 'إعادة المحاولة' : 'Retry',
              style: const TextStyle(color: DarkTrust.canvas, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _action(IconData icon, String label, String key, VoidCallback onTap) {
    return Expanded(
      child: DarkTrustPressScale(
        onTap: onTap,
        child: Padding(
          key: ValueKey(key),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: DarkTrust.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: DarkTrust.hairline),
                ),
                child: Icon(icon, color: DarkTrust.accent, size: 26),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DarkTrust.textSecondary,
                  fontSize: 12,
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
    final ar = _isArabic;
    final meUid = _meUid ?? '';
    final outgoing = call['caller_id'] == meUid;
    final other = (outgoing ? call['callee_id'] : call['caller_id']) as String? ?? '';
    final kind = call['kind'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'completed';
    final created = DateTime.tryParse(call['created_at'] as String? ?? '')?.toLocal();
    final missed = status == 'missed' || status == 'declined';
    final sec = call['duration_sec'] as int? ?? 0;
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
    final bad = missed || status == 'failed';

    return ListTile(
      minVerticalPadding: 8,
      leading: _avatar(context, name, avatar, 48),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w500,
          color: missed && !outgoing ? DarkTrust.danger : DarkTrust.text,
        ),
      ),
      subtitle: Row(
        children: [
          Icon(
            outgoing ? Icons.call_made_rounded : Icons.call_received_rounded,
            size: 15,
            color: bad ? DarkTrust.danger : DarkTrust.accent,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: DarkTrust.textSecondary),
            ),
          ),
        ],
      ),
      trailing: IconButton(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: kind == 'video' ? (ar ? 'مكالمة فيديو' : 'Video call') : (ar ? 'اتصال' : 'Call'),
        icon: Icon(
          kind == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
          color: DarkTrust.accent,
        ),
        onPressed: () => _startCall(other, kind, name: name, avatar: avatar),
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
