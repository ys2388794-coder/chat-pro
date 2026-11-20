import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../db/app_database.dart';
import '../supabase/supabase_service.dart';

/// Syncs Pinned Chats, Live 24h Notes, and Top Chat Streaks from local SQLite
/// to Android Glance/AppWidget and iOS WidgetKit via `home_widget`.
class HomeWidgetService {
  HomeWidgetService({required AppDatabase db}) : _db = db;

  final AppDatabase _db;

  static const String _androidWidgetProvider = 'ChatProHomeWidgetProvider';
  static const String _iOSWidgetName = 'ChatProWidget';

  Future<void> initialize() async {
    try {
      await HomeWidget.setAppGroupId('group.com.chatpro.widgets');
    } catch (_) {
      // Safe no-op on desktop/web targets
    }
  }

  Future<void> syncAllWidgets() async {
    try {
      final active = await _db.accountsDao.getActiveAccount();
      if (active == null) return;

      final conversations = await _db.chatsDao.watchConversations(active.uid, includeLocked: false).first;
      final contacts = await _db.contactsDao.watchContacts(active.uid).first;

      final pinned = conversations.where((c) => c.isPinned).take(4).map((c) {
        return {
          'id': c.id,
          'title': c.title,
          'avatar': c.avatar,
          'preview': c.lastMessagePreview,
          'unread': c.unreadCount,
        };
      }).toList();

      final topStreaks = contacts
          .where((c) => c.streakCount > 0)
          .toList()
        ..sort((a, b) => b.streakCount.compareTo(a.streakCount));

      final streakPayload = topStreaks.take(3).map((c) {
        return {
          'name': c.privateNickname ?? c.displayName,
          'avatar': c.avatar,
          'streak': c.streakCount,
        };
      }).toList();

      String liveNoteText = 'No active note';
      try {
        await supabaseService.ensureInitialized();
        final d = await supabaseService.client
            .from('notes')
            .select('text, song_title')
            .eq('author_id', active.uid)
            .maybeSingle();
        if (d != null) {
          final song = d['song_title'] as String? ?? '';
          final txt = d['text'] as String? ?? '';
          liveNoteText = song.isNotEmpty ? '🎵 $song ${txt.isNotEmpty ? "· $txt" : ""}' : txt;
        }
      } catch (_) {}

      await HomeWidget.saveWidgetData<String>('pinned_chats_json', jsonEncode(pinned));
      await HomeWidget.saveWidgetData<String>('top_streaks_json', jsonEncode(streakPayload));
      await HomeWidget.saveWidgetData<String>('active_note_text', liveNoteText);
      await HomeWidget.saveWidgetData<String>('active_user_handle', '@${active.username}');

      await HomeWidget.updateWidget(
        androidName: _androidWidgetProvider,
        iOSName: _iOSWidgetName,
      );
    } catch (_) {
      // Ignore on unsupported desktop/web platforms
    }
  }
}

final homeWidgetServiceProvider = Provider<HomeWidgetService>((ref) {
  return HomeWidgetService(db: ref.watch(appDatabaseProvider));
});
