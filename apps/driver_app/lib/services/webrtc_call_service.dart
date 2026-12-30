import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'driver_api_service.dart';

/// Manages 2-way peer-to-peer VoIP voice calls via WebRTC + Firebase RTDB signaling
/// under `/calls/{orderId}` without incurring PSTN telephony fees.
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
  StreamSubscription<DatabaseEvent>? _callerIceSub;
  StreamSubscription<DatabaseEvent>? _incomingCallSub;
  StreamSubscription<DatabaseEvent>? _statusSub;

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _remoteDescriptionSet = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _disposed = false;
  bool _notifiedIncoming = false;
  String? _lastRingingSdp;
  String? _activeOrderId;

  /// Callback invoked when peer connection state changes or signaling fails gracefully.
  final void Function(String status)? onStatusChanged;

  WebRtcCallService({this.onStatusChanged});

  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;

  /// Starts an outgoing audio-only WebRTC call and publishes the SDP offer + ICE
  /// candidates to Firebase RTDB `/calls/{orderId}`. Safe no-op in headless/test runs.
  Future<void> startCall({
    required String orderId,
    required String callerRole,
  }) async {
    if (_disposed || orderId.isEmpty) return;
    _activeOrderId = orderId;
    _remoteDescriptionSet = false;
    _pendingRemoteCandidates.clear();
    unawaited(
      DriverApiService().sendCallRing(
        orderId,
        action: 'RING',
      ),
    );

    try {
      _peerConnection = await createPeerConnection(_rtcConfig);
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });

      for (final track in _localStream!.getAudioTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }

      _peerConnection!.onTrack = (RTCTrackEvent event) {
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
        }
      };

      if (Firebase.apps.isNotEmpty) {
        _callRef = FirebaseDatabase.instance.ref('calls/$orderId');
        await _callRef!.set({
          'order_id': orderId,
          'room_id': orderId,
          'caller_role': callerRole,
          'status': 'RINGING',
          'updated_at': ServerValue.timestamp,
        });

        _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
          if (_disposed || _callRef == null) return;
          _callRef!.child('caller_candidates').push().set({
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          }).catchError((_) {});
        };

        _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
          onStatusChanged?.call(state.name);
        };
        _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
          if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
            onStatusChanged?.call('CONNECTED');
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

        _listenForAnswer();
        _listenRemoteStatus();
      } else {
        onStatusChanged?.call('LOCAL_ONLY');
      }
    } catch (e) {
      debugPrint('[WebRtcCallService] fallback/unavailable: $e');
      onStatusChanged?.call('UNAVAILABLE');
    }
  }

  static bool isIncomingCallValid(
    Map<dynamic, dynamic> raw, {
    required String localRole,
  }) {
    final status = (raw['status'] ?? '').toString().toUpperCase();
    final callerRole = (raw['caller_role'] ?? '').toString().toUpperCase();
    final offer = raw['offer'];
    final hasOffer = offer is Map && (offer['sdp'] ?? '').toString().isNotEmpty;
    return status == 'RINGING' &&
        callerRole.isNotEmpty &&
        callerRole != localRole.toUpperCase() &&
        hasOffer;
  }

  /// Listens to `/calls/{orderId}` for incoming calls initiated by Customer or Store.
  void listenIncomingCalls({
    required String orderId,
    required String selfRole,
    required void Function(String callerRole) onIncomingCall,
    void Function(Map<String, dynamic> callData)? onIncomingCallData,
    VoidCallback? onCallEnded,
  }) {
    if (_disposed || orderId.isEmpty || Firebase.apps.isEmpty) return;
    try {
      _incomingCallSub?.cancel();
      _notifiedIncoming = false;
      _lastRingingSdp = null;
      final ref = FirebaseDatabase.instance.ref('calls/$orderId');
      _incomingCallSub = ref.onValue.listen((event) {
        if (_disposed) return;
        final raw = event.snapshot.value;
        if (raw is! Map) return;
        final status = (raw['status'] ?? '').toString().toUpperCase();
        final callerRole = (raw['caller_role'] ?? '').toString().toUpperCase();

        if (isIncomingCallValid(raw, localRole: selfRole)) {
          final offer = raw['offer'] as Map;
          final sdp = (offer['sdp'] ?? '').toString();
          if (!_notifiedIncoming || sdp != _lastRingingSdp) {
            _notifiedIncoming = true;
            _lastRingingSdp = sdp;
            onIncomingCallData?.call(Map<String, dynamic>.from(raw));
            onIncomingCall(callerRole);
          }
        } else if (status == 'ENDED' || status == 'REJECTED') {
          _notifiedIncoming = false;
          _lastRingingSdp = null;
          onCallEnded?.call();
        }
      });
    } catch (e) {
      debugPrint('[WebRtcCallService] listenIncomingCalls fallback: $e');
    }
  }

  /// Stops the incoming call listener without writing ENDED to RTDB.
  Future<void> stopListeningIncomingCalls() async {
    await _incomingCallSub?.cancel();
    _incomingCallSub = null;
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

  /// Answers an incoming call on `/calls/{orderId}`, publishes SDP answer & callee ICE.
  Future<void> answerCall({required String orderId}) async {
    if (_disposed || orderId.isEmpty) return;
    _activeOrderId = orderId;
    _remoteDescriptionSet = false;
    _pendingRemoteCandidates.clear();

    if (Firebase.apps.isEmpty) {
      onStatusChanged?.call('LOCAL_ONLY');
      return;
    }

    try {
      _callRef = FirebaseDatabase.instance.ref('calls/$orderId');
      final offerSnap = await _callRef!.child('offer').get();
      final offerRaw = offerSnap.value;
      if (offerRaw is! Map || offerRaw['sdp'] == null || offerRaw['type'] == null) {
        onStatusChanged?.call('UNAVAILABLE');
        return;
      }

      _peerConnection = await createPeerConnection(_rtcConfig);
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });
      for (final track in _localStream!.getAudioTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }

      _peerConnection!.onTrack = (RTCTrackEvent event) {
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
        }
      };

      _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
        if (_disposed || _callRef == null) return;
        _callRef!.child('callee_candidates').push().set({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }).catchError((_) {});
      };

      _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
        onStatusChanged?.call(state.name);
      };
      _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          onStatusChanged?.call('CONNECTED');
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          onStatusChanged?.call('FAILED');
        }
      };

      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(
          offerRaw['sdp'].toString(),
          offerRaw['type'].toString(),
        ),
      );
      _remoteDescriptionSet = true;
      await _flushPendingRemoteCandidates();

      final answer = await _peerConnection!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
      });
      await _peerConnection!.setLocalDescription(answer);
      await _callRef!.child('answer').set({
        'sdp': answer.sdp,
        'type': answer.type,
      });
      await _callRef!.update({
        'status': 'CONNECTED',
        'answered_at': ServerValue.timestamp,
      });

      try {
        await FlutterCallkitIncoming.setCallConnected(orderId);
      } catch (_) {}

      _listenForCallerIce();
      _listenRemoteStatus();
      onStatusChanged?.call('CONNECTED');
    } catch (e) {
      debugPrint('[WebRtcCallService] answerCall error: $e');
      onStatusChanged?.call('UNAVAILABLE');
    }
  }

  /// Rejects an incoming call on `/calls/{orderId}` and ends CallKit notification.
  Future<void> rejectCall({required String orderId}) async {
    if (orderId.isEmpty) return;
    unawaited(DriverApiService().sendCallRing(orderId, action: 'END'));
    try {
      await FlutterCallkitIncoming.endCall(orderId);
    } catch (_) {}
    if (Firebase.apps.isEmpty) return;
    try {
      await FirebaseDatabase.instance.ref('calls/$orderId').update({
        'status': 'REJECTED',
        'ended_at': ServerValue.timestamp,
      });
    } catch (_) {}
  }

  Future<void> _addOrQueueRemoteCandidate(RTCIceCandidate candidate) async {
    if (_disposed || _peerConnection == null) return;
    if (_remoteDescriptionSet) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (_) {}
    } else {
      _pendingRemoteCandidates.add(candidate);
    }
  }

  Future<void> _flushPendingRemoteCandidates() async {
    if (_peerConnection == null || _pendingRemoteCandidates.isEmpty) return;
    final list = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final c in list) {
      try {
        await _peerConnection!.addCandidate(c);
      } catch (_) {}
    }
  }

  void _listenForCallerIce() {
    if (_callRef == null) return;
    _callerIceSub?.cancel();
    _callerIceSub =
        _callRef!.child('caller_candidates').onChildAdded.listen((event) async {
      if (_disposed || _peerConnection == null) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['candidate'] != null) {
        await _addOrQueueRemoteCandidate(
          RTCIceCandidate(
            raw['candidate'].toString(),
            raw['sdpMid']?.toString(),
            raw['sdpMLineIndex'] is int
                ? raw['sdpMLineIndex'] as int
                : int.tryParse(raw['sdpMLineIndex']?.toString() ?? '0') ?? 0,
          ),
        );
      }
    });
  }

  void _listenForAnswer() {
    if (_callRef == null) return;
    _answerSub?.cancel();
    _answerSub = _callRef!.child('answer').onValue.listen((event) async {
      if (_disposed || _peerConnection == null) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['sdp'] != null && raw['type'] != null) {
        try {
          await _peerConnection!.setRemoteDescription(
            RTCSessionDescription(raw['sdp'].toString(), raw['type'].toString()),
          );
          _remoteDescriptionSet = true;
          await _flushPendingRemoteCandidates();
          onStatusChanged?.call('CONNECTED');
        } catch (e) {
          debugPrint('[WebRtcCallService] answer error: $e');
        }
      }
    });

    _calleeIceSub?.cancel();
    _calleeIceSub =
        _callRef!.child('callee_candidates').onChildAdded.listen((event) async {
      if (_disposed || _peerConnection == null) return;
      final raw = event.snapshot.value;
      if (raw is Map && raw['candidate'] != null) {
        await _addOrQueueRemoteCandidate(
          RTCIceCandidate(
            raw['candidate'].toString(),
            raw['sdpMid']?.toString(),
            raw['sdpMLineIndex'] is int
                ? raw['sdpMLineIndex'] as int
                : int.tryParse(raw['sdpMLineIndex']?.toString() ?? '0') ?? 0,
          ),
        );
      }
    });
  }

  /// Toggles microphone mute state on local audio tracks.
  Future<bool> toggleMute([bool? forceValue]) async {
    _isMuted = forceValue ?? !_isMuted;
    try {
      for (final track in _localStream?.getAudioTracks() ?? const []) {
        track.enabled = !_isMuted;
      }
    } catch (_) {}
    return _isMuted;
  }

  /// Toggles loudspeaker routing via WebRTC Helper.
  Future<bool> toggleSpeaker([bool? forceValue]) async {
    _isSpeakerOn = forceValue ?? !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    return _isSpeakerOn;
  }

  /// Closes RTCPeerConnection, stops audio tracks, and marks `/calls/{orderId}` ENDED.
  Future<void> endCall() async {
    if (_disposed) return;
    _disposed = true;
    final oid = _activeOrderId;
    if (oid != null && oid.isNotEmpty) {
      unawaited(DriverApiService().sendCallRing(oid, action: 'END'));
    }

    await _incomingCallSub?.cancel();
    await _answerSub?.cancel();
    await _calleeIceSub?.cancel();
    await _callerIceSub?.cancel();
    await _statusSub?.cancel();

    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}

    try {
      if (_callRef != null && Firebase.apps.isNotEmpty) {
        await _callRef!.update({
          'status': 'ENDED',
          'ended_at': ServerValue.timestamp,
        });
      }
    } catch (_) {}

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
}
