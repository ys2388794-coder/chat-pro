import '../../../core/supabase/supabase_service.dart';

/// One group conversation and its member rows.
class GroupEntry {
  GroupEntry(this.row, this.members);
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> members;
  String get id => row['id'] as String? ?? '';
  String get name => row['title'] as String? ?? 'Group';
  String get avatar =>
      (row['avatar_url'] as String?)?.isNotEmpty == true ? row['avatar_url'] as String : '👥';
}

/// Everything GroupsScreen reads or writes on the backend. A test hands the
/// screen a fake, so nothing there needs Supabase.
abstract class GroupsRepository {
  Future<List<GroupEntry>> listGroups(String userId);

  /// Inserts the group and its members; returns the new group id.
  Future<String> createGroup({
    required String title,
    required String createdBy,
    required Set<String> memberUids,
  });

  Future<void> setRole({required String groupId, required String userId, required String role});
}

class SupabaseGroupsRepository implements GroupsRepository {
  const SupabaseGroupsRepository();

  @override
  Future<List<GroupEntry>> listGroups(String userId) async {
    await supabaseService.ensureInitialized();
    final memberships = await supabaseService.client
        .from('conversation_members')
        .select('conversation_id')
        .eq('user_id', userId);
    final ids =
        (memberships as List).map((r) => (r as Map)['conversation_id'] as String).toList();
    if (ids.isEmpty) return [];
    final convs = await supabaseService.client
        .from('conversations')
        .select()
        .inFilter('id', ids)
        .eq('kind', 'group')
        .order('created_at', ascending: false);
    final entries = <GroupEntry>[];
    for (final row in convs as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final members = await supabaseService.client
          .from('conversation_members')
          .select('user_id, role')
          .eq('conversation_id', map['id']);
      entries.add(GroupEntry(
        map,
        (members as List).map((m) => Map<String, dynamic>.from(m as Map)).toList(),
      ));
    }
    return entries;
  }

  @override
  Future<String> createGroup({
    required String title,
    required String createdBy,
    required Set<String> memberUids,
  }) async {
    await supabaseService.ensureInitialized();
    final created = await supabaseService.client
        .from('conversations')
        .insert({
          'kind': 'group',
          'title': title,
          'avatar_url': '👥',
          'created_by': createdBy,
        })
        .select('id')
        .single();
    final groupId = created['id'] as String;
    await supabaseService.client.from('conversation_members').insert([
      for (final uid in memberUids.take(256))
        {
          'conversation_id': groupId,
          'user_id': uid,
          'role': uid == createdBy ? 'owner' : 'member',
        },
    ]);
    return groupId;
  }

  @override
  Future<void> setRole({
    required String groupId,
    required String userId,
    required String role,
  }) async {
    await supabaseService.client
        .from('conversation_members')
        .update({'role': role})
        .eq('conversation_id', groupId)
        .eq('user_id', userId);
  }
}
