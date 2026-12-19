import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/dark_trust.dart';
import '../../core/theme/editorial_tokens.dart';
import 'appearance_settings.dart';
import 'chat_wallpaper.dart';

/// The customisation screen: the wallpaper of a conversation, the font size,
/// the bubble shape and the accent, all in Dark Trust's own language.
///
/// Everything it sets is stored per user and applies the moment it is tapped:
/// the preview at the top is the same wallpaper, shape, type size and accent the
/// thread will use, so the choice is made with the result in front of it.
class AppearanceScreen extends ConsumerStatefulWidget {
  const AppearanceScreen({super.key, this.conversationId, this.conversationTitle});

  /// The chat this was opened from. Null means the screen was opened from
  /// Settings and its wallpaper choice applies to every conversation.
  final String? conversationId;

  final String? conversationTitle;

  @override
  ConsumerState<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends ConsumerState<AppearanceScreen> {
  bool _busy = false;
  String? _notice;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(appearanceProvider).restore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    final appearance = ref.watch(appearanceProvider).value;
    final conversationId = widget.conversationId;
    final current = conversationId == null
        ? WallpaperSpec.parse(appearance.defaultWallpaper)
        : appearance.wallpaperFor(conversationId);
    final hasOwnWallpaper =
        conversationId != null && appearance.hasOwnWallpaper(conversationId);

    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      appBar: AppBar(
        title: Text(_t('المظهر', 'Appearance')),
        actions: [
          if (widget.conversationTitle != null && widget.conversationTitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 18),
              child: Center(
                child: Text(
                  widget.conversationTitle!,
                  style: TextStyle(fontSize: 13, color: tokens.inkFaint),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          _preview(appearance, current, tokens),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              _t(
                'كل اختيار بيتحفظ على طول وبيتطبق من غير ما تقفل الشاشة.',
                'Every choice is saved at once and applied without leaving the screen.',
              ),
              style: TextStyle(fontSize: 12.5, height: 1.5, color: tokens.inkFaint),
            ),
          ),
          _sectionLabel(
            _t('الخلفية', 'Wallpaper'),
            tokens,
            trailing: conversationId == null
                ? _t('لكل المحادثات', 'Every conversation')
                : _t('للمحادثة دي', 'This conversation'),
          ),
          _wallpapers(appearance, current, conversationId, hasOwnWallpaper),
          if (conversationId != null && !hasOwnWallpaper)
            _hint(
              _t(
                'المحادثة دي ماشية على خلفية كل المحادثات. اختار واحدة فوق وتبقى ليها لوحدها.',
                'This chat follows the shared wallpaper. Pick one above to give it its own.',
              ),
              tokens,
            ),
          if (conversationId != null && hasOwnWallpaper)
            _hint(
              _t(
                'الخلفية دي للمحادثة دي بس. باقي المحادثات زي ما هي.',
                'This wallpaper is for this chat only. The others keep theirs.',
              ),
              tokens,
            ),
          _sectionLabel(_t('حجم الخط', 'Text size'), tokens),
          _fontSteps(appearance, tokens),
          _sectionLabel(_t('شكل الفقاعة', 'Bubble shape'), tokens),
          _bubbleShapes(appearance, tokens),
          _sectionLabel(_t('لون التمييز', 'Accent'), tokens),
          _accents(appearance, tokens),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: Text(
                _notice!,
                style: const TextStyle(fontSize: 12.5, color: DarkTrust.danger),
              ),
            ),
        ],
      ),
    );
  }

  // ── Preview ───────────────────────────────────────────────────────────────

  Widget _preview(
    ChatAppearance appearance,
    WallpaperSpec wallpaper,
    EditorialTokens tokens,
  ) {
    final accent = appearance.accent.color;
    final direction = Directionality.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: SizedBox(
          height: 250,
          child: ChatWallpaperView(
            spec: wallpaper,
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(appearance.fontStep.scale)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: DarkTrust.surface.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _t('اليوم', 'TODAY'),
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.6,
                            color: tokens.inkFaint,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _previewBubble(
                      text: _t('إزيك يا يوسف، أخبارك إيه؟', 'Hey, how are you?'),
                      mine: false,
                      accent: accent,
                      shape: appearance.bubbleShape,
                      direction: direction,
                    ),
                    const SizedBox(height: 8),
                    _previewBubble(
                      text: _t('تمام الحمد لله ❤️', 'All good, thanks ❤️'),
                      mine: true,
                      accent: accent,
                      shape: appearance.bubbleShape,
                      direction: direction,
                      time: '21:04',
                    ),
                    const Spacer(),
                    Container(
                      height: 42,
                      padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
                      decoration: BoxDecoration(
                        color: DarkTrust.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: DarkTrust.hairline),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _t('اكتب رسالة', 'Message'),
                              style: TextStyle(
                                fontSize: 14,
                                color: tokens.inkFaint,
                              ),
                            ),
                          ),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_upward_rounded,
                              size: 18,
                              color: DarkTrust.canvas,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewBubble({
    required String text,
    required bool mine,
    required Color accent,
    required BubbleShape shape,
    required TextDirection direction,
    String? time,
  }) {
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.62,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: mine
                  ? accent.withValues(alpha: 0.14)
                  : DarkTrust.text.withValues(alpha: 0.06),
              borderRadius: shape.radiusFor(mine: mine, direction: direction),
            ),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                height: 1.3,
                color: DarkTrust.text,
              ),
            ),
          ),
          if (time != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 3, end: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    time,
                    style: TextStyle(fontSize: 10, color: DarkTrust.textTertiary),
                  ),
                  const SizedBox(width: 3),
                  Icon(Icons.done_all_rounded, size: 13, color: accent),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── Wallpaper picker ──────────────────────────────────────────────────────

  Widget _wallpapers(
    ChatAppearance appearance,
    WallpaperSpec current,
    String? conversationId,
    bool hasOwnWallpaper,
  ) {
    final tokens = EditorialTokens.of(context);
    return SizedBox(
      height: 108,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          for (final id in WallpaperSpec.curatedIds)
            _wallpaperTile(
              spec: WallpaperSpec.curated(id),
              selected: !current.isPhoto && current.id == id,
              tokens: tokens,
              onTap: () => ref
                  .read(appearanceProvider)
                  .setWallpaper(conversationId, WallpaperSpec.curated(id)),
            ),
          _wallpaperTile(
            spec: current.isPhoto ? current : const WallpaperSpec.photo(''),
            selected: current.isPhoto,
            tokens: tokens,
            busy: _busy,
            onTap: _pickPhoto,
            icon: current.isPhoto ? null : Icons.add_photo_alternate_outlined,
            label: current.isPhoto
                ? _t('صورتك', 'Your photo')
                : _t('صورة من معرضك', 'From your gallery'),
          ),
          if (conversationId != null && hasOwnWallpaper)
            _resetTile(tokens, () {
              ref.read(appearanceProvider).clearWallpaper(conversationId);
            }),
        ],
      ),
    );
  }

  Widget _wallpaperTile({
    required WallpaperSpec spec,
    required bool selected,
    required EditorialTokens tokens,
    required VoidCallback onTap,
    bool busy = false,
    IconData? icon,
    String? label,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected ? tokens.accent : DarkTrust.hairline,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: icon == null && spec.isPhoto
                      ? WallpaperSwatch(spec: spec, size: 62, radius: 15)
                      : Stack(
                          alignment: Alignment.center,
                          children: [
                            WallpaperSwatch(spec: spec, size: 62, radius: 15),
                            if (icon != null)
                              Icon(icon, size: 22, color: DarkTrust.textSecondary),
                          ],
                        ),
                ),
                if (selected)
                  PositionedDirectional(
                    top: 6,
                    end: 6,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: tokens.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: DarkTrust.canvas,
                      ),
                    ),
                  ),
                if (busy && selected)
                  const Positioned.fill(
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 66,
              child: Text(
                label ?? spec.label(_isArabic),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: selected ? tokens.ink : tokens.inkFaint,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resetTile(EditorialTokens tokens, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: DarkTrust.hairline),
              ),
              child: Icon(
                Icons.restart_alt_rounded,
                size: 22,
                color: tokens.inkFaint,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 66,
              child: Text(
                _t('زي العام', 'Shared one'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: tokens.inkFaint),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Font size ─────────────────────────────────────────────────────────────

  Widget _fontSteps(ChatAppearance appearance, EditorialTokens tokens) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          for (final step in FontStep.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: InkWell(
                  onTap: () =>
                      ref.read(appearanceProvider).setFontStep(step),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: step == appearance.fontStep
                          ? appearance.accent.color.withValues(alpha: 0.16)
                          : DarkTrust.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: step == appearance.fontStep
                            ? appearance.accent.color
                            : DarkTrust.hairline,
                      ),
                    ),
                    child: Text(
                      _isArabic ? step.ar : step.en,
                      style: TextStyle(
                        fontSize: 14 * step.scale,
                        fontWeight: FontWeight.w500,
                        color: step == appearance.fontStep
                            ? appearance.accent.color
                            : tokens.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Bubble shape ──────────────────────────────────────────────────────────

  Widget _bubbleShapes(ChatAppearance appearance, EditorialTokens tokens) {
    final direction = Directionality.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          for (final shape in BubbleShape.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: InkWell(
                  onTap: () =>
                      ref.read(appearanceProvider).setBubbleShape(shape),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: DarkTrust.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: shape == appearance.bubbleShape
                            ? appearance.accent.color
                            : DarkTrust.hairline,
                      ),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 58,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: appearance.accent.color.withValues(alpha: 0.16),
                            borderRadius: shape.radiusFor(
                              mine: false,
                              direction: direction,
                            ),
                          ),
                          child: Text(
                            'أهلاً',
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _isArabic ? shape.ar : shape.en,
                          style: TextStyle(
                            fontSize: 12,
                            color: shape == appearance.bubbleShape
                                ? appearance.accent.color
                                : tokens.inkFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Accent ────────────────────────────────────────────────────────────────

  Widget _accents(ChatAppearance appearance, EditorialTokens tokens) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          for (final choice in AccentChoice.values)
            Expanded(
              child: InkWell(
                onTap: () => ref.read(appearanceProvider).setAccent(choice),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: choice.color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: choice == appearance.accent
                                ? DarkTrust.text
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: choice == appearance.accent
                            ? const Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: DarkTrust.canvas,
                              )
                            : null,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _isArabic ? choice.ar : choice.en,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: choice == appearance.accent
                              ? tokens.ink
                              : tokens.inkFaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Bits ──────────────────────────────────────────────────────────────────

  Widget _sectionLabel(String text, EditorialTokens tokens, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 26, 24, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                letterSpacing: 1.8,
                fontWeight: FontWeight.w500,
                color: tokens.inkFaint,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing,
              style: TextStyle(fontSize: 11.5, color: tokens.inkAt(0.38)),
            ),
        ],
      ),
    );
  }

  Widget _hint(String text, EditorialTokens tokens) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.5, color: tokens.inkFaint),
      ),
    );
  }

  // ── Photo wallpaper ───────────────────────────────────────────────────────

  Future<void> _pickPhoto() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 88,
      );
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final documents = await getApplicationDocumentsDirectory();
      final directory = Directory('${documents.path}/wallpapers')
        ..createSync(recursive: true);
      final controller = ref.read(appearanceProvider);
      final uid = controller.uid ?? 'local';
      final scope = widget.conversationId ?? 'all';
      final target =
          '${directory.path}/${uid}_${scope}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(picked.path).copy(target);

      // Keep only the photo in use: an old wallpaper for the same scope is
      // dead weight in the app's own folder.
      final previous = widget.conversationId == null
          ? WallpaperSpec.parse(controller.value.defaultWallpaper)
          : controller.value.wallpaperFor(widget.conversationId!);
      final previousPath = previous.photoPath;
      controller.setWallpaper(widget.conversationId, WallpaperSpec.photo(target));
      if (previousPath != null && previousPath != target) {
        try {
          final old = File(previousPath);
          if (old.existsSync() && old.path.startsWith(directory.path)) {
            old.deleteSync();
          }
        } catch (_) {
          // A leftover file is harmless; the choice is what matters.
        }
      }
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = _t(
          'مقدرناش نستخدم الصورة دي. جرّب صورة تانية.',
          "That photo could not be used. Try another one.",
        );
      });
    }
  }
}
