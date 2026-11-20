import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Result returned by [PreSendEditorScreen] when the user taps Send.
class PreSendResult {
  const PreSendResult({required this.path, required this.caption, required this.type});
  final String path;
  final String caption;
  final String type; // image | video | file
}

/// Full-screen pre-send preview & editor:
/// images can be cropped, rotated, drawn on and given a text overlay;
/// videos preview inline; files show name/size. Every type accepts a
/// caption that is sent as the accompanying message.
class PreSendEditorScreen extends StatefulWidget {
  const PreSendEditorScreen({
    super.key,
    required this.filePath,
    required this.type,
    this.fileName,
  });

  final String filePath;
  final String type; // image | video | file
  final String? fileName;

  static Future<PreSendResult?> show(
    BuildContext context, {
    required String filePath,
    required String type,
    String? fileName,
  }) {
    return Navigator.of(context).push<PreSendResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PreSendEditorScreen(filePath: filePath, type: type, fileName: fileName),
      ),
    );
  }

  @override
  State<PreSendEditorScreen> createState() => _PreSendEditorScreenState();
}

class _PreSendEditorScreenState extends State<PreSendEditorScreen> {
  final _captionCtrl = TextEditingController();
  final _boundaryKey = GlobalKey();

  late String _currentPath;
  int _quarterTurns = 0;
  bool _drawing = false;
  final List<List<Offset>> _strokes = [];
  List<Offset>? _currentStroke;
  String _overlayText = '';
  bool _busy = false;

  VideoPlayerController? _videoController;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _currentPath = widget.filePath;
    if (widget.type == 'video') {
      final controller = VideoPlayerController.file(File(widget.filePath));
      _videoController = controller;
      controller.initialize().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  String get _displayName =>
      widget.fileName ?? _currentPath.split(Platform.pathSeparator).last;

  Future<int> get _fileSize async {
    try {
      return await File(_currentPath).length();
    } catch (_) {
      return 0;
    }
  }

  Future<void> _crop() async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: _currentPath,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: _isArabic ? 'قص الصورة' : 'Crop Image',
          lockAspectRatio: false,
        ),
        IOSUiSettings(title: _isArabic ? 'قص الصورة' : 'Crop Image'),
      ],
    );
    if (cropped != null && mounted) {
      setState(() {
        _currentPath = cropped.path;
        _strokes.clear();
      });
    }
  }

  Future<void> _editOverlayText() async {
    final ctrl = TextEditingController(text: _overlayText);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isArabic ? 'نص على الصورة' : 'Text overlay'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: _isArabic ? 'اكتب نصاً…' : 'Type something…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(_isArabic ? 'إلغاء' : 'Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(_isArabic ? 'تم' : 'Done'),
          ),
        ],
      ),
    );
    if (result != null) setState(() => _overlayText = result);
  }

  /// Exports the edited preview (rotation + drawing + text) to a PNG file.
  Future<String> _exportEditedImage() async {
    final boundary = _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return _currentPath;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return _currentPath;
    final dir = await getTemporaryDirectory();
    final out = File('${dir.path}/edited_${DateTime.now().millisecondsSinceEpoch}.png');
    await out.writeAsBytes(byteData.buffer.asUint8List());
    return out.path;
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    var path = _currentPath;
    try {
      if (widget.type == 'image' &&
          (_quarterTurns % 4 != 0 || _strokes.isNotEmpty || _overlayText.isNotEmpty)) {
        path = await _exportEditedImage();
      }
    } catch (_) {
      path = _currentPath;
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      PreSendResult(path: path, caption: _captionCtrl.text.trim(), type: widget.type),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(_isArabic ? 'معاينة قبل الإرسال' : 'Preview before sending'),
        actions: [
          if (widget.type == 'image') ...[
            IconButton(tooltip: 'Crop', icon: const Icon(Icons.crop_rounded), onPressed: _crop),
            IconButton(
              tooltip: 'Rotate',
              icon: const Icon(Icons.rotate_right_rounded),
              onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
            ),
            IconButton(
              tooltip: 'Draw',
              icon: Icon(_drawing ? Icons.brush_rounded : Icons.brush_outlined),
              onPressed: () => setState(() => _drawing = !_drawing),
            ),
            IconButton(tooltip: 'Text', icon: const Icon(Icons.text_fields_rounded), onPressed: _editOverlayText),
          ],
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _preview(theme)),
          Container(
            color: const Color(0xFF0F1418),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captionCtrl,
                      style: const TextStyle(color: Colors.white),
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: _isArabic ? 'أضف تعليقاً…' : 'Add a caption…',
                        hintStyle: const TextStyle(color: Colors.white54),
                        filled: true,
                        fillColor: Colors.white10,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FloatingActionButton(
                    heroTag: 'presend-send',
                    backgroundColor: const Color(0xFF00C2A8),
                    onPressed: _busy ? null : _send,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _preview(ThemeData theme) {
    switch (widget.type) {
      case 'video':
        final controller = _videoController;
        if (controller == null || !controller.value.isInitialized) {
          return const Center(child: CircularProgressIndicator(color: Colors.white));
        }
        return GestureDetector(
          onTap: () {
            if (controller.value.isPlaying) {
              controller.pause();
            } else {
              controller.play();
            }
            setState(() {});
          },
          child: Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  VideoPlayer(controller),
                  if (!controller.value.isPlaying)
                    const Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 64),
                ],
              ),
            ),
          ),
        );
      case 'file':
        return Center(
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF161E24),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.insert_drive_file_rounded, color: Colors.white, size: 56),
                const SizedBox(height: 14),
                Text(
                  _displayName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                FutureBuilder<int>(
                  future: _fileSize,
                  builder: (context, snap) {
                    final kb = ((snap.data ?? 0) / 1024).toStringAsFixed(1);
                    return Text('$kb KB', style: const TextStyle(color: Colors.white60));
                  },
                ),
              ],
            ),
          ),
        );
      default: // image with drawing/text/rotation layers
        return Center(
          child: RepaintBoundary(
            key: _boundaryKey,
            child: RotatedBox(
              quarterTurns: _quarterTurns,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Image.file(File(_currentPath), fit: BoxFit.contain),
                  Positioned.fill(
                    child: GestureDetector(
                      onPanStart: _drawing
                          ? (details) {
                              setState(() {
                                _currentStroke = [details.localPosition];
                                _strokes.add(_currentStroke!);
                              });
                            }
                          : null,
                      onPanUpdate: _drawing
                          ? (details) {
                              setState(() => _currentStroke?.add(details.localPosition));
                            }
                          : null,
                      onPanEnd: _drawing ? (_) => _currentStroke = null : null,
                      child: CustomPaint(
                        painter: _StrokePainter(_strokes),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                  if (_overlayText.isNotEmpty)
                    Positioned(
                      bottom: 24,
                      left: 12,
                      right: 12,
                      child: Text(
                        _overlayText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
    }
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes);
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFFF6B5E)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final point in stroke.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter oldDelegate) => true;
}
