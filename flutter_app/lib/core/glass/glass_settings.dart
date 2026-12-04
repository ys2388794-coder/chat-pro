import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_database.dart';
import 'glass_tier.dart';

/// Settings keys (same `app_settings` table the rest of the app uses).
const String reduceVisualEffectsKey = 'reduce_visual_effects';
const String glassTierKey = 'glass_tier';

/// App-wide liquid-glass state: the quality tier and the "Reduce visual
/// effects" switch.
///
/// It *is* a [GlassController] (so the renderer consumes it directly) and lives
/// behind a Riverpod [ChangeNotifierProvider] so every screen and the settings
/// row share one instance. Persistence goes through [SettingsDao]; writes are
/// best-effort and never block or break the UI.
class GlassSettingsController extends GlassController {
  GlassSettingsController({required this.db, super.reduceEffects});

  final AppDatabase db;

  Future<void> _persist(String key, String value) async {
    try {
      await db.settingsDao.setString(key, value);
    } catch (error) {
      // A failed preference write must never affect the chat experience.
      debugPrint('Glass setting "$key" not persisted: $error');
    }
  }

  /// Loads persisted values. Called once during app bootstrap, before the first
  /// glass frame, so the app starts at the saved tier / flat mode.
  Future<void> restore() async {
    try {
      final reduce = await db.settingsDao.getString(reduceVisualEffectsKey);
      final tier = await db.settingsDao.getString(glassTierKey);
      restoreState(
        reduceEffects: reduce == 'true',
        tier: GlassTier.values.where((t) => t.name == tier).firstOrNull,
      );
      notifyListeners();
    } catch (error) {
      debugPrint('Glass settings could not be restored, using defaults: $error');
    }
  }

  void _persistAsync(String key, String value) {
    unawaited(_persist(key, value));
  }

  @override
  set reduceEffects(bool v) {
    if (v == reduceEffects) return;
    super.reduceEffects = v;
    _persistAsync(reduceVisualEffectsKey, '$v');
  }

  @override
  void setTier(GlassTier t) {
    final changed = t != tier;
    super.setTier(t);
    if (changed) _persistAsync(glassTierKey, t.name);
  }
}

/// Shared controller for the whole app.
final glassSettingsProvider = ChangeNotifierProvider<GlassSettingsController>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return GlassSettingsController(db: db);
});

/// Exposes the performance monitor so Settings can show the live fps estimate
/// and the active tier (transparency about the tier dropping behaviour).
final glassMonitorProvider = Provider<GlassPerformanceMonitor>((ref) {
  final controller = ref.watch(glassSettingsProvider);
  final monitor = GlassPerformanceMonitor(controller)..start();
  ref.onDispose(monitor.stop);
  return monitor;
});
