import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../data/toko_state.dart';
import 'toko_api_service.dart';

/// Manages 2-way VoIP voice calls from Mitra Toko to Driver via WebRTC + Firebase RTDB `/calls/{orderId}`.
class WebRtcCallService {
  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {
        'urls': [
          'turn:168.110.197.93:3478?transport=udp',
          'turn:168.110.197.93:3478?transport=tcp',
        ],
        'username': 'rideon',
        'credential': 'RideOnTurn2026Secure!',
      },
    ],
  };

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  DatabaseReference? _callRef;
  StreamSubscription<DatabaseEvent>? _answerSub;
  StreamSubscription<DatabaseEvent>? _calleeIceSub;
  StreamSubscription<DatabaseEvent>? _statusSub;

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _remoteDescriptionSet = false;
  bool _answerApplied = false;
  bool _connectedEmitted = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _disposed = false;
  String? _activeOrderId;

  final void Function(String status)? onStatusChanged;

  WebRtcCallService({this.onStatusChanged});

  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;

  /// Builds the RTDB signaling metadata payload for `/calls/{orderId}`.
  @visibleForTesting
  static Map<String, dynamic> buildCallSignalingPayload({
    required String orderId,
    required String callerId,
    required String callerName,
    String callerRole = 'STORE',
    String targetDriverId = '',
    String targetUserId = '',
  }) {
    return {
      'order_id': orderId,
      'room_id': orderId,
      'caller_id': callerId,
      'caller_role': callerRole.toUpperCase(),
      'caller_name': callerName,
      'target_driver_id': targetDriverId,
      'target_user_id': targetUserId,
      'status': 'RINGING',
    };
  }

  /// Starts an outgoing audio-only WebRTC call from Store to Driver.
  Future<void> startCall({
    required String orderId,
    String callerRole = 'STORE',
    String? callerName,
    String? targetDriverId,
    String? targetUserId,
  }) async {
    final trimmedOrderId = orderId.trim();
    if (_disposed || trimmedOrderId.isEmpty) {
      onStatusChanged?.call('UNAVAILABLE');
      return;
    }
    _activeOrderId = trimmedOrderId;
    onStatusChanged?.call('CALLING');

    if (Firebase.apps.isEmpty) {
      onStatusChanged?.call('LOCAL_ONLY');
      return;
    }

    // Trigger high-priority FCM push via backend so backgrounded/locked driver rings via CallKit.
    unawaited(
      TokoApiService()
          .sendCallRing(trimmedOrderId, action: 'RING', targetRole: 'DRIVER')
          .catchError((_) => <String, dynamic>{}),
    );

    try {
      _peerConnection = await createPeerConnection(_rtcConfig);
      try {
        _localStream = await navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': false,
        });
      } catch (e) {
        debugPrint('[TokoWebRtcCallService] mic permission/capture error: $e');
        await _cleanupPeerOnly();
        onStatusChanged?.call('MIC_PERMISSION_DENIED');
        return;
      }

      for (final track in _localStream!.getAudioTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }

      _peerConnection!.onTrack = (RTCTrackEvent event) {
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
        }
      };

      _callRef = FirebaseDatabase.instance.ref('calls/$trimmedOrderId');
      final effectiveName = (callerName ?? '').trim().isNotEmpty
          ? callerName!.trim()
          : (TokoState.storeName.value.trim().isNotEmpty
              ? TokoState.storeName.value.trim()
              : 'Mitra Toko RideOn');
      final payload = buildCallSignalingPayload(
        orderId: trimmedOrderId,
        callerId: TokoApiService().savedUserId ?? TokoState.userId ?? '',
        callerName: effectiveName,
        callerRole: callerRole,
        targetDriverId: targetDriverId ?? '',
        targetUserId: targetUserId ?? '',
      );
      payload['updated_at'] = ServerValue.timestamp;
      await _callRef!.set(payload);

      _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
        if (_disposed || _callRef == null) return;
        _callRef!.child('caller_candidates').push().set({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }).catchError((_) {});
      };

      _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
        if (_disposed) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _emitConnectedOnce();
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          onStatusChanged?.call('FAILED');
        } else if (state ==
            RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          onStatusChanged?.call('DISCONNECTED');
        }
      };

      _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
        if (_disposed) return;
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _emitConnectedOnce();
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          onStatusChanged?.call('FAILED');
        }
      };

      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
      });
      await _peerConnection!.setLocalDescription(offer);
      await _callRef!.child('offer').set({
        'sdp': offer.sdp,
        'type': offer.type,
      });

      onStatusChanged?.call('RINGING');
      _listenForAnswer();
      _listenRemoteStatus();
    } catch (e) {
      debugPrint('[TokoWebRtcCallService] startCall error: $e');
      await _cleanupPeerOnly();
      onStatusChanged?.call('UNAVAILABLE');
    }
  }

  void _emitConnectedOnce() {
    if (_connectedEmitted || _disposed) return;
    _connectedEmitted = true;
    onStatusChanged?.call('CONNECTED');
  }

  void _listenRemoteStatus() {
    if (_callRef == null) return;
    _statusSub?.cancel();
    _statusSub = _callRef!.child('status').onValue.listen((event) {
      if (_disposed) return;
      final status = (event.snapshot.value ?? '').toString().toUpperCase();
      if (status == 'ENDED' || status == 'REJECTED') {
        onStatusChanged?.call(status);
      }
    });
  }

  void _listenForAnswer() {
    if (_callRef == null) return;
    _answerSub?.cancel();
    _answerSub = _callRef!.child('answer').onValue.listen((event) async {
      if (_disposed || _peerConnection == null || _answerApplied) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['sdp'] != null && raw['type'] != null) {
        try {
          _answerApplied = true;
          await _peerConnection!.setRemoteDescription(
            RTCSessionDescription(raw['sdp'].toString(), raw['type'].toString()),
          );
          _remoteDescriptionSet = true;
          await _flushPendingCandidates();
          if (!_connectedEmitted) {
            onStatusChanged?.call('CONNECTING');
          }
        } catch (e) {
          _answerApplied = false;
          debugPrint('[TokoWebRtcCallService] setRemoteDescription error: $e');
        }
      }
    });

    _calleeIceSub?.cancel();
    _calleeIceSub =
        _callRef!.child('callee_candidates').onChildAdded.listen((event) async {
      if (_disposed || _peerConnection == null) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['candidate'] != null) {
        final candidate = RTCIceCandidate(
          raw['candidate'].toString(),
          raw['sdpMid']?.toString(),
          raw['sdpMLineIndex'] is int
              ? raw['sdpMLineIndex'] as int
              : int.tryParse(raw['sdpMLineIndex']?.toString() ?? '0') ?? 0,
        );
        if (_remoteDescriptionSet) {
          try {
            await _peerConnection!.addCandidate(candidate);
          } catch (_) {}
        } else {
          _pendingRemoteCandidates.add(candidate);
        }
      }
    });
  }

  Future<void> _flushPendingCandidates() async {
    if (_peerConnection == null || _pendingRemoteCandidates.isEmpty) return;
    final pending = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final candidate in pending) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (_) {}
    }
  }

  Future<bool> toggleMute([bool? forceValue]) async {
    _isMuted = forceValue ?? !_isMuted;
    try {
      for (final track in _localStream?.getAudioTracks() ?? const []) {
        track.enabled = !_isMuted;
      }
    } catch (_) {}
    return _isMuted;
  }

  Future<bool> toggleSpeaker([bool? forceValue]) async {
    _isSpeakerOn = forceValue ?? !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    return _isSpeakerOn;
  }

  Future<void> _cleanupPeerOnly() async {
    _pendingRemoteCandidates.clear();
    _remoteDescriptionSet = false;
    try {
      for (final track in _localStream?.getTracks() ?? const []) {
        await track.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    try {
      await _remoteStream?.dispose();
    } catch (_) {}
    try {
      await _peerConnection?.close();
    } catch (_) {}
    _localStream = null;
    _remoteStream = null;
    _peerConnection = null;
  }

  Future<void> endCall() async {
    if (_disposed) return;
    _disposed = true;
    final oid = _activeOrderId;
    if (oid != null && oid.isNotEmpty) {
      unawaited(
        TokoApiService()
            .sendCallRing(oid, action: 'END', targetRole: 'DRIVER')
            .catchError((_) => <String, dynamic>{}),
      );
    }

    await _answerSub?.cancel();
    await _calleeIceSub?.cancel();
    await _statusSub?.cancel();

    try {
      if (_callRef != null && Firebase.apps.isNotEmpty) {
        await _callRef!.update({
          'status': 'ENDED',
          'ended_at': ServerValue.timestamp,
        });
      }
    } catch (_) {}

    await _cleanupPeerOnly();
  }
}
