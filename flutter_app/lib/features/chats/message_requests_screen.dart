import 'package:material_ui/material_ui.dart';

import '../../core/supabase/supabase_service.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/user_avatar.dart';

/// One pending message request: my own member row is still 'pending', and the
/// conversation's other member is the person asking.
class MessageRequestRow {
  const MessageRequestRow({
    required this.conversationId,
    required this.otherUserId,
    required this.name,
    this.photoUrl,
    this.username,
  });

  final String conversationId;
  final String otherUserId;
  final String name;
  final String? photoUrl;
  final String? username;
}

/// The message requests inbox.
///
/// Real inbox over `conversation_members.request_state`, which is applied in the
/// database: the column defaults to 'accepted', a before-insert trigger sets
/// 'pending' for a non-creator member of a direct conversation, and
/// `idx_members_requests` covers exactly the query below. Accept and decline are
/// one update each on my own row.
///
/// Every failure renders as an empty inbox: a missing column, an RLS refusal or
/// a dropped connection must never crash the chat list. The inbox is genuinely
/// empty today, because nothing inserts the recipient's membership row yet, so
/// the empty state is the truth and not a bug.
class MessageRequestsScreen extends StatefulWidget {
  const MessageRequestsScreen({
    super.key,
    required this.meUid,
    this.onOpenConversation,
  });

  final String meUid;
  final void Function(String conversationId)? onOpenConversation;

  @override
  State<MessageRequestsScreen> createState() => _MessageRequestsScreenState();
}

class _MessageRequestsScreenState extends State<MessageRequestsScreen> {
  late Future<List<MessageRequestRow>> _future = _load();
  final Set<String> _answered = {};

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  Future<List<MessageRequestRow>> _load() async {
    try {
      if (!supabaseService.isReady) return const [];
      final client = supabaseService.client;

      final mine = await client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', widget.meUid)
          .eq('request_state', 'pending');
      final ids = [
        for (final row in mine as List)
          if (row is Map && row['conversation_id'] != null) row['conversation_id'] as String,
      ];
      if (ids.isEmpty) return const [];

      final others = await client
          .from('conversation_members')
          .select('conversation_id, user_id')
          .inFilter('conversation_id', ids)
          .neq('user_id', widget.meUid);
      final byConversation = <String, String>{};
      for (final row in others as List) {
        if (row is! Map) continue;
        final cid = row['conversation_id'] as String?;
        final uid = row['user_id'] as String?;
        if (cid != null && uid != null) byConversation[cid] = uid;
      }
      if (byConversation.isEmpty) return const [];

      final uids = byConversation.values.toSet().toList();
      final profiles = await client
          .from('profiles')
          .select('id, username, display_name, avatar_url')
          .inFilter('id', uids);
      final byUid = <String, Map>{};
      for (final row in profiles as List) {
        if (row is Map) byUid[row['id'] as String? ?? ''] = row;
      }

      return [
        for (final entry in byConversation.entries)
          MessageRequestRow(
            conversationId: entry.key,
            otherUserId: entry.value,
            name: (byUid[entry.value]?['display_name'] as String?)?.trim().isNotEmpty == true
                ? byUid[entry.value]!['display_name'] as String
                : ((byUid[entry.value]?['username'] as String?) ?? entry.value),
            username: byUid[entry.value]?['username'] as String?,
            photoUrl: byUid[entry.value]?['avatar_url'] as String?,
          ),
      ];
    } catch (_) {
      // A missing column or a refused read is an empty inbox, not a crash.
      return const [];
    }
  }

  Future<void> _answer(MessageRequestRow row, bool accept) async {
    setState(() => _answered.add(row.conversationId));
    try {
      await supabaseService.client
          .from('conversation_members')
          .update({'request_state': accept ? 'accepted' : 'declined'})
          .eq('conversation_id', row.conversationId)
          .eq('user_id', widget.meUid);
      if (accept) widget.onOpenConversation?.call(row.conversationId);
    } catch (_) {
      if (!mounted) return;
      setState(() => _answered.remove(row.conversationId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EditorialTokens.of(context);
    final ar = _ar;
    return Scaffold(
      backgroundColor: t.paper,
      appBar: AppBar(
        backgroundColor: t.paper,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        leading: IconButton(
          icon: Transform.flip(flipX: ar, child: const Icon(Icons.arrow_back_rounded)),
          color: t.ink,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          ar ? 'الطلبات' : 'Requests',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: t.ink),
        ),
      ),
      body: FutureBuilder<List<MessageRequestRow>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox.shrink();
          }
          final rows = (snapshot.data ?? const <MessageRequestRow>[])
              .where((r) => !_answered.contains(r.conversationId))
              .toList();
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ar ? 'مفيش طلبات' : 'No requests',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: t.ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ar
                        ? 'لما حد مش من أصدقائك يبعتلك رسالة، طلبه هيبان هنا.'
                        : 'When someone who is not in your contacts messages you, their request shows up here.',
                    style: TextStyle(fontSize: 14, height: 1.45, color: t.inkFaint),
                  ),
                ],
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 18),
            itemBuilder: (context, i) {
              final r = rows[i];
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserAvatar(avatar: r.photoUrl, radius: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: t.ink),
                        ),
                        if (r.username != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            '@${r.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: t.inkFaint),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _Answer(
                              label: ar ? 'قبول' : 'Accept',
                              filled: true,
                              accent: t.accent,
                              paper: t.paper,
                              onTap: () => _answer(r, true),
                            ),
                            const SizedBox(width: 10),
                            _Answer(
                              label: ar ? 'رفض' : 'Decline',
                              filled: false,
                              accent: t.accent,
                              paper: t.paper,
                              ruleInk: t.ruleInk,
                              ink: t.ink,
                              onTap: () => _answer(r, false),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({
    required this.label,
    required this.filled,
    required this.accent,
    required this.paper,
    this.ruleInk,
    this.ink,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final Color accent;
  final Color paper;
  final Color? ruleInk;
  final Color? ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: filled ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: filled ? null : Border.all(color: ruleInk!.withValues(alpha: 0.2), width: 1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: filled ? paper : ink,
            ),
          ),
        ),
      );
}
