import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:rideon/features/chat/presentation/modules/call/customer_call_foreground_host.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';

import 'call_test_fakes.dart';

CustomerOrder _order(
  String service, {
  String id = 'qa',
  String status = 'DRIVER_ASSIGNED',
}) => CustomerOrder(
  id: id,
  serviceType: service,
  status: status,
  customerId: 'customer-qa',
  driverId: 'driver-qa',
  driverName: 'Mitra QA',
);

FakeCallSignaling _signaling(CustomerOrder order) => FakeCallSignaling(
  identity: (
    orderId: order.id,
    customerId: order.customerId,
    driverId: order.driverId,
    localRole: 'CUSTOMER',
  ),
)..callerRole = 'DRIVER';

Widget _app(
  ValueNotifier<CustomerOrder?> orders,
  CallSignaling? Function(CustomerOrder) binding,
) {
  final navigator = GlobalKey<NavigatorState>();
  return MaterialApp(
    navigatorKey: navigator,
    builder: (_, child) => CustomerCallForegroundHost.forTest(
      navigatorKey: navigator,
      activeOrder: orders,
      signalingForOrder: binding,
      child: child!,
    ),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Tab Aktivitas')),
            ),
          ),
          child: const Text('Aktivitas'),
        ),
      ),
    ),
  );
}

void main() {
  for (final service in ['FLEX_FOOD', 'RIDE_MOTOR', 'FLEX_SEND']) {
    testWidgets(
      '$service ring appears over another foreground route and rejects by ID',
      (tester) async {
        final order = _order(service);
        final orders = ValueNotifier<CustomerOrder?>(order);
        final signaling = _signaling(order);
        await tester.pumpWidget(_app(orders, (_) => signaling));
        await tester.tap(find.text('Aktivitas'));
        await tester.pumpAndSettle();
        expect(find.text('Tab Aktivitas'), findsOneWidget);
        signaling.phase = CallPhase.ringing;
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(
          find.text('Mitra QA memanggil melalui aplikasi.'),
          findsOneWidget,
        );
        expect(signaling.commands, isEmpty);
        await tester.tap(find.text('Tolak'));
        await tester.pumpAndSettle();
        expect(signaling.commands.single.action, 'reject');
        expect(signaling.commands.single.id, testCallId);
        expect(find.text('Panggilan suara masuk'), findsNothing);
        expect(find.text('Tab Aktivitas'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        orders.dispose();
      },
    );
  }

  testWidgets(
    'Order replacement discards an in-flight ring; completion clears the new prompt',
    (tester) async {
      final first = _order('FLEX_FOOD');
      final second = _order('FLEX_SEND', id: 'other-order');
      final orders = ValueNotifier<CustomerOrder?>(first);
      final old = _signaling(first)..phase = CallPhase.ringing;
      final lateRead = old.readHold = Completer<OrderCallAttempt?>();
      final current = _signaling(second)
        ..phase = CallPhase.ringing
        ..id = replacementCallId;
      await tester.pumpWidget(
        _app(orders, (order) => order.id == first.id ? old : current),
      );
      expect(old.reads, 1);
      orders.value = second;
      await tester.pumpAndSettle();
      lateRead.complete(old.snapshot());
      await tester.pumpAndSettle();
      expect(find.text('Panggilan suara masuk'), findsOneWidget);
      orders.value = _order('FLEX_SEND', id: second.id, status: 'COMPLETED');
      await tester.pumpAndSettle();
      expect(find.text('Panggilan suara masuk'), findsNothing);
      expect(old.commands, isEmpty);
      expect(current.commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
      orders.dispose();
    },
  );

  testWidgets(
    'Expired rings are ignored and an accepted ring keeps its exact scope',
    (tester) async {
      final order = _order('FLEX_SEND');
      final orders = ValueNotifier<CustomerOrder?>(order);
      final signaling = _signaling(order)..phase = CallPhase.ringing;
      final firstRead = signaling.readHold = Completer<OrderCallAttempt?>();
      await tester.pumpWidget(_app(orders, (_) => signaling));
      firstRead.complete(
        signaling.snapshot(
          receivedAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Panggilan suara masuk'), findsNothing);
      signaling.readHold = null;
      signaling.id = replacementCallId;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terima'));
      await tester.pumpAndSettle();
      final overlay = tester.widget<VoiceCallOverlay>(
        find.byType(VoiceCallOverlay),
      );
      expect(overlay.incomingAttempt?.id, replacementCallId);
      expect(overlay.signaling, same(signaling));
      expect(overlay.orderId, order.id);
      expect(signaling.commands, isEmpty); // The real overlay is still gated.
      await tester.pumpWidget(const SizedBox());
      orders.dispose();
    },
  );

  testWidgets('Inactive host clears its prompt and stops polling', (
    tester,
  ) async {
    final order = _order('FLEX_SEND');
    final orders = ValueNotifier<CustomerOrder?>(order);
    final signaling = _signaling(order)..phase = CallPhase.ringing;
    await tester.pumpWidget(_app(orders, (_) => signaling));
    await tester.pumpAndSettle();
    expect(find.text('Panggilan suara masuk'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final reads = signaling.reads;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Panggilan suara masuk'), findsNothing);
    expect(signaling.reads, reads);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    orders.dispose();
  });
}
