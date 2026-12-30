import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';

class VoiceCallOverlay extends StatefulWidget {
  final String? orderId;
  final String? peerName;
  final String? peerAvatarUrl;
  final bool isIncoming;
  final WebRtcCallService? existingService;
  final int initialSeconds;
  final bool existingConnected;

  const VoiceCallOverlay({
    super.key,
    this.orderId,
    this.peerName,
    this.peerAvatarUrl,
    this.isIncoming = false,
    this.existingService,
    this.initialSeconds = 0,
    this.existingConnected = false,
  });

  static Future<void> showIncomingCallDialog(
    BuildContext context, {
    required String orderId,
    String callerLabel = 'Driver Anda',
    String? callerAvatarUrl,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Panggilan Suara Masuk'),
        content: Text('$callerLabel memanggil melalui aplikasi.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              WebRtcCallService.rejectCall(orderId);
            },
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              showGeneralDialog(
                context: context,
                barrierDismissible: true,
                barrierLabel: 'VoiceCall',
                barrierColor: Colors.black.withValues(alpha: 0.35),
                pageBuilder: (_, _, _) => VoiceCallOverlay(
                  orderId: orderId,
                  peerName: callerLabel,
                  peerAvatarUrl: callerAvatarUrl,
                  isIncoming: true,
                ),
              );
            },
            child: const Text('Terima'),
          ),
        ],
      ),
    );
  }

  @override
  State<VoiceCallOverlay> createState() => _VoiceCallOverlayState();
}

class _VoiceCallOverlayState extends State<VoiceCallOverlay> {
  bool _isConnected = false;
  int _secondsElapsed = 0;
  Timer? _timer;
  Timer? _connectTimer;
  bool _isMuted = false;
  bool _isSpeaker = false;
  WebRtcCallService? _rtc;
  bool _handedOffToMiniBar = false;
  String? _rtcStatus;

