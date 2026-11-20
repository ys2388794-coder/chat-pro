import 'package:material_ui/material_ui.dart';

import '../../core/supabase/supabase_service.dart';

/// Remove Friend / Block / Report operations backed by Supabase
/// (`public.blocks`, `public.reports`, `public.contacts`).
class ContactActions {
  ContactActions._();

  static Future<void> removeFriend(String myUid, String peerUid) async {
    if (supabaseService.isReady) {
      final client = supabaseService.client;
      await client
          .from('contacts')
          .delete()
          .eq('owner_id', myUid)
          .eq('peer_id', peerUid);
      await client
          .from('contacts')
          .delete()
          .eq('owner_id', peerUid)
          .eq('peer_id', myUid);
    }
  }

  static Future<bool> isBlocked(String myUid, String peerUid) async {
    if (!supabaseService.isReady) return false;
    try {
      final row = await supabaseService.client
          .from('blocks')
          .select('target_id')
          .eq('owner_id', myUid)
          .eq('target_id', peerUid)
          .maybeSingle();
      return row != null;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBlocked(String myUid, String peerUid, bool blocked) async {
    if (!supabaseService.isReady) return;
    final client = supabaseService.client;
    if (blocked) {
      await client.from('blocks').upsert({
        'owner_id': myUid,
        'target_id': peerUid,
      });
      // Blocking also removes the friendship.
      await removeFriend(myUid, peerUid);
    } else {
      await client
          .from('blocks')
          .delete()
          .eq('owner_id', myUid)
          .eq('target_id', peerUid);
    }
  }

  static Future<void> reportUser({
    required String myUid,
    required String peerUid,
    required String reason,
  }) async {
    if (!supabaseService.isReady) return;
    await supabaseService.client.from('reports').insert({
      'reporter_id': myUid,
      'target_type': 'user',
      'target_id': peerUid,
      'reason': reason,
    });
  }

  static const reportReasons = <String>[
    'Spam',
    'Harassment',
    'Impersonation',
    'Scam / fraud',
    'Inappropriate content',
    'Other',
  ];
}

/// Bottom sheet with Remove Friend / Block-Unblock / Report actions.
Future<void> showContactActionsSheet({
  required BuildContext context,
  required String myUid,
  required String peerUid,
  required String displayName,
  VoidCallback? onChanged,
}) async {
  final isArabic = Localizations.localeOf(context).languageCode == 'ar';
  final blocked = await ContactActions.isBlocked(myUid, peerUid);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (sheetCtx) => SafeArea(
      child: Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.person_remove_rounded),
            title: Text(isArabic ? 'إزالة الصديق' : 'Remove Friend'),
            onTap: () async {
              Navigator.of(sheetCtx).pop();
              await ContactActions.removeFriend(myUid, peerUid);
              onChanged?.call();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(isArabic
                      ? 'تمت إزالة $displayName من الأصدقاء'
                      : '$displayName removed from friends'),
                ));
              }
            },
          ),
          ListTile(
            leading: Icon(
              blocked ? Icons.lock_open_rounded : Icons.block_rounded,
              color: blocked ? null : Theme.of(context).colorScheme.error,
            ),
            title: Text(
              blocked
                  ? (isArabic ? 'إلغاء الحظر' : 'Unblock')
                  : (isArabic ? 'حظر' : 'Block'),
              style: blocked
                  ? null
                  : TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            subtitle: blocked
                ? null
                : Text(isArabic
                    ? 'لن تتمكنا من المراسلة أو الاتصال'
                    : 'You will no longer be able to message or call each other'),
            onTap: () async {
              Navigator.of(sheetCtx).pop();
              await ContactActions.setBlocked(myUid, peerUid, !blocked);
              onChanged?.call();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(blocked
                      ? (isArabic ? 'تم إلغاء الحظر' : 'User unblocked')
                      : (isArabic ? 'تم حظر المستخدم' : 'User blocked')),
                ));
              }
            },
          ),
          ListTile(
            leading: Icon(Icons.report_outlined,
                color: Theme.of(context).colorScheme.error),
            title: Text(
              isArabic ? 'إبلاغ' : 'Report User',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () async {
              Navigator.of(sheetCtx).pop();
              final reason = await showModalBottomSheet<String>(
                context: context,
                builder: (reasonCtx) => SafeArea(
                  child: Wrap(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text(
                          isArabic ? 'سبب الإبلاغ' : 'Report reason',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      for (final r in ContactActions.reportReasons)
                        ListTile(
                          title: Text(r),
                          onTap: () => Navigator.of(reasonCtx).pop(r),
                        ),
                    ],
                  ),
                ),
              );
              if (reason == null || !context.mounted) return;
              await ContactActions.reportUser(
                myUid: myUid,
                peerUid: peerUid,
                reason: reason,
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(isArabic
                      ? 'تم إرسال البلاغ. شكراً لمساعدتنا في الحفاظ على أمان Chat Pro.'
                      : 'Report submitted. Thanks for keeping Chat Pro safe.'),
                ));
              }
            },
          ),
        ],
      ),
    ),
  );
}
