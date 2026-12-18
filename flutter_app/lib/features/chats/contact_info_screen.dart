import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart';
import '../../core/supabase/supabase_service.dart';
import '../social/contact_actions.dart';
import '../../core/theme/dark_trust.dart';
import 'attachment_upload.dart';

/// Contact / group info, laid out like WhatsApp's about-the-contact screen:
///
///  * a round avatar hero, the name, then the about line;
///  * Share and Search as filled circles with their labels underneath;
///  * the identity rows the peer's own profile carries (phone, Other, links);
///  * "Media, links and docs" with a count and a thumbnail strip;
///  * the chat settings list, then Block and Report in the error colour.
///
/// Every row is wired to something the app actually does. Rows for features
/// this tree does not have are absent rather than decorative: there is no
/// business-account flag, no media-visibility consumer, no group creation from
/// a contact, and no lists, so those rows are not here.
class ContactInfoScreen extends ConsumerStatefulWidget {
  const ContactInfoScreen({
    super.key,
    required this.conversationId,
    this.peerUid,
    required this.title,
    this.avatar = '',
    this.kind,
    this.onSearchRequested,
  });

  final String conversationId;
  final String? peerUid;
  final String title;
  final String avatar;
  final String? kind;

  /// Closes this screen and opens the thread's own search. The chat screen
  /// owns that search field, so it passes its toggle in here.
  final VoidCallback? onSearchRequested;

