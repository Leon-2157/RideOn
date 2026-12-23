import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'customer_call_api.dart';

class WebRtcCallService {
  // Not a build flag. Keep off until microphone privacy is verified on devices.
  static bool get deviceVerified => false;
  static bool get available => deviceVerified && CustomerCallApi.configured;

  final Future<RTCPeerConnection> Function() _createPeer;
  final Future<MediaStream> Function() _openMic;
  final CallSignaling? _boundSignaling;
  final bool _testMode;
  final void Function(String status)? onStatusChanged;

  WebRtcCallService({this.onStatusChanged, CallSignaling? signaling})
    : _boundSignaling = signaling,
      _testMode = false,
      _createPeer = (() => createPeerConnection({'iceServers': []})),
      _openMic = (() =>
          navigator.mediaDevices.getUserMedia({'audio': true, 'video': false}));

  @visibleForTesting
  WebRtcCallService.forTest({
    required CallSignaling signaling,
    required this._createPeer,
    required this._openMic,
    this.onStatusChanged,
  }) : _boundSignaling = signaling,
       _testMode = true;

  CallSignaling? _signaling;
  OrderCallAttempt? _attempt;
  RTCPeerConnection? _peer;
  MediaStream? _stream;
  Completer<bool>? _gathering;
  Timer? _pollTimer;
  Timer? _deadline;
  Timer? _connectTimeout;
  DateTime? _expiresAt;
  bool _muted = false;
  bool _started = false;
  bool _ended = false;
  bool _reading = false;
  bool _remoteReady = false;
  bool _settingRemote = false;
  bool _peerConnected = false;
  bool _connected = false;

  bool get isMuted => _muted;
  bool get ended => _ended;

  Future<void> startCall({required String orderId}) =>
      _start(orderId, null, outgoing: true);

  Future<void> answerCall({
    required String orderId,
    OrderCallAttempt? incoming,
  }) => _start(orderId, incoming, outgoing: false);

  Future<void> _start(
    String orderId,
    OrderCallAttempt? incoming, {
    required bool outgoing,
  }) async {
    if (_started || _ended) return;
    _started = true;
    if (_testMode ? !kDebugMode : !available) {
      return _finish('UNAVAILABLE');
    }
    final signaling = _signaling =
        _boundSignaling ?? CustomerCallApi.forOrder(orderId);
    if (signaling == null ||
        signaling.identity.orderId != orderId ||
        signaling.identity.localRole != 'CUSTOMER' ||
        !signaling.isCurrent ||
        (!outgoing && incoming?.incomingFor(signaling.identity) != true)) {
      return _finish('UNAVAILABLE');
    }
    _deadline = Timer(
      const Duration(seconds: 5),
      () => unawaited(_finish('TIMEOUT')),
    );
    try {
      final attempt = outgoing
          ? await signaling.write('start')
          : await signaling.write('accept', callId: incoming!.id);
      final valid =
          attempt.matches(signaling.identity) &&
          (outgoing
              ? attempt.phase == CallPhase.preparing &&
                    attempt.callerRole == signaling.identity.localRole
              : attempt.phase == CallPhase.answering &&
                    attempt.sameAttempt(incoming!));
      if (!valid) return await _finish('UNAVAILABLE', reportEnd: false);
      if (_ended) {
        // A late start/accept acknowledgement may have committed before hangup.
        unawaited(_reportEnd(signaling, attempt));
        return;
      }
      _setAttempt(attempt);
      if (!_live()) return;
      _pollTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_poll()),
      );

