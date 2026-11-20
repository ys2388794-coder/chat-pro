import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    } catch (error) {
      debugPrint('Supabase initialization failed: $error');
      throw const BackendUnavailableException();
    } finally {
      _initializing = null;
    }
  }

  /// Upserts the signed-in Clerk user into the `profiles` table so chats,
  /// usernames and presence stay in sync across devices.
  Future<void> syncClerkProfile({
    required String userId,
    required String username,
    required String displayName,
    required String email,
    String avatarUrl = '',
    String identityKey = '',
  }) async {
    await ensureInitialized();
    await client.from('profiles').upsert({
      'id': userId,
      'username': username,
      'display_name': displayName,
      'email': email,
      'avatar_url': avatarUrl,
      'identity_key': identityKey,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    });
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
