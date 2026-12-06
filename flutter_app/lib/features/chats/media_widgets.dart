import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';
import '../../core/theme/dark_trust.dart';

/// Press-to-record Voice Note button using `record`.
class VoiceRecordButton extends StatefulWidget {
  const VoiceRecordButton({super.key, required this.onRecorded});

  final void Function(File audioFile, int durationMs) onRecorded;

  @override
  State<VoiceRecordButton> createState() => _VoiceRecordButtonState();
}

class _VoiceRecordButtonState extends State<VoiceRecordButton> {
  final _recorder = AudioRecorder();
  bool _recording = false;
  DateTime? _startedAt;

  @override
  void dispose() {
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      final path = await _recorder.stop();
      final duration = _startedAt != null ? DateTime.now().difference(_startedAt!).inMilliseconds : 1000;
      setState(() => _recording = false);
      if (path != null) {
        widget.onRecorded(File(path), duration);
      }
    } else {
      if (!await _recorder.hasPermission()) return;
      final dir = await getTemporaryDirectory();
      final outPath = p.join(dir.path, 'voice_${const Uuid().v4()}.m4a');
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000), path: outPath);
      _startedAt = DateTime.now();
      setState(() => _recording = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _recording ? 'Stop & Send Voice Note' : 'Record Voice Note',
      icon: Icon(
        _recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
        color: _recording ? DarkTrust.danger : null,
      ),
      onPressed: _toggleRecord,
    );
  }
}

/// Inline `just_audio` voice note bubble player.
class VoiceNotePlayerBubble extends StatefulWidget {
  const VoiceNotePlayerBubble({
    super.key,
    required this.filePath,
    required this.foregroundColor,
  });

  final String filePath;
  final Color foregroundColor;

  @override
  State<VoiceNotePlayerBubble> createState() => _VoiceNotePlayerBubbleState();
}

class _VoiceNotePlayerBubbleState extends State<VoiceNotePlayerBubble> {
  final _player = AudioPlayer();
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _total = const Duration(seconds: 1);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (!File(widget.filePath).existsSync()) return;
    final dur = await _player.setFilePath(widget.filePath);
    if (dur != null && mounted) setState(() => _total = dur);

    _player.positionStream.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _player.playerStateStream.listen((st) {
      if (mounted) {
        setState(() => _playing = st.playing);
        if (st.processingState == ProcessingState.completed) {
          _player.seek(Duration.zero);
          _player.pause();
        }
      }
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _total.inMilliseconds > 0
        ? (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return SizedBox(
      width: 190,
      child: Row(
        children: [
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: widget.foregroundColor),
            onPressed: () => _playing ? _player.pause() : _player.play(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LinearProgressIndicator(
              value: progress,
              color: widget.foregroundColor,
              backgroundColor: widget.foregroundColor.withValues(alpha: 0.25),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${_total.inSeconds}s',
            style: TextStyle(fontSize: 11, color: widget.foregroundColor),
          ),
        ],
      ),
    );
  }
}

/// Circular Video Note Camera Recorder Dialog (Telegram-style round video messages).
class CircularVideoNoteRecorderDialog extends StatefulWidget {
  const CircularVideoNoteRecorderDialog({super.key});

  static Future<File?> show(BuildContext context) {
    return showDialog<File>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const CircularVideoNoteRecorderDialog(),
    );
  }

  @override
  State<CircularVideoNoteRecorderDialog> createState() => _CircularVideoNoteRecorderDialogState();
}

class _CircularVideoNoteRecorderDialogState extends State<CircularVideoNoteRecorderDialog> {
  CameraController? _camCtrl;
  bool _recording = false;

  @override
  void initState() {
    super.initState();
    _setupCamera();
  }

  Future<void> _setupCamera() async {
    final cams = await availableCameras();
    if (cams.isEmpty) return;
    final front = cams.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull ?? cams.first;
    final ctrl = CameraController(front, ResolutionPreset.medium, enableAudio: true);
    await ctrl.initialize();
    if (mounted) setState(() => _camCtrl = ctrl);
  }

  @override
  void dispose() {
    _camCtrl?.dispose();
    super.dispose();
  }

  Future<void> _toggleRecord() async {
    if (_camCtrl == null || !_camCtrl!.value.isInitialized) return;
    if (_recording) {
      final xfile = await _camCtrl!.stopVideoRecording();
      if (mounted) Navigator.of(context).pop(File(xfile.path));
    } else {
      await _camCtrl!.startVideoRecording();
      setState(() => _recording = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Circular Video Note'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: SizedBox(
              width: 220,
              height: 220,
              child: _camCtrl != null && _camCtrl!.value.isInitialized
                  ? CameraPreview(_camCtrl!)
                  : const Center(child: CircularProgressIndicator()),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _recording ? DarkTrust.danger : null,
            ),
            onPressed: _toggleRecord,
            icon: Icon(_recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded),
            label: Text(_recording ? 'Stop & Send' : 'Start Recording'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Circular Video Note inline player.
class CircularVideoNotePlayer extends StatefulWidget {
  const CircularVideoNotePlayer({super.key, required this.filePath});

  final String filePath;

  @override
  State<CircularVideoNotePlayer> createState() => _CircularVideoNotePlayerState();
}

class _CircularVideoNotePlayerState extends State<CircularVideoNotePlayer> {
  VideoPlayerController? _vc;

  @override
  void initState() {
    super.initState();
    if (File(widget.filePath).existsSync()) {
      _vc = VideoPlayerController.file(File(widget.filePath))
        ..initialize().then((_) {
          if (mounted) setState(() {});
        });
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        if (_vc == null) return;
        _vc!.value.isPlaying ? _vc!.pause() : _vc!.play();
        setState(() {});
      },
      child: ClipOval(
        child: Container(
          width: 170,
          height: 170,
          color: Colors.black87,
          child: _vc != null && _vc!.value.isInitialized
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(_vc!),
                    if (!_vc!.value.isPlaying)
                      const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 44),
                  ],
                )
              : const Center(child: Icon(Icons.videocam_rounded, color: Colors.white54, size: 36)),
        ),
      ),
    );
  }
}

/// Interactive Live Location bubble opening coordinates in OpenStreetMap / Google Maps.
class LiveLocationBubble extends StatelessWidget {
  const LiveLocationBubble({
    super.key,
    required this.lat,
    required this.lng,
    required this.label,
    required this.foregroundColor,
  });

  final double lat;
  final double lng;
  final String label;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final uri = Uri.parse('https://www.openstreetmap.org/?mlat=$lat&mlon=$lng#map=16/$lat/$lng');
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on_rounded, color: foregroundColor, size: 24),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Live Location', style: TextStyle(color: foregroundColor, fontWeight: FontWeight.w700)),
                Text(
                  '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)} · Tap to view',
                  style: TextStyle(color: foregroundColor.withValues(alpha: 0.85), fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