      final peer = await _createPeer();
      if (_ended) return await _close(peer);
      _peer = peer;
      if (!_live()) return;
      peer.onConnectionState = _onPeerState;
      final stream = await _openMic();
      if (_ended) return await _stop(stream);
      _stream = stream;
      if (!_live()) return;
      final tracks = stream.getAudioTracks();
      if (tracks.isEmpty) return await _finish('UNAVAILABLE');
      for (final track in tracks) {
        track.enabled = !_muted;
      }
      for (final track in tracks) {
        await peer.addTrack(track, stream);
        if (!_live()) return;
      }
      if (!outgoing) {
        await peer.setRemoteDescription(
          RTCSessionDescription(attempt.sdp, 'offer'),
        );
        if (!_live()) return;
        _remoteReady = true;
      }
      final description = await _localDescription(peer, outgoing);
      if (!_live()) return;
      if (description == null) return await _finish('UNAVAILABLE');
      final update = await signaling.write(
        outgoing ? 'offer' : 'answer',
        callId: attempt.id,
        sdp: description,
      );
      if (!_live()) return;
      await _observe(update);
    } catch (_) {
      await _finish('UNAVAILABLE');
    }
  }

  Future<String?> _localDescription(
    RTCPeerConnection peer,
    bool outgoing,
  ) async {
    // QA exchanges the completed SDP once, with host ICE only (no STUN/TURN).
    final gathered = _gathering = Completer<bool>();
    peer.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !gathered.isCompleted) {
        gathered.complete(true);
      }
    };
    final description = outgoing
        ? await peer.createOffer()
        : await peer.createAnswer();
    if (!_live()) return null;
    await peer.setLocalDescription(description);
    if (!_live()) return null;
    final state = await peer.getIceGatheringState();
    if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
        !gathered.isCompleted) {
      gathered.complete(true);
    }
    if (!await gathered.future || !_live()) return null;
    return (await peer.getLocalDescription())?.sdp;
  }

  bool _live() {
    if (_ended) return false;
    if (_signaling?.isCurrent != true) {
      unawaited(_finish('DISCONNECTED', reportEnd: false));
      return false;
    }
    if (_expiresAt?.isAfter(DateTime.now()) == false) {
      unawaited(_finish('TIMEOUT'));
      return false;
    }
    return true;
  }

  void _setAttempt(OrderCallAttempt attempt) {
    if (_attempt?.phase != attempt.phase ||
        _expiresAt == null ||
        attempt.expiresAt.isBefore(_expiresAt!)) {
      _expiresAt = attempt.expiresAt;
      _deadline?.cancel();
      _deadline = Timer(
        attempt.expiresAt.difference(DateTime.now()),
        () => unawaited(_finish('TIMEOUT')),
      );
    }
    _attempt = attempt;
  }

  Future<void> _poll() async {
    if (!_live() || _reading) return;
    final current = _attempt!;
    _reading = true;
    try {
      final update = await _signaling!.read(callId: current.id);
      if (!_live()) return;
      if (update == null) {
        return await _finish('DISCONNECTED', reportEnd: false);
      }
      await _observe(update);
    } catch (_) {
      await _finish('DISCONNECTED');
    } finally {
      _reading = false;
    }
  }

  Future<void> _observe(OrderCallAttempt update) async {
    final previous = _attempt!;
    if (!previous.sameAttempt(update)) {
      return _finish('DISCONNECTED', reportEnd: false);
    }
    if (update.serverTimeMs < previous.serverTimeMs) return;
    if (update.phase.terminal) {
      return _finish(switch (update.phase) {
        CallPhase.rejected => 'REJECTED',
        CallPhase.expired => 'TIMEOUT',
        _ => 'ENDED',
      }, reportEnd: false);
    }
    if (!update.fresh) return _finish('TIMEOUT', reportEnd: false);
    // A GET can finish after a newer POST. A lower phase cannot roll it back.
    if (update.phase.index < previous.phase.index) {
      return;
    }
    _setAttempt(update);
    if (update.phase != CallPhase.answered) return;
    if (!_connected) {
      _connectTimeout ??= Timer(
        const Duration(seconds: 15),
        () => unawaited(_finish('TIMEOUT')),
      );
    }
    if (!_remoteReady &&
        !_settingRemote &&
        update.callerRole == update.identity.localRole) {
      _settingRemote = true;
      try {
        await _peer!.setRemoteDescription(
          RTCSessionDescription(update.sdp, 'answer'),
        );
        if (!_live()) return;
        _remoteReady = true;
      } finally {
        _settingRemote = false;
      }
    }
    _maybeConnected();
  }

  void _onPeerState(RTCPeerConnectionState state) {
    if (!_live()) return;
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _peerConnected = true;
        _maybeConnected();
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        unawaited(_finish('DISCONNECTED'));
      default:
        _peerConnected = false;
        if (_connected) unawaited(_finish('DISCONNECTED'));
    }
  }

  void _maybeConnected() {
    if (!_connected &&
        _peerConnected &&
        _remoteReady &&
        _attempt?.phase == CallPhase.answered &&
        _live()) {
      _connected = true;
      _connectTimeout?.cancel();
      onStatusChanged?.call('CONNECTED');
    }
  }

  Future<bool> toggleMute([bool? forceValue]) async {
    if (!_live()) return _muted;
    _muted = forceValue ?? !_muted;
    try {
      for (final track
          in _stream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
        track.enabled = !_muted;
      }
    } catch (_) {
      await _finish('UNAVAILABLE');
    }
    return _muted;
  }

  /// Recheck a synchronous account/order notification even with an HTTP read in flight.
  void checkScope() {
    if (_signaling != null) _live();
  }

  Future<void> disconnect() => _finish('DISCONNECTED');
  Future<void> endCall() => _finish(null);

  Future<void> _finish(String? status, {bool reportEnd = true}) async {
    if (_ended) return;
    _ended = true;
    _pollTimer?.cancel();
    _deadline?.cancel();
    _connectTimeout?.cancel();
    final gathering = _gathering;
    if (gathering != null && !gathering.isCompleted) gathering.complete(false);
    final stream = _stream;
    final peer = _peer;
    _stream = null;
    _peer = null;
    // Start shutting down the tracks and peer before reporting anything to REST.
    final local = [
      if (stream != null) _stop(stream),
      if (peer != null) _close(peer),
    ];
    final signaling = _signaling;
    final attempt = _attempt;
    if (reportEnd && signaling != null && attempt != null) {
      unawaited(_reportEnd(signaling, attempt));
    }
    if (status != null) onStatusChanged?.call(status);
    await Future.wait(local);
  }

  static Future<void> _reportEnd(
    CallSignaling signaling,
    OrderCallAttempt attempt,
  ) async {
    try {
      if (signaling.isCurrent) {
        await signaling.write('end', callId: attempt.id);
      }
    } catch (_) {
      // A stale/terminal call is never substituted for the original attempt.
    }
  }

  static Future<void> _stop(MediaStream stream) async {
    try {
      final tracks = stream.getTracks();
      for (final track in tracks) {
        try {
          track.enabled = false;
        } catch (_) {}
      }
      await Future.wait(tracks.map((track) => _release(track.stop)));
    } catch (_) {
      // Dispose even if the plugin can no longer enumerate the tracks.
    } finally {
      await _release(stream.dispose);
    }
  }

  static Future<void> _close(RTCPeerConnection peer) async {
    await _release(peer.close);
    await _release(peer.dispose);
  }

  static Future<void> _release(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (_) {}
  }
}
