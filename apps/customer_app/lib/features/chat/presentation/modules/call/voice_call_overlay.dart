import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';

class VoiceCallOverlay extends StatefulWidget {
  final String? orderId;
  final String? peerName;
  final String? peerAvatarUrl;
  final bool isIncoming;
  final OrderCallAttempt? incomingAttempt;
  final CallSignaling? signaling;

  final bool simulateForTest;
  final WebRtcCallService Function(ValueChanged<String>)? _testFactory;

  const VoiceCallOverlay({
    super.key,
    this.orderId,
    this.peerName,
    this.peerAvatarUrl,
    this.isIncoming = false,
    this.incomingAttempt,
    this.signaling,
  }) : simulateForTest = false,
       _testFactory = null;

  @visibleForTesting
  const VoiceCallOverlay.forTest({
    super.key,
    required this.orderId,
    required this.simulateForTest,
    required WebRtcCallService Function(ValueChanged<String>) serviceFactory,
    this.isIncoming = false,
    this.incomingAttempt,
  }) : _testFactory = serviceFactory,
       signaling = null,
       peerName = null,
       peerAvatarUrl = null;

  @override
  State<VoiceCallOverlay> createState() => _VoiceCallOverlayState();
}

class _VoiceCallOverlayState extends State<VoiceCallOverlay>
    with WidgetsBindingObserver {
  final _api = CustomerApiService();
  late final WebRtcCallService _rtc;
  int _secondsElapsed = 0;
  Timer? _timer;
  String? _terminalStatus;
  bool get _simulation => kDebugMode && widget.simulateForTest;

  @override
  void initState() {
    super.initState();
    _rtc = _simulation
        ? widget._testFactory!(_onStatus)
        : WebRtcCallService(
            onStatusChanged: _onStatus,
            signaling: widget.signaling,
          );
    WidgetsBinding.instance.addObserver(this);
    _api.activeOrder.addListener(_rtc.checkScope);
    _api.privateMediaContext.addListener(_rtc.checkScope);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      unawaited(_rtc.disconnect());
      return;
    }
    final id = widget.orderId ?? '';
    unawaited(
      widget.isIncoming
          ? _rtc.answerCall(orderId: id, incoming: widget.incomingAttempt)
          : _rtc.startCall(orderId: id),
    );
  }

  void _onStatus(String status) {
    if (!mounted) return;
    if (status == 'CONNECTED' && !_rtc.ended) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _secondsElapsed++);
      });
    } else {
      _terminalStatus = status;
      _timer?.cancel();
      _timer = null;
    }
    setState(() {});
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    unawaited(_rtc.endCall());
  }

  void _dismiss() {
    _stop();
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
  }

  @override
  void didUpdateWidget(covariant VoiceCallOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.orderId != oldWidget.orderId ||
        widget.incomingAttempt?.id != oldWidget.incomingAttempt?.id) {
      unawaited(_rtc.disconnect());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_rtc.disconnect());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _api.activeOrder.removeListener(_rtc.checkScope);
    _api.privateMediaContext.removeListener(_rtc.checkScope);
    _stop();
    super.dispose();
  }

  String _formatDuration(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    if (_rtc.ended || (!_simulation && !WebRtcCallService.available)) {
      return AlertDialog(
        title: Text(widget.peerName ?? 'Panggilan suara'),
        content: Text(
          !_simulation && !WebRtcCallService.available
              ? 'Panggilan suara belum tersedia. Gunakan chat untuk menghubungi pengemudi.'
              : switch (_terminalStatus) {
                  'REJECTED' => 'Panggilan ditolak.',
                  'ENDED' => 'Panggilan berakhir.',
                  'DISCONNECTED' => 'Sambungan terputus.',
                  'TIMEOUT' => 'Waktu panggilan habis.',
                  _ => 'Panggilan gagal. Mikrofon atau koneksi tidak tersedia.',
                },
        ),
        actions: [TextButton(onPressed: _dismiss, child: const Text('Tutup'))],
      );
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _stop();
      },
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            // Translucent dark scrim with soft blur so chat bubbles remain softly visible behind call overlay matching Figma TELEPON.png
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                child: Container(color: const Color(0x8A17152B)),
              ),
            ),

            SafeArea(
              child: Column(
                children: [
                  // Top Bar
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 12.0,
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: _dismiss,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                (widget.peerName ?? '').isNotEmpty
                                    ? widget.peerName!
                                    : 'Mitra Driver RideOn',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _timer == null
                                    ? 'Menghubungkan…'
                                    : _formatDuration(_secondsElapsed),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white.withValues(alpha: 0.8),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 36),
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
                        photoUrl: widget.peerAvatarUrl,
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
                      horizontal: 24.0,
                      vertical: 32.0,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2C273E).withValues(alpha: 0.85),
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
                          // Mic / Mute Toggle
                          GestureDetector(
                            onTap: () {
                              unawaited(_rtc.toggleMute());
                              setState(() {});
                            },
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: _rtc.isMuted
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.25),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _rtc.isMuted
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                                color: _rtc.isMuted
                                    ? const Color(0xFF17152B)
                                    : Colors.white,
                                size: 24,
                              ),
                            ),
                          ),

                          // End Call Red Button
                          GestureDetector(
                            onTap: _dismiss,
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
