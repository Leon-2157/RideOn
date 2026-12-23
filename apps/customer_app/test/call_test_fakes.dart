import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';

const testCallId = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const replacementCallId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

class FakeCallTrack extends Fake implements MediaStreamTrack {
  @override
  bool enabled = true;
  int stops = 0;

  @override
  Future<void> stop() async => stops++;
}

class FakeCallMic extends Fake implements MediaStream {
  final tracks = [FakeCallTrack(), FakeCallTrack()];
  int disposals = 0;

  @override
  List<MediaStreamTrack> getAudioTracks() => tracks;
  @override
  List<MediaStreamTrack> getTracks() => tracks;
  @override
  Future<void> dispose() async => disposals++;
}

class _Sender extends Fake implements RTCRtpSender {}

class FakeCallPeer extends Fake implements RTCPeerConnection {
  final enabledAtAttach = <bool>[];
  final remoteDescriptions = <String?>[];
  int closes = 0;
  int disposals = 0;
  RTCSessionDescription? local;

  @override
  Function(RTCPeerConnectionState)? onConnectionState;
  @override
  Function(RTCIceGatheringState)? onIceGatheringState;

  @override
  Future<RTCRtpSender> addTrack(
    MediaStreamTrack track, [
    MediaStream? stream,
  ]) async {
    enabledAtAttach.add(track.enabled);
    return _Sender();
  }

  @override
  Future<RTCSessionDescription> createOffer([
    Map<String, dynamic>? constraints,
  ]) async => RTCSessionDescription('fake-offer', 'offer');
  @override
  Future<RTCSessionDescription> createAnswer([
    Map<String, dynamic>? constraints,
  ]) async => RTCSessionDescription('fake-answer', 'answer');
  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {
    local = description;
  }

  @override
  Future<RTCSessionDescription?> getLocalDescription() async => local;
  @override
  Future<RTCIceGatheringState?> getIceGatheringState() async =>
      RTCIceGatheringState.RTCIceGatheringStateComplete;
  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    remoteDescriptions.add(description.sdp);
  }

  @override
  Future<void> close() async => closes++;
  @override
  Future<void> dispose() async => disposals++;
}

class FakeCallSignaling implements CallSignaling {
  FakeCallSignaling({
    this.identity = const (
      orderId: 'qa',
      customerId: 'customer-qa',
      driverId: 'driver-qa',
      localRole: 'CUSTOMER',
    ),
  }) : callerRole = identity.localRole;

  @override
  final CallIdentity identity;
  @override
  bool isCurrent = true;
  String callerRole;
  String id = testCallId;
  CallPhase phase = CallPhase.preparing;
  int remainingMs = 30000;
  int reads = 0;
  final commands = <({String action, String? id, String? sdp})>[];
  List<String> get actions =>
      commands.map((command) => command.action).toList();
  final writingOffer = Completer<void>();
  Completer<void>? offerHold;
  final endHold = Completer<void>();
  Completer<OrderCallAttempt?>? readHold;

  OrderCallAttempt snapshot({DateTime? receivedAt}) {
    final type = switch (phase) {
      CallPhase.answering when callerRole != identity.localRole => 'offer',
      CallPhase.answered when callerRole == identity.localRole => 'answer',
      _ => null,
    };
    return OrderCallAttempt.fromJson(
      {
        'call_id': id,
        'order_id': identity.orderId,
        'customer_id': identity.customerId ?? 'customer-qa',
        'driver_id': identity.driverId,
        'caller_role': callerRole,
        'status': phase.name.toUpperCase(),
        'created_at_ms': 1000,
        'server_time_ms': 2000,
        'expires_at_ms': 2000 + remainingMs,
        if (type != null) 'description': {'type': type, 'sdp': 'remote-$type'},
      },
      expected: identity,
      receivedAt: receivedAt ?? DateTime.now(),
    );
  }

  @override
  Future<OrderCallAttempt?> read({String? callId}) async {
    reads++;
    if (readHold != null) return readHold!.future;
    return snapshot();
  }

  @override
  Future<OrderCallAttempt> write(
    String action, {
    String? callId,
    String? sdp,
  }) async {
    commands.add((action: action, id: callId, sdp: sdp));
    if (action != 'start' && callId != id) throw StateError('stale attempt');
    phase = switch (action) {
      'start' => CallPhase.preparing,
      'offer' => CallPhase.ringing,
      'accept' => CallPhase.answering,
      'answer' => CallPhase.answered,
      'reject' => CallPhase.rejected,
      'end' => CallPhase.ended,
      _ => throw StateError('unexpected command'),
    };
    final response = snapshot();
    if (action == 'offer') {
      writingOffer.complete();
      if (offerHold != null) await offerHold!.future;
    }
    if (action == 'end') await endHold.future;
    return response;
  }
}

class CallFixture {
  final signaling = FakeCallSignaling();
  final mic = FakeCallMic();
  final peer = FakeCallPeer();
  final requestingMic = Completer<void>();
  final permission = Completer<MediaStream>();
  final events = <String>[];
  late WebRtcCallService service;

  WebRtcCallService create([void Function(String)? notify]) =>
      service = WebRtcCallService.forTest(
        signaling: signaling,
        createPeer: () async => peer,
        openMic: () {
          requestingMic.complete();
          return permission.future;
        },
        onStatusChanged: (status) {
          events.add(status);
          notify?.call(status);
        },
      );

  void expectStopped() {
    expect(mic.tracks.every((t) => !t.enabled && t.stops == 1), isTrue);
    expect(peer.closes, 1);
  }
}