  @override
  ConsumerState<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends ConsumerState<ContactInfoScreen> {
  Map<String, dynamic>? _profile;
  Map<String, dynamic> _details = const <String, dynamic>{};
  bool _isLocked = false;
  bool _isBlocked = false;
  bool _muted = false;
  bool _otherExpanded = false;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  bool get _isGroup => widget.kind == 'group' || widget.kind == 'community';
  String _t(String en, String ar) => _isArabic ? ar : en;
  String get _name =>
      widget.title.trim().isEmpty ? widget.conversationId : widget.title;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    if (me == null) return;
    final conversation = await db.chatsDao.getConversation(
      me.uid,
      widget.conversationId,
    );
    final muteUntil = await db.settingsDao.getString(
      'mute_until_${widget.conversationId}',
    );
    final peerUid = widget.peerUid;
    var blocked = false;
    Map<String, dynamic>? profile;
    if (peerUid != null) {
      final contact = await db.contactsDao.getContact(me.uid, peerUid);
      blocked = contact?.isBlocked ?? false;
      try {
        // Fresh read: the profile details (phone, work, links) are what the
        // rows below show, and the cached contact row does not carry them.
        profile = await ref
            .read(relayRepositoryProvider)
            .fetchAndCachePeerProfile(me.uid, peerUid, forceRefresh: true);
      } catch (_) {
        profile = null;
      }
    }
    if (!mounted) return;
    final until = DateTime.tryParse(muteUntil ?? '');
    setState(() {
      _isLocked = conversation?.isLocked ?? false;
      _muted = until != null && until.isAfter(DateTime.now());
      _isBlocked = blocked;
      _profile = profile;
      _details =
          (profile?['details'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
    });
  }

  // ── Peer profile fields ────────────────────────────────────────────────────

  /// The peer's own privacy switch for this block of fields. `contacts` counts
  /// as visible: this screen only opens from a chat with them.
  String _privacy(String key) {
    final privacy = _details['privacy'];
    if (privacy is Map) return privacy[key] as String? ?? 'everyone';
    return 'everyone';
  }

  bool get _detailsVisible => _privacy('details') != 'nobody';
  bool get _linksVisible => _privacy('links') != 'nobody';

  String get _about {
    final bio = (_profile?['bio'] as String? ?? '').trim();
    if (bio.isNotEmpty) return bio;
    final username = (_profile?['username'] as String? ?? '').trim();
    return username.isEmpty ? '' : '@$username';
  }

  String get _phone =>
      _detailsVisible ? (_details['phone'] as String? ?? '').trim() : '';

  /// Work, education, location and the handle, for the expandable Other row.
  List<MapEntry<String, String>> get _otherFacts {
    if (!_detailsVisible) return const [];
    final facts = <MapEntry<String, String>>[];
    void add(String label, String? value) {
      final clean = (value ?? '').trim();
      if (clean.isNotEmpty) facts.add(MapEntry(label, clean));
    }

    add(_t('Work', 'العمل'), _details['work'] as String?);
    add(_t('Education', 'التعليم'), _details['education'] as String?);
    add(_t('Location', 'الموقع'), _details['location'] as String?);
    final username = (_profile?['username'] as String? ?? '').trim();
    if (username.isNotEmpty) {
      add(_t('Username', 'اسم المستخدم'), '@$username');
    }
    return facts;
  }

  /// The peer's links: their social links first, then any URL in the bio.
  List<String> get _links {
    if (!_linksVisible) return const [];
    final links = <String>[];
    final social = _details['socialLinks'];
    if (social is Map) {
      for (final value in social.values) {
        final url = value.toString().trim();
        if (url.isNotEmpty) links.add(url);
      }
    }
    for (final match in RegExp(
      r'https?://[^\s]+',
    ).allMatches(_profile?['bio'] as String? ?? '')) {
      links.add(match.group(0)!);
    }
    return links.toSet().toList();
  }

  /// A safety number for the peer's published identity key, so the Security
  /// row can show something real to compare out of band.
  String get _securityCode {
    final key = (_profile?['identityKey'] as String? ?? '').trim();
    if (key.isEmpty) return '';
    final digest = sha256.convert(utf8.encode(key)).bytes.take(16).toList();
    final hex = digest
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)]
        .join(' ');
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  void _openSearch() {
    final callback = widget.onSearchRequested;
    if (callback == null) return;
    Navigator.of(context).maybePop();
    callback();
  }

  void _shareContact() {
    SharePlus.instance.share(
      ShareParams(
        text: _isArabic ? '$_name على Chat Pro' : '$_name on Chat Pro',
      ),
    );
  }

  Future<void> _toggleLock(bool locked) async {
    final me = await ref
        .read(appDatabaseProvider)
        .accountsDao
        .getActiveAccount();
    if (me == null) return;
    await ref
        .read(appDatabaseProvider)
        .chatsDao
        .toggleLockChat(me.uid, widget.conversationId, locked);
    if (!mounted) return;
    setState(() => _isLocked = locked);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          locked
              ? _t('Chat locked', 'تم قفل المحادثة')
              : _t('Chat unlocked', 'تم إلغاء القفل'),
        ),
      ),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final answer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(_t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: destructive
                ? TextButton.styleFrom(foregroundColor: scheme.error)
                : null,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _toggleBlock() async {
    final peerUid = widget.peerUid;
    if (peerUid == null) return;
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    if (me == null) return;
    final blocked = _isBlocked;
    final confirmed = await _confirm(
      title: blocked
          ? _t('Unblock $_name?', 'إلغاء حظر $_name؟')
          : _t('Block $_name?', 'حظر $_name؟'),
      message: blocked
          ? _t(
              'They will be able to message and call you again.',
              'سيتمكن من مراسلتك والاتصال بك مرة أخرى.',
            )
          : _t(
              'Blocked contacts cannot message or call you.',
              'جهات الاتصال المحظورة لا تستطيع مراسلتك أو الاتصال بك.',
            ),
      confirmLabel: blocked ? _t('Unblock', 'إلغاء الحظر') : _t('Block', 'حظر'),
      destructive: !blocked,
    );
    if (!confirmed) return;
    // The local row is what the senders check; the server row keeps the block
    // in place across devices when the backend is reachable.
    await db.contactsDao.setBlocked(me.uid, peerUid, !blocked);
    try {
      await ContactActions.setBlocked(me.uid, peerUid, !blocked);
    } catch (_) {
      // Offline: the local block above still holds on this device.
    }
    if (!mounted) return;
    setState(() => _isBlocked = !blocked);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          blocked
              ? _t('$_name unblocked', 'تم إلغاء حظر $_name')
              : _t('$_name blocked', 'تم حظر $_name'),
        ),
      ),
    );
  }

  Future<void> _reportPeer() async {
    final peerUid = widget.peerUid;
    if (peerUid == null) return;
    final me = await ref
        .read(appDatabaseProvider)
        .accountsDao
        .getActiveAccount();
    if (me == null) return;
    if (!supabaseService.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t('Reporting needs a connection.', 'الإبلاغ يحتاج إلى اتصال.'),
          ),
        ),
      );
      return;
    }
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                _t('Report reason', 'سبب الإبلاغ'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final option in ContactActions.reportReasons)
              ListTile(
                title: Text(option),
                onTap: () => Navigator.of(ctx).pop(option),
              ),
          ],
        ),
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await ContactActions.reportUser(
        myUid: me.uid,
        peerUid: peerUid,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'Report submitted. Thanks for keeping Chat Pro safe.',
              'تم إرسال البلاغ. شكراً لمساعدتنا في الحفاظ على أمان Chat Pro.',
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(error, isArabic: _isArabic)),
        ),
      );
    }
  }

  Future<void> _clearChat() async {
    final me = await ref
        .read(appDatabaseProvider)
        .accountsDao
        .getActiveAccount();
    if (me == null) return;
    final confirmed = await _confirm(
      title: _t('Clear chat?', 'مسح المحادثة؟'),
      message: _t(
        'All messages in this chat will be deleted from this device.',
        'سيتم حذف كل رسائل هذه المحادثة من هذا الجهاز.',
      ),
      confirmLabel: _t('Clear', 'مسح'),
      destructive: true,
    );
    if (!confirmed) return;
    await ref
        .read(appDatabaseProvider)
        .messagesDao
        .clearChatHistory(me.uid, widget.conversationId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_t('Chat cleared', 'تم مسح المحادثة'))),
    );
  }

  /// Leaves the conversation on the server.
  ///
  /// The database no longer lets one person wipe a conversation others are
  /// still in: it deletes the row only when the last member leaves, and
  /// answers true for that case and false when others remain. Both answers end
  /// the same way here — this device drops its copy and goes back to the list.
  Future<void> _leaveConversation() async {
    final db = ref.read(appDatabaseProvider);
    final me = await db.accountsDao.getActiveAccount();
    if (me == null) return;
    final isGroup = _isGroup;
    final confirmed = await _confirm(
      title: isGroup
          ? _t('Leave group?', 'خروج من المجموعة؟')
          : _t('Leave chat?', 'خروج من المحادثة؟'),
      message: isGroup
          ? _t(
              'You will stop receiving this group\'s messages, and it will be '
                  'removed from this device.',
              'مش هتستقبل رسائل المجموعة دي تاني، وهتتشال من الجهاز.',
            )
          : _t(
              'You will stop receiving messages in this chat, and it will be '
                  'removed from this device.',
              'مش هتستقبل رسائل المحادثة دي تاني، وهتتشال من الجهاز.',
            ),
      confirmLabel: isGroup
          ? _t('Leave group', 'خروج من المجموعة')
          : _t('Leave chat', 'خروج من المحادثة'),
      destructive: true,
    );
    if (!confirmed) return;

    final supabase = ref.read(supabaseServiceProvider);
    try {
      await supabase.ensureInitialized();
      await supabase.client.rpc(
        'leave_conversation',
        params: {'p_conversation_id': widget.conversationId},
      );
    } catch (e) {
      // Another device may have left first. The database then answers "not a
      // member", which is the outcome this device wanted anyway.
      if (!_isNotMember(e)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e, isArabic: _isArabic))),
        );
        return;
      }
    }

    await db.messagesDao.clearChatHistory(me.uid, widget.conversationId);
    await db.chatsDao.deleteConversation(me.uid, widget.conversationId);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// True when the refusal is "this account is not in the conversation any
  /// more", which means the leave already happened somewhere else.
  ///
  /// The server raises exactly `not a member`. The looser checks are a fallback
  /// for a code that arrives with underscores or with a longer sentence around
  /// it, so a wording change on the server does not turn "already left" into an
  /// error the person has to read.
  static bool _isNotMember(Object error) {
    final text = error is PostgrestException
        ? '${error.code} ${error.message} ${error.details ?? ''} ${error.hint ?? ''}'
        : error.toString();
    final lower = text.toLowerCase();
    if (lower.contains('not a member')) return true;
    final spaced = lower.replaceAll('_', ' ');
    return spaced.contains('not member') ||
        spaced.contains('not in conversation');
  }

  Future<void> _showSecurityCode() async {
    final code = _securityCode;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('Security code', 'رمز الأمان')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t(
                'Compare this code with $_name in person or on another '
                    'channel to verify the connection.',
                'قارن هذا الرمز مع $_name شخصياً أو عبر قناة أخرى للتحقق.',
              ),
            ),
            const SizedBox(height: 16),
            SelectableText(
              code.isEmpty ? _t('Not published yet.', 'لم يُنشر بعد.') : code,
              textDirection: TextDirection.ltr,
              style: Theme.of(ctx).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(_t('Close', 'إغلاق')),
          ),
        ],
      ),
    );
  }

  // ── Layout ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final db = ref.watch(appDatabaseProvider);

    return Scaffold(
      appBar: AppBar(actions: [_overflowMenu()]),
      body: StreamBuilder<LocalAccount?>(
        stream: db.accountsDao.watchAllAccounts().map(
          (list) =>
              list.where((a) => a.isActive).firstOrNull ?? list.firstOrNull,
        ),
        builder: (context, accountSnap) {
          final me = accountSnap.data;
          if (me == null) {
            return ListView(children: [_hero(theme)]);
          }
          return StreamBuilder<List<Message>>(
            stream: db.messagesDao.watchMessages(me.uid, widget.conversationId),
            builder: (context, messageSnap) {
              final messages = messageSnap.data ?? const <Message>[];
              return ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  _hero(theme),
                  ..._identityRows(theme),
                  _mediaSection(theme, messages),
                  ..._settingsSection(theme, messages),
                  if (!_isGroup && widget.peerUid != null)
                    ..._dangerRows(theme),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _hero(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(
        children: [
          CircleAvatar(
            radius: 56,
            backgroundColor: scheme.surfaceContainerHigh,
            child: _avatarChild(theme, 52),
          ),
          const SizedBox(height: 20),
          Text(
            _name,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: DarkTrust.text,
            ),
          ),
          if (_about.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _about,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _circleAction(
                theme,
                icon: Icons.forward_rounded,
                label: _t('Share', 'مشاركة'),
                onTap: _shareContact,
              ),
              if (widget.onSearchRequested != null) ...[
                const SizedBox(width: 28),
                _circleAction(
                  theme,
                  icon: Icons.search_rounded,
                  label: _t('Search', 'بحث'),
                  onTap: _openSearch,
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  /// Avatars in this app are a photo URL, an emoji, or nothing. Nothing draws
  /// the person silhouette rather than a stand-in glyph.
  Widget _avatarChild(ThemeData theme, double size) {
    final avatar = widget.avatar.trim();
    Widget silhouette() => Icon(
      Icons.person_rounded,
      size: size * 0.8,
      color: DarkTrust.textMuted,
    );
    if (avatar.startsWith('http')) {
      return ClipOval(
        child: Image.network(
          avatar,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => silhouette(),
        ),
      );
    }
    if (avatar.isEmpty) return silhouette();
    return Text(avatar, style: TextStyle(fontSize: size));
  }

  Widget _circleAction(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final scheme = theme.colorScheme;
    // The label is part of the button: tapping the word does the same thing as
    // tapping the circle.
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: scheme.onSurface),
            ),
            const SizedBox(height: 8),
            Text(label, style: theme.textTheme.labelMedium),
          ],
        ),
      ),
    );
  }

  List<Widget> _identityRows(ThemeData theme) {
    final rows = <Widget>[];
    final phone = _phone;
    if (phone.isNotEmpty) {
      rows.add(_infoRow(theme, icon: Icons.call_outlined, value: _ltr(phone)));
    }
    final facts = _otherFacts;
    if (facts.isNotEmpty) {
      rows.add(_otherRow(theme, facts));
    }
    for (final link in _links) {
      rows.add(
        _infoRow(
          theme,
          icon: Icons.public_rounded,
          value: _ltr(link),
          link: true,
          onTap: () =>
              launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
        ),
      );
    }
    return rows;
  }

  Widget _otherRow(ThemeData theme, List<MapEntry<String, String>> facts) {
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _otherExpanded = !_otherExpanded),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 12),
            child: Row(
              children: [
                Icon(
                  Icons.interests_outlined,
                  size: 22,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Text(
                    _t('Other', 'أخرى'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Icon(
                  _otherExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 22,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_otherExpanded)
          for (final fact in facts)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(68, 4, 24, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fact.key,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(_ltr(fact.value), style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
      ],
    );
  }

  Widget _infoRow(
    ThemeData theme, {
    required IconData icon,
    required String value,
    bool link = false,
    VoidCallback? onTap,
  }) {
    final scheme = theme.colorScheme;
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 14, 24, 14),
      child: Row(
        children: [
          Icon(icon, size: 22, color: scheme.onSurfaceVariant),
          const SizedBox(width: 22),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                color: link ? scheme.primary : scheme.onSurface,
                fontWeight: link ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }

  Widget _mediaSection(ThemeData theme, List<Message> messages) {
    final scheme = theme.colorScheme;
    final media = messages.where(_isMedia).toList();
    final links = <String>{};
    for (final message in messages) {
      if (message.maxViews > 0 ||
          message.type == 'image' ||
          message.type == 'file')
        continue;
      for (final match in RegExp(r'https?://[^\s]+').allMatches(message.body)) {
        links.add(match.group(0)!);
      }
    }
    final documents = messages
        .where((m) => m.type == 'file' && m.maxViews == 0)
        .length;
    final count = media.length + links.length + documents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MediaGalleryScreen(
                conversationId: widget.conversationId,
                title: _name,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _t('Media, links and docs', 'الوسائط والروابط والمستندات'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  _ltr('$count'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _isArabic
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 22,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (media.isNotEmpty)
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: media.length > 12 ? 12 : media.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, index) => _thumb(theme, media[index]),
            ),
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _thumb(ThemeData theme, Message message) {
    final scheme = theme.colorScheme;
    final placeholder = Container(
      color: scheme.surfaceContainerLow,
      child: Icon(
        Icons.image_rounded,
        size: 26,
        color: scheme.onSurfaceVariant,
      ),
    );
    final path = message.localFilePath;
    Widget child;
    if (message.type == 'image') {
      child = _privatePhoto(message, _isArabic);
    } else if (path != null && File(path).existsSync()) {
      child = Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else {
      final url = _mediaUrl(message);
      child = url == null
          ? placeholder
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
            );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(width: 64, height: 64, child: child),
    );
  }

  List<Widget> _settingsSection(ThemeData theme, List<Message> messages) {
    final storageBytes = messages.fold<int>(
      0,
      (total, message) => total + (message.fileSizeBytes ?? 0),
    );
    return [
      const SizedBox(height: 8),
      _settingsRow(
        theme,
        icon: Icons.folder_copy_outlined,
        title: _t('Manage storage', 'إدارة التخزين'),
        subtitle: storageBytes <= 0
            ? _t('No attachments yet', 'لا مرفقات بعد')
            : _ltr(_sizeLabel(storageBytes)),
      ),
      _settingsRow(
        theme,
        icon: Icons.notifications_none_rounded,
        title: _t('Notifications', 'الإشعارات'),
        subtitle: _muted ? _t('Muted', 'مكتومة') : _t('On', 'مفعّلة'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _ChatNotificationsScreen(
              conversationId: widget.conversationId,
              peerUid: widget.peerUid,
              title: _name,
            ),
          ),
        ),
      ),
      _settingsRow(
        theme,
        icon: Icons.info_outline_rounded,
        title: _t('Security', 'الأمان'),
        subtitle: _t('View the security code', 'اعرض رمز الأمان'),
        onTap: _showSecurityCode,
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 6, 16, 6),
        child: Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 22,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 22),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t('Chat lock', 'قفل المحادثة'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _t(
                      'Lock and hide this chat on this device.',
                      'اقفل هذه المحادثة وأخفها على هذا الجهاز.',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Switch(value: _isLocked, onChanged: _toggleLock),
          ],
        ),
      ),
    ];
  }

  List<Widget> _dangerRows(ThemeData theme) {
    final scheme = theme.colorScheme;
    return [
      const SizedBox(height: 8),
      Divider(height: 1, thickness: 0.5, color: theme.dividerColor),
      _settingsRow(
        theme,
        icon: _isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
        title: _isBlocked ? _t('Unblock', 'إلغاء الحظر') : _t('Block', 'حظر'),
        color: scheme.error,
        onTap: _toggleBlock,
      ),
      _settingsRow(
        theme,
        icon: Icons.thumb_down_alt_outlined,
        title: _t('Report', 'إبلاغ'),
        color: scheme.error,
        onTap: _reportPeer,
      ),
    ];
  }

  Widget _settingsRow(
    ThemeData theme, {
    required IconData icon,
    required String title,
    String? subtitle,
    Color? color,
    VoidCallback? onTap,
  }) {
    final scheme = theme.colorScheme;
    final foreground = color ?? scheme.onSurface;
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 12),
      child: Row(
        children: [
          Icon(icon, size: 22, color: color ?? scheme.onSurfaceVariant),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: foreground,
                    fontWeight: color == null ? null : FontWeight.w600,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }

  Widget _overflowMenu() {
    return PopupMenuButton<_InfoMenuAction>(
      tooltip: _t('More options', 'خيارات'),
      icon: const Icon(Icons.more_vert_rounded),
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: (action) {
        switch (action) {
          case _InfoMenuAction.shareContact:
            _shareContact();
          case _InfoMenuAction.clearChat:
            _clearChat();
          case _InfoMenuAction.leaveChat:
            _leaveConversation();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _InfoMenuAction.shareContact,
          child: Text(_t('Share contact', 'مشاركة جهة الاتصال')),
        ),
        PopupMenuItem(
          value: _InfoMenuAction.clearChat,
          child: Text(_t('Clear chat', 'مسح المحادثة')),
        ),
        PopupMenuItem(
          value: _InfoMenuAction.leaveChat,
          child: Text(
            _isGroup
                ? _t('Leave group', 'خروج من المجموعة')
                : _t('Leave chat', 'خروج من المحادثة'),
          ),
        ),
      ],
    );
  }
}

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

/// Photos, documents and links shared in one conversation, reachable from the
/// contact info screen and from the chat's overflow menu.
class MediaGalleryScreen extends ConsumerStatefulWidget {
  const MediaGalleryScreen({
    super.key,
    required this.conversationId,
    required this.title,
  });

  final String conversationId;
  final String title;

  @override
  ConsumerState<MediaGalleryScreen> createState() => _MediaGalleryScreenState();
}

class _MediaGalleryScreenState extends ConsumerState<MediaGalleryScreen> {
  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final db = ref.watch(appDatabaseProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_t('Media, links and docs', 'الوسائط والروابط والمستندات')),
      ),
      body: StreamBuilder<LocalAccount?>(
        stream: db.accountsDao.watchAllAccounts().map(
          (list) =>
              list.where((a) => a.isActive).firstOrNull ?? list.firstOrNull,
        ),
        builder: (context, accountSnap) {
          final me = accountSnap.data;
          if (me == null) return const SizedBox.shrink();
          return StreamBuilder<List<Message>>(
            stream: db.messagesDao.watchMessages(me.uid, widget.conversationId),
            builder: (context, messageSnap) {
              final messages = messageSnap.data ?? const <Message>[];
              final media = messages.where(_isMedia).toList().reversed.toList();
              final documents = messages
                  .where((m) => m.type == 'file' && m.maxViews == 0)
                  .toList()
                  .reversed
                  .toList();
              final links = <String>[];
              for (final message in messages.reversed) {
                if (message.maxViews > 0 ||
                    message.type == 'image' ||
                    message.type == 'file')
                  continue;
                for (final match in RegExp(
                  r'https?://[^\s]+',
                ).allMatches(message.body)) {
                  final url = match.group(0)!;
                  if (!links.contains(url)) links.add(url);
                }
              }
              if (media.isEmpty && documents.isEmpty && links.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _t(
                        'Nothing shared in this chat yet.',
                        'لم تتم مشاركة أي شيء في هذه المحادثة بعد.',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  if (media.isNotEmpty) ...[
                    _sectionTitle(
                      theme,
                      _t('Photos and videos', 'الصور ومقاطع الفيديو'),
                    ),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 6,
                            mainAxisSpacing: 6,
                          ),
                      itemCount: media.length,
                      itemBuilder: (_, index) =>
                          _galleryTile(theme, media[index]),
                    ),
                  ],
                  if (documents.isNotEmpty) ...[
                    _sectionTitle(theme, _t('Documents', 'المستندات')),
                    for (final document in documents)
                      ListTile(
                        leading: const Icon(Icons.insert_drive_file_outlined),
                        title: Text(
                          document.fileName ?? _t('Document', 'مستند'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          cachedAttachmentPath(document.metadataJson) == null
                              ? attachmentUnavailable(_isArabic)
                              : _ltr(_sizeLabel(document.fileSizeBytes ?? 0)),
                        ),
                        onTap:
                            cachedAttachmentPath(document.metadataJson) == null
                            ? null
                            : () => _openDocument(document),
                      ),
                  ],
                  if (links.isNotEmpty) ...[
                    _sectionTitle(theme, _t('Links', 'الروابط')),
                    for (final link in links)
                      ListTile(
                        leading: const Icon(Icons.public_rounded),
                        title: Text(
                          link,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.colorScheme.primary),
                        ),
                        onTap: () => launchUrl(
                          Uri.parse(link),
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openDocument(Message message) async {
    final reader = ChatAttachmentReader(
      ref.read(supabaseServiceProvider),
      message.ownerUid,
      ref.read(e2eeServiceProvider),
    );
    final opened = await reader.openDocument(
      cachedAttachmentPath(message.metadataJson),
      maxViews: message.maxViews,
      key: attachmentFileKey(message.metadataJson),
      open: (uri) async =>
          mounted &&
          (uri.isScheme('file')
              ? await Share.shareXFiles([XFile(uri.toFilePath())]).then((_) => true)
              : await launchUrl(uri, mode: LaunchMode.externalApplication)),
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(attachmentUnavailable(_isArabic))));
    }
  }

  Widget _sectionTitle(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _galleryTile(ThemeData theme, Message message) {
    if (message.type == 'image') {
      return _privatePhoto(message, _isArabic, open: _openFullScreen);
    }
    final scheme = theme.colorScheme;
    final placeholder = Container(
      color: scheme.surfaceContainerLow,
      child: Icon(
        Icons.image_rounded,
        size: 28,
        color: scheme.onSurfaceVariant,
      ),
    );
    final path = message.localFilePath;
    Widget child;
    if (path != null && File(path).existsSync()) {
      child = Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else {
      final url = _mediaUrl(message);
      child = url == null
          ? placeholder
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
            );
    }
    return GestureDetector(
      onTap: () => _openFullScreen(child),
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: child),
    );
  }

  void _openFullScreen(Widget child) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(child: Center(child: child)),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Shared helpers ──────────────────────────────────────────────────────────

// Only keep photo bytes while a tile is visible. Rebuilding the contact
// screen must not issue a new signing request for every thumbnail.
final _galleryPhoto = FutureProvider.autoDispose
    .family<Uint8List?, (String, String)>((ref, key) {
      return ChatAttachmentReader(
        ref.watch(supabaseServiceProvider),
        key.$1,
      ).photo(key.$2);
    });

// Limited photos are only available through the counted thread viewer.
Widget _privatePhoto(
  Message message,
  bool arabic, {
  ValueChanged<Widget>? open,
}) {
  final path = cachedAttachmentPath(message.metadataJson);
  final unavailable = Center(
    child: Text(
      attachmentUnavailable(arabic),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 11),
    ),
  );
  if (message.maxViews > 0 || path == null) return unavailable;
  return Consumer(
    builder: (_, ref, _) {
      final result = ref.watch(_galleryPhoto((message.ownerUid, path)));
      if (result.isLoading) return const SizedBox.shrink();
      final bytes = result.valueOrNull;
      if (bytes == null) return unavailable;
      return GestureDetector(
        onTap: open == null
            ? null
            : () => open(
                Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => unavailable,
                ),
              ),
        child: Image.memory(
          bytes,
          cacheWidth: 320,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => unavailable,
        ),
      );
    },
  );
}

bool _isMedia(Message message) {
  if (message.maxViews > 0) return false;
  return message.type == 'image' ||
      message.type == 'video' ||
      message.type == 'video_note';
}

String? _mediaUrl(Message message) {
  try {
    final meta = jsonDecode(message.metadataJson) as Map<String, dynamic>;
    final url = meta['mediaUrl'] as String?;
    if (url != null && url.isNotEmpty) return url;
  } catch (_) {
    // No usable metadata: the caller falls back to a placeholder tile.
  }
  return null;
}

/// Keeps an LTR run (phone number, URL, size) in its own order inside an RTL
/// paragraph, without changing which edge the row aligns to.
String _ltr(String value) {
  if (value.isEmpty) return value;
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(value)) return value;
  return '\u2066$value\u2069';
}

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Writes the conversation out as a plain-text transcript and hands it to the
/// system share sheet. Used by the chat overflow menu's Export chat.
Future<void> exportChatTranscript({
  required AppDatabase db,
  required String myUid,
  required String conversationId,
  required String title,
  required bool isArabic,
}) async {
  final messages = await db.messagesDao
      .watchMessages(myUid, conversationId)
      .first;
  final buffer = StringBuffer()
    ..writeln(title)
    ..writeln(isArabic ? 'تصدير محادثة Chat Pro' : 'Chat Pro chat export')
    ..writeln();
  String two(int value) => value.toString().padLeft(2, '0');
  for (final message in messages) {
    final at = message.createdAt;
    final stamp =
        '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}';
    final body = message.type == 'text'
        ? message.body
        : '[${message.type}] ${message.fileName ?? message.body}';
    buffer.writeln('[$stamp] ${message.senderName}: $body');
  }
  final directory = await getTemporaryDirectory();
  final file = File(
    '${directory.path}/chat_export_${DateTime.now().millisecondsSinceEpoch}.txt',
  );
  await file.writeAsString(buffer.toString());
  await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path)], subject: title, text: title),
  );
}