  @override
  void initState() {
    super.initState();
    _secondsElapsed = widget.initialSeconds;
    if (widget.existingService != null) {
      _rtc = widget.existingService;
      _isConnected = widget.existingConnected;
      _isMuted = _rtc!.isMuted;
      _isSpeaker = _rtc!.isSpeakerOn;
      if (_isConnected) {
        _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _secondsElapsed++);
        });
      }
      return;
    }
    final oid = widget.orderId ?? '';
    if (oid.isNotEmpty) {
      _rtc = WebRtcCallService(
        onStatusChanged: (status) {
          if (!mounted) return;
          setState(() {
            _rtcStatus = status;
            if (status == 'CONNECTED') {
              if (!_isConnected) {
                _secondsElapsed = 0;
              }
              _isConnected = true;
              _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
                if (mounted) setState(() => _secondsElapsed++);
              });
            }
          });
          if (status == 'ENDED' || status == 'REJECTED') {
            _timer?.cancel();
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          }
        },
      );
      if (widget.isIncoming) {
        _rtc!.answerCall(orderId: oid);
      } else {
        _rtc!.startCall(orderId: oid);
      }
    }

    if (CustomerApiService.enableLocalFallback && oid.isEmpty) {
      _connectTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && !_isConnected) {
          setState(() {
            _isConnected = true;
            _secondsElapsed = 0;
          });
          _timer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
            if (mounted) {
              setState(() {
                _secondsElapsed++;
              });
            }
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _connectTimer?.cancel();
    _timer?.cancel();
    if (!_handedOffToMiniBar) {
      _rtc?.endCall();
    }
    super.dispose();
  }

  void _minimizeToMiniBar() {
    final svc = _rtc;
    if (svc == null) {
      Navigator.of(context).pop();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final nav = Navigator.of(context);
    final bool isConnectedNow = _isConnected;
    int secs = _secondsElapsed;
    Timer? miniTimer;
    late OverlayEntry entry;

    void closeOverlay({required bool endCall}) {
      miniTimer?.cancel();
      if (endCall) {
        unawaited(svc.endCall());
      }
      if (entry.mounted) entry.remove();
    }

    final displayName = (widget.peerName ?? '').isNotEmpty
        ? widget.peerName!
        : 'Mitra Driver RideOn';

    entry = OverlayEntry(
      builder: (overlayCtx) => StatefulBuilder(
        builder: (ctx, setMiniState) {
          if (isConnectedNow) {
            miniTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
              if (entry.mounted) {
                setMiniState(() => secs++);
              }
            });
          }
          return Positioned(
            top: MediaQuery.of(ctx).padding.top + 8,
            left: 16,
            right: 16,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () {
                  closeOverlay(endCall: false);
                  showGeneralDialog(
                    context: nav.context,
                    barrierDismissible: true,
                    barrierLabel: 'VoiceCall',
                    barrierColor: Colors.black.withValues(alpha: 0.35),
                    pageBuilder: (_, _, _) => VoiceCallOverlay(
                      orderId: widget.orderId,
                      peerName: widget.peerName,
                      peerAvatarUrl: widget.peerAvatarUrl,
                      isIncoming: widget.isIncoming,
                      existingService: svc,
                      initialSeconds: secs,
                      existingConnected: isConnectedNow,
                    ),
                  );
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00A859),
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.call_rounded,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isConnectedNow
                              ? '$displayName • ${_formatDuration(secs)}'
                              : '$displayName • Menghubungi...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => closeOverlay(endCall: true),
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: Color(0xFFE53935),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.call_end_rounded,
                              color: Colors.white, size: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    _handedOffToMiniBar = true;
    overlay.insert(entry);
    nav.pop();
  }

  String _formatDuration(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _minimizeToMiniBar();
      },
      child: Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // Translucent dark scrim with soft blur so chat bubbles remain softly visible behind call overlay matching Figma TELEPON.png
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
              child: Container(
                color: const Color(0x8A17152B),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Top Bar (tanpa tombol back di sudut atas saat panggilan berlangsung)
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16.0, vertical: 12.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              (widget.peerName ?? '').isNotEmpty
                                  ? widget.peerName!
                                  : (CustomerApiService.enableLocalFallback
                                      ? 'Fikri haykal (Driver)'
                                      : 'Mitra Driver RideOn'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isConnected
                                  ? _formatDuration(_secondsElapsed)
                                  : (_rtcStatus == 'LOCAL_ONLY' ||
                                          _rtcStatus == 'UNAVAILABLE')
                                      ? 'Panggilan suara tidak tersedia'
                                      : 'Berdering...',
                              style: GoogleFonts.roboto(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(flex: 2),

                // Center Circular Driver Avatar
                Center(
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: UserAvatar(
                      photoUrl: (widget.peerAvatarUrl ?? '').isNotEmpty
                          ? widget.peerAvatarUrl
                          : (CustomerApiService.enableLocalFallback
                              ? AppAssets.driverPikriHq
                              : null),
                      name: (widget.peerName ?? '').isNotEmpty
                          ? widget.peerName!
                          : 'Driver',
                      size: 154,
                      borderColor: Colors.white,
                      borderWidth: 3.5,
                    ),
                  ),
                ),

                const Spacer(flex: 3),

                // Bottom Floating Pill Dock
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24.0, vertical: 32.0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 28, vertical: 14),
                    decoration: BoxDecoration(
                      color:
                          const Color(0xFF2C273E).withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(36),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 20,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        // Speaker Toggle
                        GestureDetector(
                          onTap: () {
                            setState(() => _isSpeaker = !_isSpeaker);
                            _rtc?.toggleSpeaker();
                          },
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: _isSpeaker
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.25),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _isSpeaker
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_down_rounded,
                              color: _isSpeaker
                                  ? const Color(0xFF17152B)
                                  : Colors.white,
                              size: 24,
                            ),
                          ),
                        ),

                        // Mic / Mute Toggle
                        GestureDetector(
                          onTap: () {
                            setState(() => _isMuted = !_isMuted);
                            _rtc?.toggleMute();
                          },
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: _isMuted
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.25),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _isMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              color: _isMuted
                                  ? const Color(0xFF17152B)
                                  : Colors.white,
                              size: 24,
                            ),
                          ),
                        ),

                        // End Call Red Button
                        GestureDetector(
                          onTap: () {
                            _rtc?.endCall();
                            Navigator.of(context).pop();
                          },
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: const BoxDecoration(
                              color: Color(0xFFEB5757),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x66EB5757),
                                  blurRadius: 12,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.call_end_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}
