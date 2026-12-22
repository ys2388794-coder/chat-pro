part of 'contact_info_screen.dart';

/// Per-chat notifications: the mute switch the chat list reads, and the
/// per-contact call mute the incoming-call route reads. Moved out of the
/// contact screen's file so that file holds the contact.
enum _InfoMenuAction { shareContact, clearChat, leaveChat }

/// Per-chat notifications: the mute switch the chat list reads, and the
/// per-contact call mute the incoming-call route reads.
class _ChatNotificationsScreen extends ConsumerStatefulWidget {
  const _ChatNotificationsScreen({
    required this.conversationId,
    required this.peerUid,
    required this.title,
  });

  final String conversationId;
  final String? peerUid;
  final String title;

  @override
  ConsumerState<_ChatNotificationsScreen> createState() =>
      _ChatNotificationsScreenState();
}

class _ChatNotificationsScreenState
    extends ConsumerState<_ChatNotificationsScreen> {
  bool _muted = false;
  bool _muteCalls = false;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = ref.read(appDatabaseProvider).settingsDao;
    final raw = await settings.getString('mute_until_${widget.conversationId}');
    final until = DateTime.tryParse(raw ?? '');
    final peerUid = widget.peerUid;
    final calls = peerUid == null
        ? false
        : await settings.getString('mute_calls_$peerUid') == 'true';
    if (!mounted) return;
    setState(() {
      _muted = until != null && until.isAfter(DateTime.now());
      _muteCalls = calls;
    });
  }

  Future<void> _setMuted(bool muted) async {
    final settings = ref.read(appDatabaseProvider).settingsDao;
    if (muted) {
      await settings.setString(
        'mute_until_${widget.conversationId}',
        DateTime(2100).toIso8601String(),
      );
    } else {
      await settings.remove('mute_until_${widget.conversationId}');
    }
    if (mounted) setState(() => _muted = muted);
  }

  Future<void> _setMuteCalls(bool muted) async {
    final peerUid = widget.peerUid;
    if (peerUid == null) return;
    await ref
        .read(appDatabaseProvider)
        .settingsDao
        .setString('mute_calls_$peerUid', '$muted');
    if (mounted) setState(() => _muteCalls = muted);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_t('Notifications', 'الإشعارات')),
            Text(
              widget.title,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_off_outlined),
            title: Text(_t('Mute notifications', 'كتم الإشعارات')),
            subtitle: Text(
              _t(
                'Silences this chat. The chat list shows it as muted.',
                'يكتم هذه المحادثة، وتظهر مكتومة في قائمة المحادثات.',
              ),
            ),
            value: _muted,
            onChanged: _setMuted,
          ),
          if (widget.peerUid != null)
            SwitchListTile(
              secondary: const Icon(Icons.phone_disabled_outlined),
              title: Text(_t('Mute calls', 'كتم المكالمات')),
              subtitle: Text(
                _t(
                  'Incoming calls from this contact will not ring.',
                  'لن ترن مكالمات هذا الشخص.',
                ),
              ),
              value: _muteCalls,
              onChanged: _setMuteCalls,
            ),
        ],
      ),
    );
  }
}
