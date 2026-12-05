import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/widgets/one_time_tip.dart';
import 'call_state_view.dart';

/// Real voice/video call screen: WebRTC media signaled over Supabase
/// `call_signals`, with mute, speaker, camera flip and screen sharing.
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({
    super.key,
    required this.peerUid,
    this.title,
    this.avatar,
    required this.video,
    this.incoming = false,
  });

  final String peerUid;
  final String? title;
  final String? avatar;
  final bool video;
  final bool incoming;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  StreamSubscription<P2pEvent>? _eventSub;
  Timer? _timer;

  LocalAccount? _me;
  bool _ready = false;
  bool _connected = false;
  bool _accepted = false;
  bool _muted = false;
  bool _speakerOn = false;
  bool _sharing = false;
  bool _ended = false;
  bool _finishing = false;
  int _seconds = 0;
  String? _error;

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';
  String get _name => widget.title ?? widget.peerUid;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    final me = await ref.read(appDatabaseProvider).accountsDao.getActiveAccount();
    _me = me;
    if (me == null) return;

    final p2p = ref.read(webRtcP2pServiceProvider);
    _eventSub = p2p.events.listen((event) {
      if (event.peerUid != widget.peerUid) return;
      if (event is P2pScreenStreamEvent) {
        _remoteRenderer.srcObject = event.stream;
        if (mounted && !_connected) {
          setState(() => _connected = true);
          _startTimer();
        }
      } else if (event is P2pConnectionEvent && !event.connected && _connected) {
        _finish(endedByPeer: true);
      }
    });

    if (mounted) setState(() => _ready = true);
    if (!widget.incoming) {
      await _startOutgoing();
    }
  }

  Future<void> _startOutgoing() async {
    final me = _me;
    if (me == null) return;
    try {
      final stream = await ref
          .read(webRtcP2pServiceProvider)
          .startMediaCall(me.uid, widget.peerUid, video: widget.video);
      _localRenderer.srcObject = stream;
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  Future<void> _accept() async {
    final me = _me;
    if (me == null) return;
    try {
      final stream = await ref
          .read(webRtcP2pServiceProvider)
          .answerMediaCall(me.uid, widget.peerUid, video: widget.video);
      _localRenderer.srcObject = stream;
      if (mounted) setState(() => _accepted = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorMessage(e, isArabic: _isArabic));
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  String get _durationLabel {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _finish({bool endedByPeer = false}) async {
    if (_finishing) return;
    _finishing = true;
    final me = _me;
    final wasConnected = _connected;
    _timer?.cancel();
    if (me != null && _connected) {
      try {
        final supabase = ref.read(supabaseServiceProvider);
        await supabase.ensureInitialized();
        await supabase.client.from('calls').insert({
          'caller_id': widget.incoming ? widget.peerUid : me.uid,
          'callee_id': widget.incoming ? me.uid : widget.peerUid,
          'kind': widget.video ? 'video' : 'voice',
          'direction': widget.incoming ? 'incoming' : 'outgoing',
          'status': 'completed',
          'duration_sec': _seconds,
        });
      } catch (_) {}
    }
    if (me != null) {
      try {
        await ref.read(webRtcP2pServiceProvider).endMediaCall(me.uid, widget.peerUid);
      } catch (_) {}
    }
    if (!mounted) return;
    if (wasConnected) {
      // Show the ended state with the final duration, then leave.
      setState(() => _ended = true);
      await Future<void>.delayed(const Duration(milliseconds: 1600));
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_eventSub?.cancel() ?? Future.value());
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    unawaited(_localRenderer.dispose());
    unawaited(_remoteRenderer.dispose());
    super.dispose();
  }

  CallPhase get _phase {
    if (_ended) return CallPhase.ended;
    if (_error != null) return CallPhase.error;
    if (_connected) return CallPhase.active;
    if (widget.incoming && !_accepted) return CallPhase.incoming;
    return CallPhase.calling;
  }

  String _statusFor(CallPhase phase) {
    final ar = _isArabic;
    return switch (phase) {
      CallPhase.error => _error ?? '',
      CallPhase.ended =>
        '${ar ? 'انتهت المكالمة' : 'Call ended'}${_seconds > 0 ? ' · $_durationLabel' : ''}',
      CallPhase.active => _durationLabel,
      CallPhase.incoming =>
        widget.video
            ? (ar ? 'مكالمة فيديو واردة' : 'Incoming video call')
            : (ar ? 'مكالمة واردة' : 'Incoming call'),
      CallPhase.calling =>
        !_ready ? (ar ? 'جارٍ التحضير' : 'Preparing') : (ar ? 'جارٍ الاتصال' : 'Calling'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ar = _isArabic;
    final phase = _phase;
    final controls = <CallControl>[
      if (phase == CallPhase.incoming) ...[
        CallControl(
          icon: Icons.call_end_rounded,
          label: ar ? 'رفض' : 'Decline',
          tone: CallControlTone.danger,
          onTap: () => _finish(),
        ),
        CallControl(
          icon: widget.video ? Icons.videocam_rounded : Icons.call_rounded,
          label: ar ? 'قبول' : 'Accept',
          tone: CallControlTone.accept,
          onTap: _accept,
        ),
      ] else if (phase == CallPhase.ended) ...const <CallControl>[]
      else ...[
        CallControl(
          icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
          label: ar ? 'كتم' : 'Mute',
          selected: _muted,
          onTap: () {
            setState(() => _muted = !_muted);
            ref.read(webRtcP2pServiceProvider).setMicrophoneEnabled(widget.peerUid, !_muted);
          },
        ),
        CallControl(
          icon: _speakerOn ? Icons.volume_up_rounded : Icons.volume_down_rounded,
          label: ar ? 'مكبر الصوت' : 'Speaker',
          selected: _speakerOn,
          onTap: () async {
            setState(() => _speakerOn = !_speakerOn);
            await Helper.setSpeakerphoneOn(_speakerOn);
          },
        ),
        if (widget.video)
          CallControl(
            icon: Icons.cameraswitch_rounded,
            label: ar ? 'تبديل الكاميرا' : 'Flip',
            onTap: () => ref.read(webRtcP2pServiceProvider).switchCamera(widget.peerUid),
          ),
        if (widget.video)
          CallControl(
            icon: _sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
            label: ar ? 'مشاركة الشاشة' : 'Share',
            selected: _sharing,
            onTap: _toggleShare,
          ),
        CallControl(
          icon: Icons.call_end_rounded,
          label: ar ? 'إنهاء' : 'End',
          tone: CallControlTone.danger,
          onTap: () => _finish(),
        ),
      ],
    ];
    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      body: CallStateView(
        phase: phase,
        name: _name,
        avatar: widget.avatar,
        video: widget.video,
        statusText: _statusFor(phase),
        controls: controls,
        background: widget.video && _connected && !_ended
            ? RTCVideoView(_remoteRenderer, mirror: false)
            : null,
        pip: widget.video && !_ringingPreviewHidden && !_ended
            ? RTCVideoView(_localRenderer, mirror: true)
            : null,
        tip: const OneTimeTip(
          tipKey: 'tip_screen_share',
          icon: Icons.screen_share_rounded,
          message: 'Tip: during a call you can share your screen with the button below.',
        ),
      ),
    );
  }

  Future<void> _toggleShare() async {
    final me = _me;
    if (me == null) return;
    final p2p = ref.read(webRtcP2pServiceProvider);
    try {
      if (_sharing) {
        await p2p.stopScreenShare(me.uid, widget.peerUid);
      } else {
        await p2p.startScreenShare(me.uid, widget.peerUid);
      }
      if (mounted) setState(() => _sharing = !_sharing);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(e, isArabic: _isArabic)),
        ));
      }
    }
  }

  bool get _ringingPreviewHidden => widget.incoming && !_accepted;
}
