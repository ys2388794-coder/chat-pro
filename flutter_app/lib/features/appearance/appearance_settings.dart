import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/editorial_tokens.dart';
import 'chat_wallpaper.dart';

/// The three font sizes the app offers.
///
/// One choice, applied to the whole app through `MediaQuery.textScaler` in the
/// app's builder, so a screen cannot forget it and every screen that already
/// sizes its own text follows the same step.
enum FontStep {
  small('صغير', 'Small', 0.92),
  medium('متوسط', 'Medium', 1.0),
  large('كبير', 'Large', 1.12);

  const FontStep(this.ar, this.en, this.scale);

  final String ar;
  final String en;

  /// Multiplier over the sizes the screens already use.
  final double scale;

  static FontStep parse(String? raw) =>
      values.where((step) => step.name == raw).firstOrNull ?? FontStep.medium;
}

/// The bubble shapes. Curated: three, not a free-for-all.
///
/// The fill, the tick and the type stay Dark Trust; only the corner changes.
enum BubbleShape {
  capsule('كابسولة', 'Capsule', 22, 22),
  soft('ناعمة', 'Soft', 18, 6),
  square('مربعة', 'Square', 8, 8);

  const BubbleShape(this.ar, this.en, this.radius, this.tailRadius);

  final String ar;
  final String en;

  /// Every corner but the tapered one.
  final double radius;

  /// The corner nearest the sender's own edge. Equal to [radius] on the shapes
  /// that do not taper.
  final double tailRadius;

  static BubbleShape parse(String? raw) =>
      values.where((shape) => shape.name == raw).firstOrNull ??
      BubbleShape.capsule;

  /// The bubble's corners for a message from [mine], in the reading direction.
  BorderRadius radiusFor({
    required bool mine,
    required TextDirection direction,
  }) => editorialBubbleCorners(
    radius: radius,
    tailRadius: tailRadius,
    mine: mine,
    direction: direction,
  );
}

/// The accent choices.
///
/// Dark Trust has one hue for primary actions, so the palette offers steps of
/// that same teal rather than new colours: nothing here introduces a sixth hue
/// or the purple/pink the design rejects.
enum AccentChoice {
  teal('تركوازي', 'Teal', Color(0xFF00D1A9)),
  mint('نعناعي', 'Mint', Color(0xFF4FE0C2)),
  deep('غامق', 'Deep', Color(0xFF00A98C)),
  pale('فاتح', 'Pale', Color(0xFF9BE8DA));

  const AccentChoice(this.ar, this.en, this.color);

  final String ar;
  final String en;
  final Color color;

  static AccentChoice parse(String? raw) =>
      values.where((choice) => choice.name == raw).firstOrNull ??
      AccentChoice.teal;
}

/// Everything the customisation screen can set, as one immutable value.
@immutable
class ChatAppearance {
  const ChatAppearance({
    this.fontStep = FontStep.medium,
    this.bubbleShape = BubbleShape.capsule,
    this.accent = AccentChoice.teal,
    this.defaultWallpaper = WallpaperSpec.canvasId,
    this.wallpapers = const <String, String>{},
  });

  final FontStep fontStep;
  final BubbleShape bubbleShape;
  final AccentChoice accent;

  /// The wallpaper of every conversation that has not been given its own.
  final String defaultWallpaper;

  /// Per-conversation overrides, keyed by conversation id.
  final Map<String, String> wallpapers;

  /// The wallpaper a conversation draws behind its messages.
  WallpaperSpec wallpaperFor(String conversationId) =>
      WallpaperSpec.parse(wallpapers[conversationId] ?? defaultWallpaper);

  bool hasOwnWallpaper(String conversationId) =>
      wallpapers.containsKey(conversationId);

  ChatAppearance copyWith({
    FontStep? fontStep,
    BubbleShape? bubbleShape,
    AccentChoice? accent,
    String? defaultWallpaper,
    Map<String, String>? wallpapers,
  }) => ChatAppearance(
    fontStep: fontStep ?? this.fontStep,
    bubbleShape: bubbleShape ?? this.bubbleShape,
    accent: accent ?? this.accent,
    defaultWallpaper: defaultWallpaper ?? this.defaultWallpaper,
    wallpapers: wallpapers ?? this.wallpapers,
  );
}

/// Reads and writes the appearance choices, per user.
///
/// Keys are namespaced by the account's uid, so two accounts on one phone keep
/// their own font size, shape, accent and wallpapers. Writes are best-effort:
/// a preference that cannot be stored must never break the chat.
class AppearanceController extends ChangeNotifier {
  AppearanceController({required this.db, String? uid}) : _uid = uid;

  final AppDatabase db;
  String? _uid;

