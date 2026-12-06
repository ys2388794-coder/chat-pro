import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/network/webrtc_p2p_service.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/widgets/one_time_tip.dart';
import '../../core/widgets/user_avatar.dart';
import '../../core/theme/dark_trust.dart';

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
    final me = _me;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ringing = widget.incoming && !_accepted;

    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      body: SafeArea(
        child: Stack(
          children: [
            // Remote video fills the screen for video calls.
            if (widget.video && _connected)
              Positioned.fill(child: RTCVideoView(_remoteRenderer, mirror: false)),
            Column(
              children: [
                const SizedBox(height: 24),
                UserAvatar(
                  avatar: widget.avatar,
                  radius: 44,
                  backgroundColor: DarkTrust.surface,
                  emojiSize: 40,
                ),
                const SizedBox(height: 14),
                Text(_name,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(color: DarkTrust.text, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  _error ??
                      (!_ready
                          ? (_isArabic ? 'جارٍ التحضير…' : 'Preparing…')
                          : _connected
                          ? _durationLabel
                          : ringing
                              ? (_isArabic ? 'مكالمة واردة…' : 'Incoming call…')
                              : (_isArabic ? 'جارٍ الاتصال…' : 'Calling…')),
                  style: TextStyle(
                    color: _error != null ? DarkTrust.danger : DarkTrust.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const OneTimeTip(
                  tipKey: 'tip_screen_share',
                  icon: Icons.screen_share_rounded,
                  message: 'Tip: during a call you can share your screen with the button below.',
                ),
                const Spacer(),
                if (ringing)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _callButton(
                        icon: Icons.call_end_rounded,
                        color: DarkTrust.danger,
                        label: _isArabic ? 'رفض' : 'Decline',
                        onTap: () => _finish(),
                      ),
                      _callButton(
                        icon: widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                        color: DarkTrust.accent,
                        label: _isArabic ? 'قبول' : 'Accept',
                        onTap: _accept,
                      ),
                    ],
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _callButton(
                        icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        color: _muted ? DarkTrust.accent : DarkTrust.surface,
                        label: _isArabic ? 'كتم' : 'Mute',
                        onTap: () {
                          setState(() => _muted = !_muted);
                          ref
                              .read(webRtcP2pServiceProvider)
                              .setMicrophoneEnabled(widget.peerUid, !_muted);
                        },
                      ),
                      _callButton(
                        icon: _speakerOn ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                        color: _speakerOn ? DarkTrust.accent : DarkTrust.surface,
                        label: _isArabic ? 'مكبر الصوت' : 'Speaker',
                        onTap: () async {
                          setState(() => _speakerOn = !_speakerOn);
                          await Helper.setSpeakerphoneOn(_speakerOn);
                        },
                      ),
                      if (widget.video)
                        _callButton(
                          icon: Icons.cameraswitch_rounded,
                          color: DarkTrust.surface,
                          label: _isArabic ? 'تبديل الكاميرا' : 'Flip',
                          onTap: () => ref
                              .read(webRtcP2pServiceProvider)
                              .switchCamera(widget.peerUid),
                        ),
                      if (widget.video)
                        _callButton(
                          icon: _sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
                          color: _sharing ? DarkTrust.accent : DarkTrust.surface,
                          label: _isArabic ? 'مشاركة الشاشة' : 'Share',
                          onTap: () async {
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
                          },
                        ),
                      _callButton(
                        icon: Icons.call_end_rounded,
                        color: DarkTrust.danger,
                        label: _isArabic ? 'إنهاء' : 'End',
                        onTap: () => _finish(),
                      ),
                    ],
                  ),
                const SizedBox(height: 36),
              ],
            ),
            // Local preview PiP.
            if (widget.video && !_ringingPreviewHidden)
              PositionedDirectional(
                top: 16,
                end: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 96,
                    height: 132,
                    child: RTCVideoView(_localRenderer, mirror: true),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool get _ringingPreviewHidden => widget.incoming && !_accepted;

  Widget _callButton({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Icon(icon,
                  color: color == DarkTrust.surface ? DarkTrust.text : DarkTrust.canvas,
                  size: 24),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: DarkTrust.textSecondary, fontSize: 11.5)),
      ],
    );
  }
}
