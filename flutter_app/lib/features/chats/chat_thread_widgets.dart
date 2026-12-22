part of 'chat_screen.dart';

// The thread's own small pieces: the empty thread, the waveform, the video
// note bubble, and the overflow menu's actions. Moved out of the screen file
// unchanged; none of them touches sending, sealing or storage.
/// First-run thread: one line of type, nothing else.
///
/// Ported from the harness empty state, not copied: the harness shipped a
/// fixed "FRIDAY, 4 DECEMBER" and a dead NEW CHAT tap, so the dateline is the
/// real date and the dead tap is gone.
class _EmptyThread extends StatelessWidget {
  const _EmptyThread({required this.title, this.dateline = '', this.onStart});

  final String? title;
  final String dateline;

  /// Puts the cursor in the composer: the one action an empty thread has.
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      // Scrollable even with one line, so the pull-to-refresh above still
      // works on a conversation that has nothing in it yet.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: EditorialTokens.listBottomPadding),
      children: [
        // No dateline and no oversized title: the app bar already says which
        // conversation this is. One quiet line, and the composer's own action.
        EditorialStateMessage(
          body: ar
              ? 'لا توجد رسائل بعد. اكتب أول رسالة أدناه.'
              : 'No messages yet. Write the first one below.',
          actionLabel: ar ? 'اكتب رسالة' : 'Write a message',
          onAction: onStart,
        ),
      ],
    );
  }
}

/// Animated pseudo-waveform bars shown while recording / on voice bubbles.
class _WaveformBars extends StatefulWidget {
  const _WaveformBars({required this.color});
  final Color color;

  @override
  State<_WaveformBars> createState() => _WaveformBarsState();
}

class _WaveformBarsState extends State<_WaveformBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(9, (i) {
            final phase = (_ctrl.value * 6.28) + (i * 0.9);
            final height = 6 + (10 * (0.5 + 0.5 * (phase % 3.14) / 3.14));
            return Container(
              width: 3,
              height: height,
              margin: const EdgeInsets.symmetric(horizontal: 1.2),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}

/// Circular Telegram-style video note bubble.
class _VideoNoteBubble extends StatefulWidget {
  const _VideoNoteBubble({required this.message});
  final Message message;

  @override
  State<_VideoNoteBubble> createState() => _VideoNoteBubbleState();
}

class _VideoNoteBubbleState extends State<_VideoNoteBubble> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final msg = widget.message;
      VideoPlayerController controller;
      if (msg.localFilePath != null) {
        controller = VideoPlayerController.file(File(msg.localFilePath!));
      } else {
        String? url;
        try {
          final meta = jsonDecode(msg.metadataJson) as Map<String, dynamic>;
          url = meta['mediaUrl'] as String?;
        } catch (_) {}
        if (url == null) return;
        controller = VideoPlayerController.networkUrl(Uri.parse(url));
      }
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      if (mounted) setState(() => _ready = true);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return GestureDetector(
      onTap: () {
        if (controller == null) return;
        if (controller.value.isPlaying) {
          controller.pause();
        } else {
          controller.play();
        }
        setState(() {});
      },
      child: ClipOval(
        child: SizedBox(
          width: 168,
          height: 168,
          child: controller != null && _ready
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: controller.value.size.width,
                          height: controller.value.size.height,
                          child: VideoPlayer(controller),
                        ),
                      ),
                    ),
                    if (!controller.value.isPlaying)
                      const Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 44),
                  ],
                )
              : Container(
                  color: EditorialTokens.of(context).ink.withValues(alpha: 0.06),
                  child: Icon(Icons.videocam_rounded, color: EditorialTokens.of(context).inkFaint, size: 40),
                ),
        ),
      ),
    );
  }
}

enum _ChatMenuAction {
  viewContact,
  search,
  customise,
  report,
  block,
  mute,
  media,
  clearChat,
  exportChat,
}