  ChatAppearance _value = const ChatAppearance();
  ChatAppearance get value => _value;

  bool _restored = false;
  bool get restored => _restored;

  /// Root of every key this controller owns.
  static const String root = 'appearance';

  String? get uid => _uid;

  String _key(String suffix) =>
      _uid == null ? '$root.$suffix' : '$root.$_uid.$suffix';

  String get _prefix => '$root.$_uid.';

  /// Loads the saved choices for the active account.
  ///
  /// Idempotent: the app calls it at startup and the screen calls it when it
  /// opens, and only the first call hits the database.
  Future<void> restore({String? uid, bool force = false}) async {
    if (_restored && !force && (uid == null || uid == _uid)) return;
    try {
      final resolved =
          uid ?? _uid ?? (await db.accountsDao.getActiveAccount())?.uid;
      if (resolved == null) {
        _restored = true;
        notifyListeners();
        return;
      }
      _uid = resolved;
      final entries = await db.settingsDao.entriesWithPrefix(_prefix);
      final wallpapers = <String, String>{};
      for (final entry in entries.entries) {
        final suffix = entry.key.substring(_prefix.length);
        if (!suffix.startsWith('wallpaper.')) continue;
        final conversationId = suffix.substring('wallpaper.'.length);
        if (conversationId.isEmpty || conversationId == 'default') continue;
        wallpapers[conversationId] = entry.value;
      }
      _value = ChatAppearance(
        fontStep: FontStep.parse(entries['${_prefix}font']),
        bubbleShape: BubbleShape.parse(entries['${_prefix}bubble']),
        accent: AccentChoice.parse(entries['${_prefix}accent']),
        defaultWallpaper:
            entries['${_prefix}wallpaper.default'] ?? WallpaperSpec.canvasId,
        wallpapers: wallpapers,
      );
      _restored = true;
      notifyListeners();
    } catch (error) {
      // Defaults are a valid look: the app keeps working with them.
      debugPrint('Appearance settings could not be restored: $error');
      _restored = true;
      notifyListeners();
    }
  }

  /// Re-reads after the active account changed.
  Future<void> reload() async {
    _uid = null;
    _restored = false;
    await restore(force: true);
  }

  Future<void> _persist(String suffix, String? value) async {
    try {
      final key = _key(suffix);
      if (value == null) {
        await db.settingsDao.remove(key);
      } else {
        await db.settingsDao.setString(key, value);
      }
    } catch (error) {
      debugPrint('Appearance setting "$suffix" not persisted: $error');
    }
  }

  void setFontStep(FontStep step) {
    if (step == _value.fontStep) return;
    _value = _value.copyWith(fontStep: step);
    notifyListeners();
    unawaited(_persist('font', step.name));
  }

  void setBubbleShape(BubbleShape shape) {
    if (shape == _value.bubbleShape) return;
    _value = _value.copyWith(bubbleShape: shape);
    notifyListeners();
    unawaited(_persist('bubble', shape.name));
  }

  void setAccent(AccentChoice accent) {
    if (accent == _value.accent) return;
    _value = _value.copyWith(accent: accent);
    notifyListeners();
    unawaited(_persist('accent', accent.name));
  }

  /// Sets the wallpaper of one conversation, or of every conversation when
  /// [conversationId] is null.
  void setWallpaper(String? conversationId, WallpaperSpec spec) {
    if (conversationId == null) {
      setDefaultWallpaper(spec);
      return;
    }
    final wallpapers = Map<String, String>.of(_value.wallpapers)
      ..[conversationId] = spec.encode();
    _value = _value.copyWith(wallpapers: wallpapers);
    notifyListeners();
    unawaited(_persist('wallpaper.$conversationId', spec.encode()));
  }

  /// Drops a conversation's own wallpaper so it follows the default again.
  void clearWallpaper(String conversationId) {
    if (!_value.wallpapers.containsKey(conversationId)) return;
    final wallpapers = Map<String, String>.of(_value.wallpapers)
      ..remove(conversationId);
    _value = _value.copyWith(wallpapers: wallpapers);
    notifyListeners();
    unawaited(_persist('wallpaper.$conversationId', null));
  }

  void setDefaultWallpaper(WallpaperSpec spec) {
    _value = _value.copyWith(defaultWallpaper: spec.encode());
    notifyListeners();
    unawaited(_persist('wallpaper.default', spec.encode()));
  }
}

/// One controller for the whole app: the theme, the text scale and every
/// thread read this instance.
final appearanceProvider = ChangeNotifierProvider<AppearanceController>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final controller = AppearanceController(db: db);
  unawaited(controller.restore());
  // ChangeNotifierProvider disposes the controller itself.
  return controller;
});
