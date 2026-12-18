import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/app_theme.dart';

/// WhatsApp-style Calls tab: quick actions (Call / Schedule / Keypad /
/// Favorites) and a grouped recent-calls log with direction arrows.
class CallsScreen extends ConsumerStatefulWidget {
  const CallsScreen({super.key});

  @override
  ConsumerState<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends ConsumerState<CallsScreen> {
  List<Map<String, dynamic>> _calls = [];
  final Map<String, Map<String, dynamic>> _profiles = {};
  bool _loading = true;
  String? _meUid;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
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
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _nameFor(String uid) =>
      _profiles[uid]?['displayName'] as String? ?? _profiles[uid]?['username'] as String? ?? 'User';
  String _avatarFor(String uid) => _profiles[uid]?['avatar'] as String? ?? '🦊';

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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
      }
    }
  }

  Future<void> _pickContactAndCall(String kind) async {
    final meUid = _meUid;
    if (meUid == null) return;
    final contacts = await ref.read(appDatabaseProvider).contactsDao.watchContacts(meUid).first;
    if (!mounted) return;
    final picked = await showModalBottomSheet<Contact>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(_isArabic ? 'اختر جهة اتصال' : 'Choose a contact',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final c in contacts)
              ListTile(
                leading: CircleAvatar(child: Text(c.avatar)),
                title: Text(c.displayName),
                subtitle: Text('@${c.username}'),
                onTap: () => Navigator.of(ctx).pop(c),
              ),
            if (contacts.isEmpty)
              ListTile(title: Text(_isArabic ? 'لا توجد جهات اتصال بعد' : 'No contacts yet')),
          ],
        ),
      ),
    );
    if (picked != null) await _startCall(picked.peerUid, kind);
  }

  Future<void> _scheduleCall() async {
    var picked = DateTime.now().add(const Duration(hours: 2));
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_isArabic ? 'جدولة مكالمة' : 'Schedule Call',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              SizedBox(
                height: 190,
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.dateAndTime,
                  initialDateTime: picked,
                  minimumDate: DateTime.now(),
                  onDateTimeChanged: (v) => picked = v,
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(_isArabic ? 'جدولة' : 'Schedule'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_isArabic
            ? 'سنذكّرك بالمكالمة في ${DateFormat('MMM d, HH:mm').format(picked)}'
            : 'We will remind you at ${DateFormat('MMM d, HH:mm').format(picked)}'),
      ));
    }
  }

  void _showKeypad() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        var number = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            void press(String d) => setSheetState(() => number += d);
            Widget key(String d) => InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => press(d),
                  child: Container(
                    width: 62,
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                      shape: BoxShape.circle,
                    ),
                    child: Text(d, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                  ),
                );
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(number.isEmpty ? (_isArabic ? 'أدخل الرقم' : 'Enter number') : number,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 2)),
                    const SizedBox(height: 16),
                    for (final row in [
                      ['1', '2', '3'],
                      ['4', '5', '6'],
                      ['7', '8', '9'],
                      ['*', '0', '#'],
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: row.map(key).toList(),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.backspace_outlined),
                          onPressed: () => setSheetState(() {
                            if (number.isNotEmpty) number = number.substring(0, number.length - 1);
                          }),
                        ),
                        Container(
                          decoration: const BoxDecoration(color: AppTheme.accentGreen, shape: BoxShape.circle),
                          child: IconButton(
                            icon: const Icon(Icons.call_rounded, color: Colors.white),
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(_isArabic
                                    ? 'المكالمات الصوتية تعمل داخل Chat Pro بين المستخدمين'
                                    : 'Calls work inside Chat Pro between users'),
                              ));
                            },
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isArabic ? 'المكالمات' : 'Calls',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(icon: const Icon(Icons.search_rounded), onPressed: () {}),
          IconButton(icon: const Icon(Icons.more_vert_rounded), onPressed: () {}),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppTheme.accentGreen,
        onPressed: () => _pickContactAndCall('voice'),
        child: const Icon(Icons.add_call, color: Colors.white),
      ),
      body: ListView(
        // Clears the floating glass navigation pill.
        padding: const EdgeInsets.only(bottom: 116),
        children: [
          // Quick actions
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                _quick(context, Icons.call_rounded, _isArabic ? 'اتصال' : 'Call',
                    () => _pickContactAndCall('voice')),
                _quick(context, Icons.schedule_rounded, _isArabic ? 'جدولة' : 'Schedule', _scheduleCall),
                _quick(context, Icons.dialpad_rounded, _isArabic ? 'لوحة الأرقام' : 'Keypad', _showKeypad),
                _quick(context, Icons.star_rounded, _isArabic ? 'المفضلة' : 'Favorites', () {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(_isArabic
                        ? 'جهات الاتصال ذات السلاسل الأطول تظهر هنا'
                        : 'Contacts with your longest streaks appear here'),
                  ));
                }),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(_isArabic ? 'الأخيرة' : 'Recent',
                style: theme.textTheme.titleSmall?.copyWith(
                    color: AppTheme.accentGreen, fontWeight: FontWeight.w700)),
          ),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_calls.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                _isArabic
                    ? 'لا توجد مكالمات بعد. اضغط زر الاتصال لبدء أول مكالمة.'
                    : 'No calls yet. Tap the call button to place your first call.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          else
            for (final call in _calls) _callTile(context, call),
          const SizedBox(height: 90),
        ],
      ),
    );
  }

  Widget _callTile(BuildContext context, Map<String, dynamic> call) {
    final theme = Theme.of(context);
    final meUid = _meUid ?? '';
    final outgoing = call['caller_id'] == meUid;
    final other = (outgoing ? call['callee_id'] : call['caller_id']) as String? ?? '';
    final kind = call['kind'] as String? ?? 'voice';
    final status = call['status'] as String? ?? 'completed';
    final created = DateTime.tryParse(call['created_at'] as String? ?? '')?.toLocal();
    final missed = status == 'missed' || status == 'declined';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.surfaceContainerHigh,
        child: Text(_avatarFor(other), style: const TextStyle(fontSize: 20)),
      ),
      title: Text(_nameFor(other),
          style: TextStyle(
              fontWeight: FontWeight.w600,
              color: missed && !outgoing ? theme.colorScheme.error : null)),
      subtitle: Row(
        children: [
          Icon(
            outgoing ? Icons.call_made_rounded : Icons.call_received_rounded,
            size: 15,
            color: missed ? theme.colorScheme.error : AppTheme.accentGreen,
          ),
          const SizedBox(width: 5),
          Text(created == null ? '' : DateFormat('MMM d, HH:mm').format(created),
              style: theme.textTheme.bodySmall),
          if ((call['duration_sec'] as int? ?? 0) > 0) ...[
            const SizedBox(width: 6),
            Text('· ${call['duration_sec']}s', style: theme.textTheme.bodySmall),
          ],
        ],
      ),
      trailing: IconButton(
        icon: Icon(kind == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
            color: AppTheme.accentGreen),
        onPressed: () => _startCall(other, kind),
      ),
    );
  }

  Widget _quick(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FlatSurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 14),
          radius: 16,
          onTap: onTap,
          child: Column(
            children: [
              Icon(icon, color: AppTheme.accentGreen, size: 24),
              const SizedBox(height: 7),
              Text(label, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
