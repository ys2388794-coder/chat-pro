part of 'chat_screen.dart';

// Two bubbles' worth of layout that only ever needed the theme and the
// language: the pinned message line and the location preview. Moved out of the
// screen's state unchanged; both are given the context and the language they
// used to read from the state, and nothing else about them differs.
Widget _pinnedLine(
  BuildContext context,
  WidgetRef ref,
  Message pinned,
  String myUid,
  bool arabic,
) {
  final editorial = EditorialTokens.of(context);
  final text = pinned.type == 'image'
      ? (pinned.fileName ?? (arabic ? 'صورة' : 'Photo'))
      : pinned.body;
  return Container(
    padding: const EdgeInsets.fromLTRB(28, 10, 20, 10),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(
          color: editorial.ruleInk.withValues(
              alpha: EditorialTokens.dividerOpacity),
          width: EditorialTokens.dividerThickness,
        ),
      ),
    ),
    child: Row(
      children: [
        Text(
          arabic ? 'مثبّت' : 'PINNED',
          style: TextStyle(
            fontSize: 10.5,
            letterSpacing: 1.3,
            fontWeight: FontWeight.w700,
            color: editorial.accent,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, color: editorial.ink),
          ),
        ),
        InkWell(
          onTap: () => ref
              .read(appDatabaseProvider)
              .messagesDao
              .togglePinMessage(myUid, pinned.id, false),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              arabic ? 'إلغاء' : 'UNPIN',
              style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w600,
                color: editorial.inkFaint,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _locationPreview(
  BuildContext context,
  Message msg,
  bool arabic,
) {
  final et = EditorialTokens.of(context);
  final parts = msg.body.split(',');
  if (parts.length != 2) {
    return Container(
      height: 110,
      color: et.ink.withValues(alpha: 0.06),
      child: const Center(child: Icon(Icons.place_rounded, size: 34)),
    );
  }
  final lat = parts[0];
  final lng = parts[1];
  final url =
      'https://staticmap.openstreetmap.de/staticmap.php?center=$lat,$lng&zoom=15&size=420x220&markers=$lat,$lng,red-pushpin';
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Image.network(
        url,
        height: 130,
        width: 240,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          height: 110,
          width: 240,
          color: et.ink.withValues(alpha: 0.06),
          child: const Center(child: Icon(Icons.place_rounded, size: 34)),
        ),
      ),
      Container(
        width: 240,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        color: Colors.black.withValues(alpha: 0.15),
        child: Text(
          arabic ? 'الموقع الحالي · اضغط للفتح' : 'Current location · tap to open',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
        ),
      ),
    ],
  );
}


Widget _overflowMenuButton(
  BuildContext context,
  bool arabic,
  bool isGroup,
  void Function(_ChatMenuAction) onSelected,
) {
  return PopupMenuButton<_ChatMenuAction>(
    tooltip: arabic ? 'خيارات' : 'More options',
    icon: const Icon(Icons.more_vert_rounded),
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    onSelected: onSelected,
    itemBuilder: (context) => [
      PopupMenuItem(
        value: _ChatMenuAction.viewContact,
        child: Text(arabic ? 'عرض جهة الاتصال' : 'View contact'),
      ),
      PopupMenuItem(
        value: _ChatMenuAction.search,
        child: Text(arabic ? 'بحث' : 'Search'),
      ),
      PopupMenuItem(
        value: _ChatMenuAction.customise,
        child: Text(arabic ? 'تخصيص المحادثة' : 'Customise chat'),
      ),
      if (!isGroup) ...[
        PopupMenuItem(
          value: _ChatMenuAction.report,
          child: Text(arabic ? 'إبلاغ' : 'Report'),
        ),
        PopupMenuItem(
          value: _ChatMenuAction.block,
          child: Text(arabic ? 'حظر' : 'Block'),
        ),
      ],
      PopupMenuItem(
        value: _ChatMenuAction.mute,
        child: Text(arabic ? 'كتم الإشعارات' : 'Mute notifications'),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _ChatMenuAction.media,
        child: Text(arabic
            ? 'الوسائط والروابط والمستندات'
            : 'Media, links and docs'),
      ),
      PopupMenuItem(
        value: _ChatMenuAction.clearChat,
        child: Text(arabic ? 'مسح المحادثة' : 'Clear chat'),
      ),
      PopupMenuItem(
        value: _ChatMenuAction.exportChat,
        child: Text(arabic ? 'تصدير المحادثة' : 'Export chat'),
      ),
    ],
  );
}

Widget _friendGate(
  BuildContext context,
  bool arabic,
  String friendState,
  VoidCallback onAdd,
  VoidCallback onAccept,
) {
  final et = EditorialTokens.of(context);
  final label = switch (friendState) {
    'requested_out' => arabic ? 'تم إرسال طلب الصداقة. المحادثة تفتح بعد القبول.' : 'Friend request sent. This chat opens when they accept.',
    'requested_in' => arabic ? 'أرسل لك طلب صداقة. اقبله لبدء المحادثة.' : 'They sent you a friend request. Accept it to chat.',
    _ => arabic ? 'المحادثات للأصدقاء فقط.' : 'Chats are for friends.',
  };
  final action = switch (friendState) {
    'none' => (arabic ? 'إضافة صديق' : 'Add friend', onAdd),
    'requested_in' => (arabic ? 'قبول' : 'Accept', onAccept),
    _ => (null, null),
  };
  return Padding(
    padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 12, color: et.inkFaint)),
        ),
        if (action.$1 != null)
          TextButton(
            onPressed: action.$2,
            child: Text(action.$1!),
          ),
      ],
    ),
  );
}
