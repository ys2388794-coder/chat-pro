import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/theme/app_theme.dart';

/// WhatsApp-style contact / group info: large avatar hero, quick actions,
/// media strip, starred/manage-storage rows, privacy & safety toggles.
class ContactInfoScreen extends ConsumerStatefulWidget {
  const ContactInfoScreen({
    super.key,
    required this.conversationId,
    this.peerUid,
    required this.title,
    this.avatar = '💬',
    this.kind,
  });

  final String conversationId;
  final String? peerUid;
  final String title;
  final String avatar;
  final String? kind;

  @override
  ConsumerState<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends ConsumerState<ContactInfoScreen> {
  bool _muted = false;
  bool _mediaVisibility = true;
  bool _disappearing = false;
  String? _username;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  bool get _isGroup => widget.kind == 'group' || widget.kind == 'community';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    if (me == null) return;
    final settings = db.settingsDao;
    final id = widget.conversationId;
    final results = await Future.wait<String?>([
      settings.getString('mute_$id'),
      settings.getString('media_vis_$id'),
      settings.getString('disappearing_$id'),
    ]);
    if (widget.peerUid != null) {
      final peer = await ref
          .read(relayRepositoryProvider)
          .fetchAndCachePeerProfile(me.uid, widget.peerUid!);
      if (peer != null && mounted) {
        setState(() => _username = peer['username'] as String?);
      }
    }
    if (mounted) {
      setState(() {
        _muted = results[0] == '1';
        _mediaVisibility = results[1] != '0';
        _disappearing = results[2] == '1';
      });
    }
  }

