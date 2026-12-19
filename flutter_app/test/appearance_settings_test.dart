import 'package:chat_pro/core/db/app_database.dart';
import 'package:chat_pro/features/appearance/appearance_settings.dart';
import 'package:chat_pro/features/appearance/chat_wallpaper.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The customisation choices are the user's own and they are per user: these
/// tests hold the storage contract (a fresh controller is what the next launch
/// builds), the wallpaper's per-conversation rule, and the two shape rules that
/// decide how a bubble reads.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Future<void> seedAccount(String uid) => db.accountsDao.upsertAndActivate(
    LocalAccountsCompanion.insert(
      uid: uid,
      email: '$uid@example.com',
      username: uid,
      displayName: uid,
      publicKey: 'key-$uid',
    ),
  );

  test('a fresh account opens on Dark Trust\'s own look', () async {
    await seedAccount('u1');
    final controller = AppearanceController(db: db);
    addTearDown(controller.dispose);
    await controller.restore();

    expect(controller.value.fontStep, FontStep.medium);
    expect(controller.value.bubbleShape, BubbleShape.capsule);
    expect(controller.value.accent, AccentChoice.teal);
    expect(controller.value.defaultWallpaper, WallpaperSpec.canvasId);
    expect(controller.value.wallpapers, isEmpty);
    expect(controller.uid, 'u1');
  });

  test('every choice is stored under the account and survives a restart',
      () async {
    await seedAccount('u1');
    final controller = AppearanceController(db: db);
    addTearDown(controller.dispose);
    await controller.restore();

    controller.setFontStep(FontStep.large);
    controller.setBubbleShape(BubbleShape.soft);
    controller.setAccent(AccentChoice.deep);
    controller.setDefaultWallpaper(const WallpaperSpec.curated(WallpaperSpec.glowId));

    // The keys are namespaced by the account, not global.
    expect(await db.settingsDao.getString('appearance.u1.font'), 'large');
    expect(await db.settingsDao.getString('appearance.u1.bubble'), 'soft');
    expect(await db.settingsDao.getString('appearance.u1.accent'), 'deep');
    expect(
      await db.settingsDao.getString('appearance.u1.wallpaper.default'),
      WallpaperSpec.glowId,
    );

    final restarted = AppearanceController(db: db);
    addTearDown(restarted.dispose);
    await restarted.restore();
    expect(restarted.value.fontStep, FontStep.large);
    expect(restarted.value.bubbleShape, BubbleShape.soft);
    expect(restarted.value.accent, AccentChoice.deep);
    expect(restarted.value.wallpaperFor('anything').id, WallpaperSpec.glowId);
  });

  test('two accounts on one phone keep their own choices', () async {
    await seedAccount('u1');
    final first = AppearanceController(db: db, uid: 'u1');
    addTearDown(first.dispose);
    await first.restore();
    first.setFontStep(FontStep.small);
    first.setAccent(AccentChoice.pale);

    await seedAccount('u2');
    final second = AppearanceController(db: db);
    addTearDown(second.dispose);
    await second.restore();
    expect(second.uid, 'u2');
    expect(second.value.fontStep, FontStep.medium);
    expect(second.value.accent, AccentChoice.teal);

    final backToFirst = AppearanceController(db: db, uid: 'u1');
    addTearDown(backToFirst.dispose);
    await backToFirst.restore();
    expect(backToFirst.value.fontStep, FontStep.small);
    expect(backToFirst.value.accent, AccentChoice.pale);
  });

  test('a wallpaper belongs to its conversation, and the rest follow the default',
      () async {
    await seedAccount('u1');
    final controller = AppearanceController(db: db);
    addTearDown(controller.dispose);
    await controller.restore();

    controller.setDefaultWallpaper(const WallpaperSpec.curated(WallpaperSpec.wavesId));
    controller.setWallpaper('chat-a', const WallpaperSpec.curated(WallpaperSpec.dotsId));

    expect(controller.value.wallpaperFor('chat-a').id, WallpaperSpec.dotsId);
    expect(controller.value.wallpaperFor('chat-b').id, WallpaperSpec.wavesId);
    expect(controller.value.hasOwnWallpaper('chat-a'), isTrue);
    expect(controller.value.hasOwnWallpaper('chat-b'), isFalse);

    final restarted = AppearanceController(db: db);
    addTearDown(restarted.dispose);
    await restarted.restore();
    expect(restarted.value.wallpaperFor('chat-a').id, WallpaperSpec.dotsId);
    expect(restarted.value.wallpaperFor('chat-b').id, WallpaperSpec.wavesId);
  });

  test('clearing a conversation wallpaper puts it back on the default', () async {
    await seedAccount('u1');
    final controller = AppearanceController(db: db);
    addTearDown(controller.dispose);
    await controller.restore();

    controller.setWallpaper('chat-a', const WallpaperSpec.curated(WallpaperSpec.gridId));
    controller.clearWallpaper('chat-a');

    expect(controller.value.hasOwnWallpaper('chat-a'), isFalse);
    expect(controller.value.wallpaperFor('chat-a').id, WallpaperSpec.canvasId);
    expect(
      await db.settingsDao.getString('appearance.u1.wallpaper.chat-a'),
      isNull,
    );
  });

  test('a photo wallpaper is stored as its path and read back', () async {
    await seedAccount('u1');
    final controller = AppearanceController(db: db);
    addTearDown(controller.dispose);
    await controller.restore();

    controller.setWallpaper(
      'chat-a',
      const WallpaperSpec.photo('/data/wallpapers/u1_chat-a_1.jpg'),
    );

    final stored = await db.settingsDao.getString('appearance.u1.wallpaper.chat-a');
    expect(stored, 'photo:/data/wallpapers/u1_chat-a_1.jpg');

    final restarted = AppearanceController(db: db);
    addTearDown(restarted.dispose);
    await restarted.restore();
    final spec = restarted.value.wallpaperFor('chat-a');
    expect(spec.isPhoto, isTrue);
    expect(spec.photoPath, '/data/wallpapers/u1_chat-a_1.jpg');
  });

  test('an unknown or broken stored value falls back to the plain canvas', () {
    expect(WallpaperSpec.parse(null).id, WallpaperSpec.canvasId);
    expect(WallpaperSpec.parse('').id, WallpaperSpec.canvasId);
    expect(WallpaperSpec.parse('neon').id, WallpaperSpec.canvasId);
    expect(WallpaperSpec.parse('photo:').id, WallpaperSpec.canvasId);
    expect(FontStep.parse('huge'), FontStep.medium);
    expect(BubbleShape.parse(null), BubbleShape.capsule);
    expect(AccentChoice.parse('purple'), AccentChoice.teal);
  });

  test('the capsule has one radius and the soft shape tapers on the sender side',
      () {
    final capsule = BubbleShape.capsule.radiusFor(
      mine: true,
      direction: TextDirection.rtl,
    );
    expect(capsule, BorderRadius.circular(22));

    final mineRtl = BubbleShape.soft.radiusFor(
      mine: true,
      direction: TextDirection.rtl,
    );
    // Outgoing in Arabic sits on the left: the tapered corner is bottom-left.
    expect(mineRtl.bottomLeft, const Radius.circular(6));
    expect(mineRtl.bottomRight, const Radius.circular(18));

    final theirsRtl = BubbleShape.soft.radiusFor(
      mine: false,
      direction: TextDirection.rtl,
    );
    expect(theirsRtl.bottomRight, const Radius.circular(6));
    expect(theirsRtl.bottomLeft, const Radius.circular(18));

    final theirsLtr = BubbleShape.soft.radiusFor(
      mine: false,
      direction: TextDirection.ltr,
    );
    expect(theirsLtr.bottomLeft, const Radius.circular(6));
  });

  test('the text sizes go small, medium, large', () {
    expect(FontStep.small.scale, lessThan(FontStep.medium.scale));
    expect(FontStep.medium.scale, lessThan(FontStep.large.scale));
    expect(FontStep.medium.scale, 1.0);
  });

  test('every accent is a step of the brand teal, not a new hue', () {
    // Dark Trust allows one hue for primary actions: the choices vary the
    // lightness of that teal and nothing else.
    for (final choice in AccentChoice.values) {
      final hue = HSVColor.fromColor(choice.color).hue;
      expect(
        hue,
        inInclusiveRange(150, 180),
        reason: '${choice.name} leaves the teal family',
      );
    }
  });
}
