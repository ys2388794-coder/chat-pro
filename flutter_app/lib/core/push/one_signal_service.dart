import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import '../config/app_config.dart';

/// Single owner of the OneSignal plugin.
///
/// The plugin must be initialized — `OneSignal.initialize(appId)`,
/// which calls the native `initWithContext` for you — before
/// anything calls into it. Calling `login`/`logout` first throws
/// `PlatformException` ("Must call 'initWithContext' first"), both
/// directly and as a late async error that surfaces after the
/// caller (a test, a screen) has already completed.
///
/// Initialization is memoized so it runs exactly once and every
/// caller awaits the same future. All identity changes go through
/// [setIdentity], which serializes them on one queue and discards
/// stale queued operations when auth changes. That serialization —
/// not a try/catch around a bare call — is what prevents the late
/// async exception.
class OneSignalService {
  OneSignalService._();
  static final OneSignalService instance = OneSignalService._();

  Future<void>? _initFuture;
  Future<void> _queue = Future<void>.value();
  int _identityEpoch = 0;
  String? _currentIdentity;

  /// Memoized initialization. Safe to call from anywhere, any number
  /// of times; only the first call runs the plugin init, and every
  /// caller awaits the same future. Call this in `main()` before
  /// auth init and before `runApp`, and in the integration-test
  /// harness via `setUpAll` (pumpWidget does not run `main()`).
  Future<void> initialize() => _initFuture ??= _doInitialize();

  Future<void> _doInitialize() async {
    if (!AppConfig.isOneSignalConfigured) return;
    try {
      await OneSignal.initialize(AppConfig.oneSignalAppId);
    } catch (e) {
      debugPrint('OneSignal unavailable on this device: $e');
    }
  }

  /// Serialized identity change: a non-null [userId] links the
  /// device to that user, null unlinks it. Operations queued behind
  /// a newer auth change are discarded instead of running against
  /// stale state. Never throws — push identity is best-effort and
  /// must not fail auth.
  Future<void> setIdentity(String? userId) {
    final epoch = ++_identityEpoch;
    final op = _queue.then((_) async {
      if (epoch != _identityEpoch) return; // superseded before running
      if (!AppConfig.isOneSignalConfigured) return;
      await initialize();
      if (epoch != _identityEpoch) return; // superseded during init
      try {
        if (userId == null) {
          OneSignal.logout();
        } else {
          OneSignal.login(userId);
        }
        _currentIdentity = userId;
      } catch (_) {
        // Best-effort: never fail auth because of push identity.
      }
    });
    // Keep the chain alive even if an op errors.
    _queue = op.catchError((_) {});
    return op;
  }

  /// Shows the system notification prompt.
  ///
  /// Android 13+ and iOS only deliver notifications after the app asks, and
  /// nothing in this app ever asked: no device could receive a push even with
  /// the backend fully configured. Returns whether the user allowed it. Never
  /// throws, and never re-asks on its own; the caller decides when to ask once.
  Future<bool> requestPermission() async {
    if (!AppConfig.isOneSignalConfigured) return false;
    await initialize();
    try {
      final granted = await OneSignal.Notifications.requestPermission(true);
      return granted;
    } catch (e) {
      debugPrint('OneSignal permission request failed: $e');
      return false;
    }
  }

  /// The identity currently linked, if any (diagnostics only).
  String? get currentIdentity => _currentIdentity;
}
