import '../../core/supabase/supabase_service.dart';

/// Everything the Communities screens read or write. The screens talk to this
/// interface only, so a test can hand them a fake and never touch Supabase.
abstract class CommunitiesRepository {
  /// Newest communities first, at most 30.
  Future<List<Map<String, dynamic>>> listCommunities();

  Future<void> createCommunity({
    required String name,
    required String description,
    required String ownerId,
  });

  Future<List<Map<String, dynamic>>> listChannels(String communityId);

  Future<bool> isMember(String communityId, String userId);

  Future<void> join({
    required String communityId,
    required String userId,
    required int newMemberCount,
  });

  Future<void> createChannel(String communityId, String name);
}

/// Production implementation, same queries the screens always ran.
class SupabaseCommunitiesRepository implements CommunitiesRepository {
  const SupabaseCommunitiesRepository();

  @override
  Future<List<Map<String, dynamic>>> listCommunities() async {
    await supabaseService.ensureInitialized();
    final rows = await supabaseService.client
        .from('communities')
        .select()
        .order('created_at', ascending: false)
        .limit(30);
    return (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  @override
  Future<void> createCommunity({
    required String name,
    required String description,
    required String ownerId,
  }) async {
    await supabaseService.ensureInitialized();
    final created = await supabaseService.client
        .from('communities')
        .insert({
          'name': name,
          'description': description,
          'avatar_url': '🌐',
          'owner_id': ownerId,
          'member_count': 1,
          'max_members': 5000,
        })
        .select('id')
        .single();
    final comId = created['id'] as String;
    await supabaseService.client.from('community_members').insert({
      'community_id': comId,
      'user_id': ownerId,
      'role': 'owner',
    });
    await supabaseService.client.from('community_channels').insert([
      {'community_id': comId, 'name': 'Announcements', 'kind': 'announcement'},
      {'community_id': comId, 'name': 'General', 'kind': 'discussion'},
    ]);
  }

  @override
  Future<List<Map<String, dynamic>>> listChannels(String communityId) async {
    await supabaseService.ensureInitialized();
    final rows = await supabaseService.client
        .from('community_channels')
        .select()
        .eq('community_id', communityId)
        .order('created_at');
    return (rows as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  @override
  Future<bool> isMember(String communityId, String userId) async {
    await supabaseService.ensureInitialized();
    final mine = await supabaseService.client
        .from('community_members')
        .select('user_id')
        .eq('community_id', communityId)
        .eq('user_id', userId)
        .maybeSingle();
    return mine != null;
  }

  @override
  Future<void> join({
    required String communityId,
    required String userId,
    required int newMemberCount,
  }) async {
    await supabaseService.ensureInitialized();
    if (await isMember(communityId, userId)) return;
    await supabaseService.client.from('community_members').insert({
      'community_id': communityId,
      'user_id': userId,
      'role': 'member',
    });
    await supabaseService.client
        .from('communities')
        .update({'member_count': newMemberCount}).eq('id', communityId);
  }

  @override
  Future<void> createChannel(String communityId, String name) async {
    await supabaseService.ensureInitialized();
    await supabaseService.client.from('community_channels').insert({
      'community_id': communityId,
      'name': name,
      'kind': 'discussion',
    });
  }
}
