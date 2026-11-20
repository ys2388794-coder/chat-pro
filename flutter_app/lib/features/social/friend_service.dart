import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/supabase/supabase_service.dart';

/// Facebook-style friendship states, backed by directional `contacts` rows.
enum FriendStatus { none, requestedOut, requestedIn, friends }

/// Friend requests & friendships on Supabase `public.contacts`.
///
/// A request writes two rows: (me -> peer, 'requested_out') and
/// (peer -> me, 'requested_in'); accepting flips both to 'friends'.
/// Accepted friends are also cached into the local Drift contacts so the
/// chats list, streaks and notes tray keep working offline.
class FriendService {
  FriendService({required SupabaseService supabase, required AppDatabase db})
      : _supabase = supabase,
        _db = db;

  final SupabaseService _supabase;
  final AppDatabase _db;

  Future<Map<String, dynamic>?> _row(String owner, String peer) async {
    return await _supabase.client
        .from('contacts')
        .select()
        .eq('owner_id', owner)
        .eq('peer_id', peer)
        .maybeSingle();
  }

  Future<FriendStatus> status(String myUid, String peerUid) async {
    await _supabase.ensureInitialized();
    final mine = await _row(myUid, peerUid);
    final theirs = await _row(peerUid, myUid);
    final myStatus = mine?['status'] as String?;
    final theirStatus = theirs?['status'] as String?;
    if (myStatus == 'friends' || theirStatus == 'friends') return FriendStatus.friends;
    if (myStatus == 'requested_out' || theirStatus == 'requested_in') {
      return FriendStatus.requestedOut;
    }
    if (myStatus == 'requested_in' || theirStatus == 'requested_out') {
      return FriendStatus.requestedIn;
    }
    return FriendStatus.none;
  }

  Future<void> sendRequest({
    required String myUid,
    required Map<String, dynamic> peerProfile,
  }) async {
    await _supabase.ensureInitialized();
    final peerUid = peerProfile['uid'] as String;
    await _supabase.client.from('contacts').upsert([
      {'owner_id': myUid, 'peer_id': peerUid, 'status': 'requested_out'},
      {'owner_id': peerUid, 'peer_id': myUid, 'status': 'requested_in'},
    ]);
    await _cacheContact(myUid, peerProfile);
  }

  Future<void> acceptRequest(String myUid, String peerUid) async {
    await _supabase.ensureInitialized();
    await _supabase.client
        .from('contacts')
        .update({'status': 'friends'})
        .eq('owner_id', myUid)
        .eq('peer_id', peerUid);
    await _supabase.client
        .from('contacts')
        .update({'status': 'friends'})
        .eq('owner_id', peerUid)
        .eq('peer_id', myUid);
  }

  /// Cancels an outgoing request, declines an incoming one, or unfriends.
  Future<void> removeRelation(String myUid, String peerUid) async {
    await _supabase.ensureInitialized();
    await _supabase.client
        .from('contacts')
        .delete()
        .eq('owner_id', myUid)
        .eq('peer_id', peerUid);
    await _supabase.client
        .from('contacts')
        .delete()
        .eq('owner_id', peerUid)
        .eq('peer_id', myUid);
  }

  /// Uids I am friends with (used for mutual-friend counts).
  Future<Set<String>> friendIds(String myUid) async {
    await _supabase.ensureInitialized();
    final rows = await _supabase.client
        .from('contacts')
        .select('peer_id')
        .eq('owner_id', myUid)
        .eq('status', 'friends');
    return (rows as List).map((r) => (r as Map)['peer_id'] as String).toSet();
  }

  Future<void> _cacheContact(String myUid, Map<String, dynamic> profile) async {
    try {
      await _db.contactsDao.upsertContact(
        ContactsCompanion(
          ownerUid: Value(myUid),
          peerUid: Value(profile['uid'] as String),
          username: Value(profile['username'] as String? ?? 'user'),
          displayName: Value(profile['displayName'] as String? ?? 'User'),
          avatar: Value(profile['avatar'] as String? ?? '🦊'),
          identityKey: Value(profile['identityKey'] as String? ?? ''),
          cachedAt: Value(DateTime.now()),
        ),
      );
    } catch (_) {}
  }
}

final friendServiceProvider = Provider<FriendService>((ref) {
  return FriendService(
    supabase: ref.watch(supabaseServiceProvider),
    db: ref.watch(appDatabaseProvider),
  );
});
