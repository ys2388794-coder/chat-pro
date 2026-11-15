import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';
import '../chats/chat_screen.dart';

/// Mega-Communities (up to 5,000 members) with subcollection `members/{uid}` (avoids 1 MiB array cap)
/// and Announcement + General Discussion sub-channels.
class CommunitiesScreen extends ConsumerStatefulWidget {
  const CommunitiesScreen({super.key});

  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends ConsumerState<CommunitiesScreen> {
  Future<void> _createCommunityDialog(LocalAccount me) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Mega-Community (Up to 5,000)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Community Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: 'Community Topic / Rules'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;

              final fs = FirebaseFirestore.instance;
              final comRef = await fs.collection('communities').add({
                'name': name,
                'description': descCtrl.text.trim(),
                'avatar': '🌐',
                'ownerUid': me.uid,
                'memberCount': 1,
                'maxMembers': 5000,
                'createdAt': FieldValue.serverTimestamp(),
              });

              // Add owner as member doc (scales to 5,000+ members cleanly)
              await comRef.collection('members').doc(me.uid).set({
                'role': 'owner',
                'joinedAt': FieldValue.serverTimestamp(),
              });

              // Create default Announcement and General sub-channels
              await comRef.collection('channels').doc('announcements').set({
                'name': '📢 Announcements',
                'kind': 'announcement',
              });
              await comRef.collection('channels').doc('general').set({
                'name': '💬 General Discussion',
                'kind': 'discussion',
              });

              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _joinCommunity(LocalAccount me, DocumentSnapshot> comDoc) async {
    final memberRef = comDoc.reference.collection('members').doc(me.uid);
    final existing = await memberRef.get();
    if (!existing.exists) {
      await memberRef.set({
        'role': 'member',
        'joinedAt': FieldValue.serverTimestamp(),
      });
      await comDoc.reference.update({'memberCount': FieldValue.increment(1)});
    }
    if (mounted) {
      _openCommunityChannels(me, comDoc);
    }
  }

  void _openCommunityChannels(LocalAccount me, DocumentSnapshot> comDoc) {
    final comData = comDoc.data() ?? {};
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${comData['name']} · Sub-Channels',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              StreamBuilder<QuerySnapshot>>(
                stream: comDoc.reference.collection('channels').snapshots(),
                builder: (_, chSnap) {
                  final channels = chSnap.data?.docs ?? [];
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: channels.length,
                    itemBuilder: (_, idx) {
                      final ch = channels[idx];
                      final chData = ch.data();
                      return ListTile(
                        leading: Icon(
                          chData['kind'] == 'announcement'
                              ? Icons.campaign_rounded
                              : Icons.tag_rounded,
                        ),
                        title: Text(chData['name'] as String? ?? ch.id),
                        subtitle: Text(
                          chData['kind'] == 'announcement' ? 'Admins broadcast only' : 'Open member chat',
                        ),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChatScreen(
                                conversationId: 'com_${comDoc.id}_${ch.id}',
                                title: '${comData['name']} · ${chData['name']}',
                                avatar: '🌐',
                                kind: 'community',
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, accSnap) {
        final me = accSnap.data;
        if (me == null) return const Center(child: CircularProgressIndicator());

        return Scaffold(
          appBar: AppBar(
            title: const Text('Mega-Communities'),
            actions: [
              IconButton(
                tooltip: 'Create Community',
                icon: const Icon(Icons.add_business_rounded),
                onPressed: () => _createCommunityDialog(me),
              ),
            ],
          ),
          body: StreamBuilder<QuerySnapshot>>(
            stream: FirebaseFirestore.instance
                .collection('communities')
                .orderBy('createdAt', descending: true)
                .limit(30)
                .snapshots(),
            builder: (context, snap) {
              final list = snap.data?.docs ?? [];
              if (list.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.hub_outlined, size: 54, color: theme.colorScheme.outline),
                      const SizedBox(height: 10),
                      const Text('No Mega-Communities yet. Create one up to 5,000 members!'),
                    ],
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final com = list[i];
                  final d = com.data();
                  final count = d['memberCount'] as int? ?? 1;

                  return FlatSurfaceCard(
                    onTap: () => _joinCommunity(me, com),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          child: Text(d['avatar'] as String? ?? '🌐', style: const TextStyle(fontSize: 22)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d['name'] as String? ?? 'Community',
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '$count / 5,000 members · ${d['description'] ?? ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}
