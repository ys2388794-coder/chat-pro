import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/user_friendly_error.dart';
import '../config/app_config.dart';

/// Single entry point to Supabase (PostgreSQL + Realtime).
///
/// Initialized lazily and fully awaited before first use. When the backend
/// is not configured or unreachable, methods throw [BackendUnavailableException]
/// which the UI translates into a polite bilingual message.
class SupabaseService {
  bool _initialized = false;
  Future<void>? _initializing;

  bool get isReady => _initialized && AppConfig.isSupabaseConfigured;

  /// Reports a backend failure to Sentry with searchable context tags.
  /// A no-op when Sentry is not initialized (tests / unconfigured DSN).
  static void reportFailure(
    Object error,
    StackTrace stackTrace, {
    required String step,
    String? userId,
    String? conversationId,
  }) {
    unawaited(Sentry.captureException(
      error,
      stackTrace: stackTrace,
      withScope: (scope) {
        scope.setTag('step', step);
        if (userId != null) scope.setTag('user_id', userId);
        if (conversationId != null) {
          scope.setTag('conversation_id', conversationId);
        }
      },
    ));
  }

  SupabaseClient get client {
    if (!_initialized) throw const BackendUnavailableException();
    return Supabase.instance.client;
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    if (!AppConfig.isSupabaseConfigured) {
      throw const BackendUnavailableException();
    }
    final inFlight = _initializing;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = () async {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        anonKey: AppConfig.supabaseAnonKey,
      ).timeout(const Duration(seconds: 15));
      _initialized = true;
    }();
    _initializing = future;
    try {
      await future;
    } catch (error, stackTrace) {
      debugPrint('Supabase initialization failed: $error');
      reportFailure(error, stackTrace, step: 'supabaseInitialize');
      throw BackendUnavailableException('Supabase initialization failed: $error');
    } finally {
      _initializing = null;
    }
  }

  /// Fire-and-forget push to a peer via the `send-push` Edge Function
  /// (OneSignal). The REST API key never leaves the server; the public
  /// OneSignal app id travels with the request as a fallback for when
  /// the function's own env is not set. Never throws.
  Future<void> notifyPeerPush({
    required String peerUid,
    required String kind, // message | call
    String? senderId,
    String? senderName,
    String? messageType,
    String? conversationId,
    String? callType,
  }) async {
    if (!isReady || peerUid.isEmpty) return;
    final Map<String, dynamic> payload;
    if (kind == 'call') {
      payload = {
        'appId': AppConfig.oneSignalAppId,
        'table': 'call_signals',
        'record': {
          'kind': 'call-offer',
          'to_user_id': peerUid,
          'from_user_id': senderId,
          'call_type': callType ?? 'voice',
        },
      };
    } else {
      payload = {
        'appId': AppConfig.oneSignalAppId,
        'table': 'messages',
        'record': {
          'recipient_id': peerUid,
          'sender_id': senderId,
          'sender_name': senderName ?? 'Chat Pro',
          'type': messageType ?? 'text',
          // Never the text itself: a push that carries the message would put
          // readable content on OneSignal and on the phone's lock screen.
          'conversation_id': conversationId,
        },
      };
    }
    try {
      await client.functions.invoke('send-push', body: payload);
    } catch (e, st) {
      // Push is best-effort; message delivery never depends on it.
      reportFailure(e, st, step: 'notifyPeerPush', userId: senderId, conversationId: conversationId);
    }
  }

  /// Updates the signed-in user's own profile row. The row itself is
  /// created by the `on_auth_user_created` database trigger (with the
  /// username); the client only fills in the fields it owns. RLS lets a
  /// user write only `profiles.id = auth.uid()`.
  Future<void> updateMyProfile({
    String? displayName,
    String? avatarUrl,
    String? identityKey,
  }) async {
    await ensureInitialized();
    final uid = client.auth.currentUser?.id;
    if (uid == null) throw const BackendUnavailableException('Not signed in.');
    final patch = <String, dynamic>{
      if (displayName != null && displayName.isNotEmpty) 'display_name': displayName,
      if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatar_url': avatarUrl,
      if (identityKey != null && identityKey.isNotEmpty) 'identity_key': identityKey,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    };
    await client.from('profiles').update(patch).eq('id', uid);
  }

  /// Reads the two profile privacy switches for the signed-in user.
  ///
  /// They live on the profile row and come back through `profiles_public`,
  /// the same view other people read: the owner still sees their own real
  /// values there after turning a switch off. Returns null when the row
  /// cannot be read, so the screen keeps the last known value instead of
  /// guessing.
  Future<Map<String, bool>?> readProfilePrivacy() async {
    try {
      await ensureInitialized();
      final uid = client.auth.currentUser?.id;
      if (uid == null) return null;
      final row = await client
          .from('profiles_public')
          .select('show_last_seen, show_profile_photo')
          .eq('id', uid)
          .maybeSingle();
      if (row == null) return null;
      return <String, bool>{
        'show_last_seen': row['show_last_seen'] as bool? ?? true,
        'show_profile_photo': row['show_profile_photo'] as bool? ?? true,
      };
    } catch (error) {
      debugPrint('privacy: could not read the switches: $error');
      return null;
    }
  }

  /// Writes the two privacy switches on the signed-in user's own row.
  ///
  /// The database does the enforcing: `profiles_public` masks last_seen and
  /// the avatar for everyone but the owner, and the avatar storage policy
  /// refuses the file itself. This only stores the choice, and returns false
  /// when it did not land, so the screen puts the switch back rather than
  /// showing a state the server does not hold.
  Future<bool> setProfilePrivacy({
    bool? showLastSeen,
    bool? showProfilePhoto,
  }) async {
    if (showLastSeen == null && showProfilePhoto == null) return true;
    try {
      await ensureInitialized();
      final uid = client.auth.currentUser?.id;
      if (uid == null) return false;
      await client.from('profiles').update(<String, dynamic>{
        if (showLastSeen != null) 'show_last_seen': showLastSeen,
        if (showProfilePhoto != null) 'show_profile_photo': showProfilePhoto,
      }).eq('id', uid);
      return true;
    } catch (error) {
      debugPrint('privacy: could not save the switch: $error');
      return false;
    }
  }

  Future<void> touchPresence(String userId) async {
    if (!isReady) return;
    try {
      await client.from('profiles').update({
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', userId);
    } catch (_) {
      // Presence is best-effort.
    }
  }
}

/// App-wide singleton (Supabase itself is a singleton under the hood).
final supabaseService = SupabaseService();

final supabaseServiceProvider = Provider<SupabaseService>((_) => supabaseService);
