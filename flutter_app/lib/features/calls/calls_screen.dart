import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/editorial_states.dart';

@visibleForTesting
class CallsPreview {
  const CallsPreview({
    required this.meUid,
    required this.calls,
    required this.names,
    this.loading = false,
    this.failed = false,
  });
  final bool loading;
  final bool failed;
  final String meUid;
  final List<Map<String, dynamic>> calls;
  final Map<String, String> names;
}

/// Calls tab on the Editorial identity: dateline, light display title, a
/// "New call" text action and a hairline-ruled recent-calls log. No avatars, no
/// cards, no FAB. Weights stay at w500 or below and every tap target is at
/// least 48dp.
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
      _profiles[uid]?['displayName'] as String? ?? _profiles[uid]?['username'] as String? ?? 'User';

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

  Future<void> _pickContactAndCall(String kind) async {
    final meUid = _meUid;
    if (meUid == null) return;
    final contacts = await ref.read(appDatabaseProvider).contactsDao.watchContacts(meUid).first;
    if (!mounted) return;
    final t = EditorialTokens.of(context);
    final picked = await showModalBottomSheet<Contact>(
      context: context,
      backgroundColor: t.paper,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                20,
                EditorialTokens.rowPaddingH,
                12,
              ),
              child: Text(
                _isArabic ? 'اختر جهة اتصال' : 'Choose a contact',
                style: TextStyle(
                  color: t.ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            _rule(t),
            for (final c in contacts) _contactRow(ctx, t, c),
            if (contacts.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.all(EditorialTokens.rowPaddingH),
                child: Text(
                  _isArabic ? 'لا توجد جهات اتصال بعد' : 'No contacts yet',
                  style: TextStyle(color: t.inkFaint, fontSize: EditorialTokens.previewSize),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await _startCall(picked.peerUid, kind);
  }

  Widget _rule(EditorialTokens t) => Container(
    height: EditorialTokens.dividerThickness,
    color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
  );

  Widget _contactRow(BuildContext ctx, EditorialTokens t, Contact c) => Column(
    children: [
      InkWell(
        onTap: () => Navigator.of(ctx).pop(c),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              EditorialTokens.rowPaddingH,
              14,
              EditorialTokens.rowPaddingH,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.displayName,
                  style: TextStyle(
                    color: t.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.2,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '@${c.username}',
                  style: TextStyle(color: t.inkFaint, fontSize: 14.5, height: 1.3),
                ),
              ],
            ),
          ),
        ),
      ),
      _rule(t),
    ],
  );

  /// intl writes Arabic-Indic digits for 'ar'; the rest of the screen (times,
  /// durations, counts) uses Latin digits, so dates match them.
  String _latin(String v) => v.replaceAllMapped(
    RegExp('[\u0660-\u0669]'),
    (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0x0660 + 0x30),
  );

  String _whenLabel(DateTime at) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(DateTime(at.year, at.month, at.day)).inDays;
    final ar = _isArabic;
    if (diff <= 0) return DateFormat('HH:mm').format(at);
    if (diff == 1) return ar ? 'أمس' : 'Yesterday';
    if (diff < 7) return DateFormat('EEEE', ar ? 'ar' : 'en').format(at);
    return _latin(DateFormat('d MMM yyyy', ar ? 'ar' : 'en').format(at));
  }

  String _durationLabel(int sec) {
    final m = sec ~/ 60;
    final r = sec % 60;
    if (m == 0) return _isArabic ? '$rث' : '${r}s';
    return _isArabic ? '$mد $rث' : '${m}m ${r}s';
  }

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final ar = _isArabic;
    final locale = ar ? 'ar' : 'en';
    return Scaffold(
      backgroundColor: t.paper,
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Rows scroll under the floating glass dock.
          padding: const EdgeInsets.only(bottom: EditorialTokens.listBottomPadding),
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                8,
                EditorialTokens.rowPaddingH,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ar
                        ? _latin(DateFormat('EEEE · d MMMM', locale).format(DateTime.now()))
                        : DateFormat('EEEE · d MMMM', locale).format(DateTime.now()).toUpperCase(),
                    style: TextStyle(
                      color: t.accent,
                      fontSize: EditorialTokens.datelineSize,
                      letterSpacing: ar ? 0 : EditorialTokens.datelineTracking,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          ar ? 'المكالمات' : 'Calls',
                          style: TextStyle(
                            color: t.ink,
                            fontSize: EditorialTokens.titleSize,
                            fontWeight: FontWeight.w300,
                            letterSpacing: ar ? 0 : EditorialTokens.titleTracking,
                            height: 1.0,
                          ),
                        ),
                      ),
                      // Replaces the floating action button.
                      _TextAction(
                        label: ar ? 'مكالمة جديدة' : 'New call',
                        ar: ar,
                        color: t.accent,
                        onTap: () => _pickContactAndCall('voice'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Real count only: nothing while loading.
                  if (!_loading)
                    Text(
                      _calls.isEmpty
                          ? ''
                          : ar
                          ? '${_calls.length} مكالمة'
                          : '${_calls.length} ${_calls.length == 1 ? 'call' : 'calls'}',
                      style: TextStyle(color: t.inkFaint, fontSize: 13, letterSpacing: 0.1),
                    ),
                  const SizedBox(height: 14),
                  Container(height: 1, color: t.ruleInk),
                ],
              ),
            ),
            _rule(t),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                EditorialTokens.rowPaddingH,
                22,
                EditorialTokens.rowPaddingH,
                6,
              ),
              child: Text(
                ar ? 'الأخيرة' : 'RECENT',
                style: TextStyle(
                  color: t.inkFaint,
                  fontSize: EditorialTokens.datelineSize,
                  letterSpacing: ar ? 0 : EditorialTokens.datelineTracking,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (_loading || _error != null || _calls.isEmpty)
              EditorialStateView(
                phase: resolveEditorialPhase(
                  loading: _loading,
                  empty: _calls.isEmpty,
                  error: _error,
                ),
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
              for (var i = 0; i < _calls.length; i++)
                _callTile(context, t, _calls[i], i < _calls.length - 1),
          ],
        ),
      ),
    );
  }

  Widget _callTile(
    BuildContext context,
    EditorialTokens t,
    Map<String, dynamic> call,
    bool divider,
  ) {
    final meUid = _meUid ?? '';
    final outgoing = call['caller_id'] == meUid;
    final other = (outgoing ? call['callee_id'] : call['caller_id']) as String? ?? '';
    final kind = call['kind'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'completed';
    final created = DateTime.tryParse(call['created_at'] as String? ?? '')?.toLocal();
    final missed = status == 'missed' || status == 'declined';
    final ar = _isArabic;
    final sec = call['duration_sec'] as int? ?? 0;
    final direction = missed
        ? (ar ? 'فائتة' : 'Missed')
        : outgoing
        ? (ar ? 'صادرة' : 'Outgoing')
        : (ar ? 'واردة' : 'Incoming');
    // A duration only when the call has one. Otherwise the status stands
    // alone: never "0s", and never a made-up length.
    final statusWord = switch (status) {
      'failed' => ar ? 'فشلت' : 'Failed',
      'cancelled' || 'canceled' => ar ? 'أُلغيت' : 'Cancelled',
      _ => null,
    };
    final detail = [
      direction,
      if (statusWord != null) statusWord else if (!missed && sec > 0) _durationLabel(sec),
    ].join(' · ');
    final name = _nameFor(other);

    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              EditorialTokens.rowPaddingH,
              6,
              EditorialTokens.rowPaddingH - 8,
              6,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.2,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              outgoing ? Icons.call_made_rounded : Icons.call_received_rounded,
                              size: 15,
                              color: missed ? t.accent : t.inkFaint,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: missed ? t.accent : t.inkFaint,
                                  fontSize: 14.5,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (created != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    ar ? _whenLabel(created) : _whenLabel(created).toUpperCase(),
                    style: TextStyle(
                      color: t.inkFaint,
                      fontSize: EditorialTokens.timeSize,
                      letterSpacing: ar ? 0 : EditorialTokens.timeTracking,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                IconButton(
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  tooltip: kind == 'video'
                      ? (ar ? 'مكالمة فيديو' : 'Video call')
                      : (ar ? 'اتصال' : 'Call'),
                  icon: Icon(
                    kind == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
                    color: t.ink,
                    size: 22,
                  ),
                  onPressed: () => _startCall(other, kind),
                ),
              ],
            ),
          ),
        ),
        if (divider)
          Container(
            margin: const EdgeInsetsDirectional.symmetric(horizontal: EditorialTokens.dividerInset),
            height: EditorialTokens.dividerThickness,
            color: t.ruleInk.withValues(alpha: EditorialTokens.dividerOpacity),
          ),
      ],
    );
  }
}

/// Small-caps text action: w500, at least 48dp in both directions.
class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.ar,
    required this.color,
    required this.onTap,
  });
  final String label;
  final bool ar;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Center(
            widthFactor: 1,
            child: Text(
              ar ? label : label.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                letterSpacing: ar ? 0 : 1.6,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
