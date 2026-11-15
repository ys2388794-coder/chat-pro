import 'package:flutter/material.dart';

import '../../core/theme/liquid_glass_theme.dart';
import '../../l10n/app_localizations.dart';

/// V1.0 placeholder for the chat list: wire to drift `ChatsDao.watchAll()`
/// (pinned first, locked chats hidden until unlocked).
class ChatListScreen extends StatelessWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: Text(t.appName)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            GlassCard(child: Text(t.chats, style: Theme.of(context).textTheme.titleLarge)),
          ],
        ),
      ),
    );
  }
}
