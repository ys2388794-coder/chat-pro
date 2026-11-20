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
    String? body,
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
          'body': body ?? '',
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

  /// Cleans a raw handle into a valid username: lowercase letters, digits,
  /// '_' or '.', 3–24 chars. Falls back to 'user'.
  static String cleanUsername(String raw) {
    var clean = raw.trim().toLowerCase();
    clean = clean.replaceAll(RegExp(r'^@'), '');
    clean = clean.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    if (clean.length > 24) clean = clean.substring(0, 24);
    return clean.length < 3 ? 'user' : clean;
  }

  /// Derives a username candidate from an email address or display name.
  static String usernameFromIdentity({required String email, required String displayName}) {
    final fromEmail = email.split('@').first;
    if (fromEmail.isNotEmpty) return cleanUsername(fromEmail);
    return cleanUsername(displayName.replaceAll(RegExp(r'\s+'), ''));
  }

  /// Upserts the signed-in Clerk user into the `profiles` table so chats,
  /// usernames and presence stay in sync across devices. Guarantees a
  /// unique username (appends a numeric suffix on collision) and returns
  /// the final username stored.
  Future<String> syncClerkProfile({
    required String userId,
    required String username,
    required String displayName,
    required String email,
    String avatarUrl = '',
    String identityKey = '',
  }) async {
    await ensureInitialized();

    var candidate = cleanUsername(username);
    if (candidate == 'user' && username.trim().length < 3) {
      candidate = usernameFromIdentity(email: email, displayName: displayName);
    }

    for (var attempt = 0; attempt < 12; attempt++) {
      final taken = await client
          .from('profiles')
          .select('id')
          .eq('username', candidate)
          .limit(1);
      final rows = taken as List;
      final takenByOther = rows.isNotEmpty && rows.first['id'] != userId;
      if (!takenByOther) break;
      final suffix = '${(attempt + 2) * 7 + candidate.length}';
      final base = candidate.length + suffix.length > 24
          ? candidate.substring(0, 24 - suffix.length)
          : candidate;
      candidate = '$base$suffix';
    }

    await client.from('profiles').upsert({
      'id': userId,
      'username': candidate,
      'display_name': displayName,
      'email': email,
      'avatar_url': avatarUrl,
      'identity_key': identityKey,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    });
    return candidate;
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
