import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'customer_api_service.dart';

/// Manages peer-to-peer VoIP voice calls via WebRTC + Firebase RTDB `/calls/{orderId}`.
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
  DatabaseReference? _callRef;
  StreamSubscription<DatabaseEvent>? _answerSub;
  StreamSubscription<DatabaseEvent>? _iceSub;
  StreamSubscription<DatabaseEvent>? _statusSub;

  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _disposed = false;
  String? _activeOrderId;
  final void Function(String status)? onStatusChanged;

  WebRtcCallService({this.onStatusChanged});

  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;

  @visibleForTesting
  static bool isIncomingCallValid(
    Map<String, dynamic> data, {
    required String localRole,
  }) {
    final status = (data['status'] ?? '').toString().toUpperCase();
    final callerRole = (data['caller_role'] ?? '').toString().toUpperCase();
    final hasOffer =
        data['offer'] is Map && (data['offer']['sdp'] ?? '').toString().isNotEmpty;
    return status == 'RINGING' &&
        callerRole.isNotEmpty &&
        callerRole != localRole.toUpperCase() &&
        hasOffer;
  }

  static StreamSubscription<DatabaseEvent>? listenIncomingCalls({
    required String orderId,
    required String localRole,
    required void Function(Map<String, dynamic> callData) onIncomingCall,
  }) {
    if (orderId.isEmpty || Firebase.apps.isEmpty) return null;
    try {
      String? lastRingingSdp;
      return FirebaseDatabase.instance.ref('calls/$orderId').onValue.listen((event) {
        final raw = event.snapshot.value;
        if (raw is! Map) return;
        final data = Map<String, dynamic>.from(raw);
        if (!isIncomingCallValid(data, localRole: localRole)) return;
        final sdp = (data['offer']['sdp'] ?? '').toString();
        if (sdp == lastRingingSdp) return;
        lastRingingSdp = sdp;
        onIncomingCall(data);
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> _initAudioPeerConnection(String iceNodeName) async {
    _peerConnection = await createPeerConnection(_rtcConfig);
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': false,
    });
    for (final track in _localStream!.getAudioTracks()) {
      await _peerConnection!.addTrack(track, _localStream!);
    }
    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (_disposed || _callRef == null) return;
      _callRef!.child(iceNodeName).push().set({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }).catchError((_) {});
    };
    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      onStatusChanged?.call(state.name);
    };
  }

  void _listenRemoteIceCandidates(String childName) {
    if (_callRef == null) return;
    _iceSub?.cancel();
    _iceSub = _callRef!.child(childName).onChildAdded.listen((event) async {
      if (_disposed || _peerConnection == null) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['candidate'] != null) {
        try {
          await _peerConnection!.addCandidate(
            RTCIceCandidate(
              raw['candidate'].toString(),
              raw['sdpMid']?.toString(),
              raw['sdpMLineIndex'] is int
                  ? raw['sdpMLineIndex'] as int
                  : int.tryParse(raw['sdpMLineIndex']?.toString() ?? '0') ?? 0,
            ),
          );
        } catch (_) {}
      }
    });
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

  Future<void> startCall({
    required String orderId,
    String callerRole = 'CUSTOMER',
  }) async {
    if (_disposed || orderId.isEmpty) return;
    _activeOrderId = orderId;
    unawaited(CustomerApiService().sendCallRing(orderId, action: 'RING'));
    try {
      if (Firebase.apps.isNotEmpty) {
        _callRef = FirebaseDatabase.instance.ref('calls/$orderId');
        await _callRef!.set({
          'caller_role': callerRole,
          'status': 'RINGING',
          'updated_at': ServerValue.timestamp,
        });

        await _initAudioPeerConnection('caller_candidates');
        final offer = await _peerConnection!.createOffer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': false,
        });
        await _peerConnection!.setLocalDescription(offer);
        await _callRef!.child('offer').set({
          'sdp': offer.sdp,
          'type': offer.type,
        });

        _answerSub?.cancel();
        _answerSub = _callRef!.child('answer').onValue.listen((event) async {
          if (_disposed || _peerConnection == null) return;
          final raw = event.snapshot.value;
          if (raw is Map && raw['sdp'] != null && raw['type'] != null) {
            try {
              await _peerConnection!.setRemoteDescription(
                RTCSessionDescription(raw['sdp'].toString(), raw['type'].toString()),
              );
              onStatusChanged?.call('CONNECTED');
            } catch (_) {}
          }
        });
        _listenRemoteIceCandidates('callee_candidates');
        _listenRemoteStatus();
      } else {
        onStatusChanged?.call('LOCAL_ONLY');
      }
    } catch (e) {
      debugPrint('[WebRtcCallService] fallback/unavailable: $e');
      onStatusChanged?.call('UNAVAILABLE');
    }
  }

  Future<void> answerCall({required String orderId}) async {
    if (_disposed || orderId.isEmpty) return;
    _activeOrderId = orderId;
    unawaited(CustomerApiService().sendCallRing(orderId, action: 'RING'));
    try {
      if (Firebase.apps.isEmpty) {
        onStatusChanged?.call('LOCAL_ONLY');
        return;
      }
      _callRef = FirebaseDatabase.instance.ref('calls/$orderId');
      final offerSnap = await _callRef!.child('offer').get();
      final rawOffer = offerSnap.value;
      if (rawOffer is! Map || rawOffer['sdp'] == null || rawOffer['type'] == null) {
        onStatusChanged?.call('UNAVAILABLE');
        return;
      }

      await _initAudioPeerConnection('callee_candidates');
      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(rawOffer['sdp'].toString(), rawOffer['type'].toString()),
      );
      final answer = await _peerConnection!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
      });
      await _peerConnection!.setLocalDescription(answer);
      await _callRef!.update({
        'status': 'CONNECTED',
        'answered_at': ServerValue.timestamp,
        'answer': {
          'sdp': answer.sdp,
          'type': answer.type,
        },
      });
      _listenRemoteIceCandidates('caller_candidates');
      _listenRemoteStatus();
      onStatusChanged?.call('CONNECTED');
    } catch (e) {
      debugPrint('[WebRtcCallService] answerCall error: $e');
      onStatusChanged?.call('UNAVAILABLE');
    }
  }

  static Future<void> rejectCall(String orderId) async {
    if (orderId.isEmpty || Firebase.apps.isEmpty) return;
    try {
      await FirebaseDatabase.instance.ref('calls/$orderId').update({
        'status': 'REJECTED',
        'ended_at': ServerValue.timestamp,
      });
    } catch (_) {}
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

  Future<void> endCall() async {
    if (_disposed) return;
    _disposed = true;
    final oid = _activeOrderId;
    if (oid != null && oid.isNotEmpty) {
      unawaited(CustomerApiService().sendCallRing(oid, action: 'END'));
    }
    await _answerSub?.cancel();
    await _iceSub?.cancel();
    await _statusSub?.cancel();
    try {
      if (_callRef != null && Firebase.apps.isNotEmpty) {
        await _callRef!.update({
          'status': 'ENDED',
          'ended_at': ServerValue.timestamp,
        });
      }
    } catch (_) {}
    try {
      for (final track in _localStream?.getTracks() ?? const []) {
        await track.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    try {
      await _peerConnection?.close();
    } catch (_) {}
    _localStream = null;
    _peerConnection = null;
  }
}

