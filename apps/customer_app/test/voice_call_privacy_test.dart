import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';

import 'call_test_fakes.dart';

void main() {
  test(
    'Live incoming and outgoing remain gated before REST or media',
    () async {
      final signaling = FakeCallSignaling()
        ..phase = CallPhase.ringing
        ..callerRole = 'DRIVER';
      for (final incoming in [false, true]) {
        final events = <String>[];
        final rtc = WebRtcCallService(
          onStatusChanged: events.add,
          signaling: signaling,
        );
        if (incoming) {
          await rtc.answerCall(orderId: 'qa', incoming: signaling.snapshot());
        } else {
          await rtc.startCall(orderId: 'qa');
        }
        expect(events, ['UNAVAILABLE']);
        expect(rtc.ended, isTrue);
      }
      expect(WebRtcCallService.deviceVerified, isFalse);
      expect(signaling.commands, isEmpty);
      expect(signaling.reads, 0);
    },
  );

  test(
    'Mute survives delayed permission and hangup does not await REST',
    () async {
      final f = CallFixture();
      final offer = f.signaling.offerHold = Completer<void>();
      final start = f.create().startCall(orderId: 'qa');
      await f.requestingMic.future;
      await f.service.toggleMute();
      f.permission.complete(f.mic);
      await f.signaling.writingOffer.future.timeout(const Duration(seconds: 2));
      expect(f.peer.enabledAtAttach, [false, false]);
      await f.service.toggleMute();
      expect(f.mic.tracks.every((t) => t.enabled), isTrue);
      final stop = f.service.endCall();
      f.expectStopped();
      expect(f.signaling.endHold.isCompleted, isFalse);
      await Future.wait([stop, f.service.endCall()])
          .timeout(const Duration(seconds: 2));
      expect(f.mic.disposals, 1);
      expect(f.peer.disposals, 1);
      offer.complete();
      await start;
      f.peer.onConnectionState!(
        RTCPeerConnectionState.RTCPeerConnectionStateConnected,
      );
      expect(f.events, isEmpty);
      expect(f.signaling.actions, ['start', 'offer', 'end']);
      expect(f.signaling.commands.last.id, testCallId);
      f.expectStopped();
      f.signaling.endHold.complete();
    },
  );

  test('Denied mic closes peer before the end acknowledgement', () async {
    final f = CallFixture();
    final start = f.create().startCall(orderId: 'qa');
    await f.requestingMic.future;
    f.permission.completeError(StateError('denied'));
    await start;
    expect(f.events, ['UNAVAILABLE']);
    expect(f.peer.closes, 1);
    expect(f.peer.enabledAtAttach, isEmpty);
    expect(f.signaling.actions, ['start', 'end']);
    expect(f.signaling.endHold.isCompleted, isFalse);
    f.signaling.endHold.complete();
  });

  testWidgets(
    'Remote rejection stops audio while offer acknowledgement is held',
    (tester) async {
      final f = CallFixture();
      final offer = f.signaling.offerHold = Completer<void>();
      f.permission.complete(f.mic);
      await tester.pumpWidget(
        MaterialApp(
          home: VoiceCallOverlay.forTest(
            orderId: 'qa',
            simulateForTest: true,
            serviceFactory: f.create,
          ),
        ),
      );
      expect(f.signaling.writingOffer.isCompleted, isTrue);
      f.signaling.phase = CallPhase.rejected;
      await tester.pump(const Duration(seconds: 1));
      f.expectStopped();
      expect(find.text('Panggilan ditolak.'), findsOneWidget);
      offer.complete();
      await tester.pumpWidget(const SizedBox());
      expect(f.signaling.actions, ['start', 'offer']);
      expect(f.events, ['REJECTED']);
    },
  );

  test(
    'Peer returned after hangup is closed without requesting a mic',
    () async {
      final f = CallFixture();
      final creating = Completer<void>();
      final pending = Completer<RTCPeerConnection>();
      var requested = false;
      final rtc = WebRtcCallService.forTest(
        signaling: f.signaling,
        createPeer: () {
          creating.complete();
          return pending.future;
        },
        openMic: () async {
          requested = true;
          return f.mic;
        },
        onStatusChanged: f.events.add,
      );
      final start = rtc.startCall(orderId: 'qa');
      await creating.future;
      await rtc.endCall();
      pending.complete(f.peer);
      await start;
      expect(requested, isFalse);
      expect(f.peer.disposals, 1);
      expect(f.peer.closes, 1);
      expect(f.events, isEmpty);
      f.signaling.endHold.complete();
    },
  );

  testWidgets('Live overlay shows no controls, timer or simulated ringing', (
    tester,
  ) async {
    for (final id in [null, 'qa']) {
      await tester.pumpWidget(
        MaterialApp(
          home: VoiceCallOverlay(key: ValueKey(id), orderId: id),
        ),
      );
      await tester.pump(const Duration(seconds: 4));
      expect(
        find.textContaining('Panggilan suara belum tersedia'),
        findsOneWidget,
      );
      expect(find.textContaining('Berdering'), findsNothing);
      expect(find.textContaining('Panggilan uji'), findsNothing);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
    }
  });

  for (final exit in ['back', 'hangup', 'dispose']) {
    testWidgets('$exit stops audio immediately even with a pending REST end', (
      tester,
    ) async {
      final f = CallFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => VoiceCallOverlay.forTest(
                  orderId: 'qa',
                  simulateForTest: true,
                  serviceFactory: f.create,
                ),
              ),
              child: const Text('Buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      expect(find.text('Menghubungkan…'), findsOneWidget);
      expect(find.textContaining('Panggilan uji'), findsNothing);
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pump();
      expect(f.service.isMuted, isTrue);
      expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);
      if (exit != 'dispose') {
        f.permission.complete(f.mic);
        await tester.pump();
        expect(f.peer.enabledAtAttach, [false, false]);
        await tester.tap(find.byIcon(Icons.mic_off_rounded));
        await tester.pump();
        expect(f.mic.tracks.first.enabled, isTrue);
      }
      if (exit == 'back') {
        await tester.binding.handlePopRoute();
      } else if (exit == 'hangup') {
        await tester.tap(find.byIcon(Icons.call_end_rounded));
      } else {
        await tester.pumpWidget(const SizedBox());
        expect(f.peer.closes, 1);
        f.permission.complete(f.mic);
        await tester.pump();
        expect(f.peer.enabledAtAttach, isEmpty);
      }
      f.expectStopped();
      expect(f.signaling.actions.where((action) => action == 'end'), ['end']);
      expect(f.signaling.endHold.isCompleted, isFalse);
      await tester.pumpAndSettle();
      f.expectStopped();
      expect(f.mic.disposals, 1);
      expect(f.events, isEmpty);
      f.signaling.endHold.complete();
    });
  }

  testWidgets('An accepted incoming call stops late mic after remote end', (
    tester,
  ) async {
    final f = CallFixture();
    final incoming = f.signaling
      ..callerRole = 'DRIVER'
      ..phase = CallPhase.ringing;
    final start = f.create().answerCall(
      orderId: 'qa',
      incoming: incoming.snapshot(),
    );
    await tester.pump();
    expect(f.requestingMic.isCompleted, isTrue);
    expect(f.signaling.actions, ['accept']);
    f.signaling.phase = CallPhase.ended;
    await tester.pump(const Duration(seconds: 1));
    expect(f.events, ['ENDED']);
    expect(f.peer.closes, 1);
    f.permission.complete(f.mic);
    await tester.pump();
    await start;
    f.expectStopped();
    expect(f.peer.enabledAtAttach, isEmpty);
    expect(f.signaling.actions, ['accept']);
  });

  testWidgets(
    'SDP alone never starts the timer; peer disconnect beats a held poll',
    (tester) async {
      final f = CallFixture();
      f.permission.complete(f.mic);
      await tester.pumpWidget(
        MaterialApp(
          home: VoiceCallOverlay.forTest(
            orderId: 'qa',
            simulateForTest: true,
            serviceFactory: f.create,
          ),
        ),
      );
      f.signaling.phase = CallPhase.answered;
      await tester.pump(const Duration(seconds: 2));
      expect(f.peer.remoteDescriptions, ['remote-answer']);
      expect(f.events, isEmpty);
      expect(find.textContaining('Menghubungkan'), findsOneWidget);
      f.peer.onConnectionState!(
        RTCPeerConnectionState.RTCPeerConnectionStateConnected,
      );
      final heldPoll = f.signaling.readHold = Completer<OrderCallAttempt?>();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('00:01'), findsOneWidget);
      f.peer.onConnectionState!(
        RTCPeerConnectionState.RTCPeerConnectionStateDisconnected,
      );
      f.expectStopped();
      expect(f.signaling.actions, ['start', 'offer', 'end']);
      expect(f.signaling.endHold.isCompleted, isFalse);
      heldPoll.complete(f.signaling.snapshot());
      f.signaling.endHold.complete();
      await tester.pump();
      expect(f.events, ['CONNECTED', 'DISCONNECTED']);
      expect(find.text('Sambungan terputus.'), findsOneWidget);
      expect(find.textContaining('00:01'), findsNothing);
    },
  );

  testWidgets(
    'A replacement attempt cannot deliver SDP or receive a stale end',
    (tester) async {
      final f = CallFixture();
      f.permission.complete(f.mic);
      final start = f.create().startCall(orderId: 'qa');
      await tester.pump();
      await start;
      f.signaling.id = replacementCallId;
      f.signaling.phase = CallPhase.answered;
      await tester.pump(const Duration(seconds: 1));
      f.expectStopped();
      expect(f.events, ['DISCONNECTED']);
      expect(f.peer.remoteDescriptions, isEmpty);
      expect(f.signaling.actions, ['start', 'offer']);
    },
  );

  testWidgets('Local deadline wins over held signaling and late microphone', (
    tester,
  ) async {
    final f = CallFixture();
    f.signaling.remainingMs = 2000;
    f.signaling.readHold = Completer<OrderCallAttempt?>();
    final start = f.create().startCall(orderId: 'qa');
    await tester.pump();
    expect(f.requestingMic.isCompleted, isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(f.events, ['TIMEOUT']);
    expect(f.peer.closes, 1);
    f.permission.complete(f.mic);
    f.signaling.readHold!.complete(null);
    f.signaling.endHold.complete();
    await tester.pump();
    await start;
    f.expectStopped();
    expect(f.peer.enabledAtAttach, isEmpty);
  });
}