  Future<void> _setSetting(String key, bool value, void Function(bool) apply) async {
    setState(() => apply(value));
    final db = ref.read(appDatabaseProvider);
    await db.settingsDao.setString('${key}_${widget.conversationId}', value ? '1' : '0');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final db = ref.watch(appDatabaseProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isGroup
            ? (_isArabic ? 'معلومات المجموعة' : 'Group info')
            : (_isArabic ? 'معلومات جهة الاتصال' : 'Contact info')),
      ),
      body: StreamBuilder<LocalAccount?>(
        stream: db.accountsDao.watchAllAccounts().map(
              (list) => list.where((a) => a.isActive).firstOrNull ?? list.firstOrNull,
            ),
        builder: (context, accSnap) {
          final me = accSnap.data;
          return ListView(
            children: [
              const SizedBox(height: 12),
              Center(
                child: CircleAvatar(
                  radius: 52,
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  child: Text(widget.avatar, style: const TextStyle(fontSize: 48)),
                ),
              ),
              const SizedBox(height: 14),
              Text(widget.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              if (_username != null)
                Text('@$_username',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.accentBlue)),
              const SizedBox(height: 18),
              // Quick actions
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _action(context, Icons.call_rounded, _isArabic ? 'صوتية' : 'Voice'),
                    _action(context, Icons.videocam_rounded, _isArabic ? 'فيديو' : 'Video'),
                    _action(context, Icons.search_rounded, _isArabic ? 'بحث' : 'Search'),
                    _action(context, Icons.share_rounded, _isArabic ? 'مشاركة' : 'Share', onTap: () {
                      SharePlus.instance.share(
                        ShareParams(text: '${widget.title} on Chat Pro'),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // Media strip
              if (me != null)
                StreamBuilder<List<Message>>(
                  stream: db.messagesDao.watchMessages(me.uid, widget.conversationId),
                  builder: (context, snap) {
                    final media = (snap.data ?? []).where((m) => m.type == 'image').take(8).toList();
                    final storageKb = (snap.data ?? []).fold<int>(0, (s, m) => s + (m.fileSizeBytes ?? 0)) ~/ 1024;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(context, _isArabic ? 'الوسائط والروابط والمستندات' : 'Media, links and docs'),
                        if (media.isEmpty)
                          _row(context, Icons.photo_library_outlined,
                              _isArabic ? 'لا توجد وسائط بعد' : 'No media shared yet', null)
                        else
                          SizedBox(
                            height: 76,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: media.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (_, i) => Container(
                                width: 76,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.image_rounded, size: 30),
                              ),
                            ),
                          ),
                        _row(context, Icons.storage_rounded,
                            _isArabic ? 'إدارة التخزين' : 'Manage storage',
                            '${storageKb} KB ${_isArabic ? 'على هذا الجهاز' : 'on this device'}'),
                      ],
                    );
                  },
                ),
              _row(context, Icons.star_rounded, _isArabic ? 'الرسائل المميزة' : 'Starred messages', null),
              const SizedBox(height: 8),
              _sectionTitle(context, _isArabic ? 'الخصوصية والأمان' : 'Privacy & security'),
              SwitchListTile(
                secondary: const Icon(Icons.notifications_off_outlined),
                title: Text(_isArabic ? 'كتم الإشعارات' : 'Mute notifications'),
                value: _muted,
                onChanged: (v) => _setSetting('mute', v, (x) => _muted = x),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.photo_outlined),
                title: Text(_isArabic ? 'ظهور الوسائط في المعرض' : 'Media visibility'),
                value: _mediaVisibility,
                onChanged: (v) => _setSetting('media_vis', v, (x) => _mediaVisibility = x),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.timer_outlined),
                title: Text(_isArabic ? 'الرسائل ذاتية الاختفاء' : 'Disappearing messages'),
                subtitle: Text(_isArabic ? 'تختفي بعد 7 أيام' : 'Disappear after 7 days'),
                value: _disappearing,
                onChanged: (v) => _setSetting('disappearing', v, (x) => _disappearing = x),
              ),
              ListTile(
                leading: const Icon(Icons.lock_rounded, color: AppTheme.accentGreen),
                title: Text(_isArabic ? 'التشفير من الطرف إلى الطرف' : 'End-to-end encrypted'),
                subtitle: Text(_isArabic
                    ? 'الرسائل والمكالمات محمية بتشفير الطرف إلى الطرف'
                    : 'Messages and calls are secured with end-to-end encryption'),
                trailing: const Icon(Icons.verified_user_rounded, color: AppTheme.accentGreen),
              ),
              if (me != null)
                SwitchListTile(
                  secondary: const Icon(Icons.lock_person_outlined),
                  title: Text(_isArabic ? 'قفل المحادثة' : 'Chat lock'),
                  value: false,
                  onChanged: (v) async {
                    await db.chatsDao.toggleLockChat(me.uid, widget.conversationId, v);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(v
                            ? (_isArabic ? 'تم قفل المحادثة' : 'Chat locked')
                            : (_isArabic ? 'تم إلغاء القفل' : 'Chat unlocked')),
                      ));
                    }
                  },
                ),
              if (!_isGroup && widget.peerUid != null) ...[
                const SizedBox(height: 8),
                ListTile(
                  leading: Icon(Icons.block_rounded, color: theme.colorScheme.error),
                  title: Text(_isArabic ? 'حظر' : 'Block',
                      style: TextStyle(color: theme.colorScheme.error)),
                  onTap: () async {
                    final meNow = me;
                    if (meNow == null) return;
                    try {
                      await ref.read(relayRepositoryProvider).setBlockUser(meNow.uid, widget.peerUid!, true);
                      if (context.mounted) Navigator.of(context).pop();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
                        );
                      }
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.report_outlined, color: theme.colorScheme.error),
                  title: Text(_isArabic ? 'إبلاغ' : 'Report',
                      style: TextStyle(color: theme.colorScheme.error)),
                  onTap: () async {
                    final meNow = me;
                    if (meNow == null) return;
                    try {
                      await ref.read(relayRepositoryProvider).submitReport(
                        reporterUid: meNow.uid,
                        targetType: 'user',
                        targetId: widget.peerUid!,
                        reason: 'Reported from contact info',
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(_isArabic ? 'تم إرسال البلاغ. شكراً لك.' : 'Report submitted. Thank you.'),
                        ));
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
                        );
                      }
                    }
                  },
                ),
              ],
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: AppTheme.accentGreen,
                fontWeight: FontWeight.w700,
              )),
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, String? trailing) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: trailing == null
          ? const Icon(Icons.chevron_right_rounded)
          : Text(trailing, style: Theme.of(context).textTheme.bodySmall),
    );
  }

  Widget _action(BuildContext context, IconData icon, String label, {VoidCallback? onTap}) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FlatSurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 12),
          radius: 14,
          onTap: onTap ?? () {},
          child: Column(
            children: [
              Icon(icon, color: AppTheme.accentGreen),
              const SizedBox(height: 6),
              Text(label, style: theme.textTheme.labelMedium),
            ],
          ),
        ),
      ),
    );
  }
}
