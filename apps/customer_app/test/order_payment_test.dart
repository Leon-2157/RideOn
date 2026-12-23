import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/order_payment_panel.dart';
import 'package:rideon/features/flexride/presentation/modules/dialogs/flexride_qris_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'payment_qa_fixture.dart';

void main() {
  final api = CustomerApiService();
  const qa = String.fromEnvironment('APP_ENV') == 'qa';
  const id = 'order-qa';
  const nextID = 'order-next';
  final bill = <String, dynamic>{
    'id': id,
    'customer_id': 'A',
    'order_code': 'QA-1',
    'order_version': 3,
    'service_type': 'RIDE_MOTOR',
    'payment_method': 'QRIS',
    'payment_status': 'PENDING',
    'status': 'CREATED',
    'total_customer_pay': 10000,
  };

  final nextBill = <String, dynamic>{
    'id': nextID,
    'customer_id': 'A',
    'order_code': 'QA-2',
    'order_version': 1,
    'service_type': 'FLEX_FOOD',
    'payment_method': 'QRIS',
    'payment_status': 'PENDING',
    'status': 'CREATED',
    'total_customer_pay': 19000,
  };

  http.Response reply(Object data, [int status = 200]) =>
      http.Response(jsonEncode(data), status);

  late Future<http.Response> Function(http.Request) payment;
  late int posts;
  setUp(() async {
    posts = 0;
    bill['service_type'] = 'RIDE_MOTOR';
    payment = (_) async => reply(qaPayment(bill));
    SharedPreferences.setMockInitialValues({});
    api.resetForTest(
      client: MockClient((req) async {
        switch (req.url.path) {
          case '/v1/health':
            return reply(qaFinanceHealth);
          case '/v1/auth/login':
            final owner = jsonDecode(req.body)['identifier'];
            return reply({
              'token': 'mock-$owner',
              'user': {'id': owner, 'phone_verified': true},
            });
          case '/v1/orders/$id':
            return reply({'order': bill});
          case '/v1/orders/$nextID':
            return reply({'order': nextBill});
          case '/v1/orders/$id/payment':
          case '/v1/orders/$nextID/payment':
            if (req.method == 'POST') posts++;
            return payment(req);
          default:
            return reply({}, 404);
        }
      }),
    );
    await api.login('A', 'mock');
  });
  tearDown(api.resetForTest);

  Future<PaymentCheck> check({bool prepare = false}) => api.checkOrderPayment(
    id,
    'RIDE_MOTOR',
    prepareFor: prepare ? CustomerOrder.fromJson(bill) : null,
    current: () => true,
  );

  test('server expiry hides amount and never replaces an attempt', () async {
    payment = (_) async =>
        reply(qaPayment(bill, serverTime: '2026-12-18T12:16:00Z'));
    final expired = await check(prepare: true);
    expect(expired.status, 'EXPIRED');
    expect(expired.reference, isNull);
    expect(expired.payable, isNull);
    expect(posts, 0);
  }, skip: !qa);

  test('an old or unavailable response never offers a replacement', () async {
    expect((await check()).status, 'PENDING');
    payment = (_) async => reply(qaPayment(bill, reference: 'old-reference'));
    await expectLater(check(), throwsA(isA<CustomerApiException>()));
    payment = (_) async => reply(qaPaymentSummary('NOT_AVAILABLE'));
    await expectLater(
      check(prepare: true),
      throwsA(isA<CustomerApiException>()),
    );
    expect(posts, 0);
  }, skip: !qa);

  test(
    'switching account invalidates a payment response already in flight',
    () async {
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      payment = (_) {
        started.complete();
        return pending.future;
      };
      final inFlight = check(prepare: true);
      final rejected = expectLater(
        inFlight,
        throwsA(isA<CustomerApiException>()),
      );
      await started.future;
      await api.logout();
      await api.login('B', 'mock');
      pending.complete(reply(qaPaymentSummary('NOT_AVAILABLE')));
      await rejected;
      expect(posts, 0);
    },
    skip: !qa,
  );

  testWidgets('U08 Ride dialog distinguishes expiry and a failed recheck', (
    t,
  ) async {
    payment = (_) async =>
        reply(qaPayment(bill, serverTime: '2026-12-18T12:16:00Z'));
    CustomerOrder? returned;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  returned = await showFlexRideQrisPaymentDialog(
                    context,
                    bill: CustomerOrder.fromJson(bill),
                    service: 'RIDE_MOTOR',
                    prepare: true,
                  ),
              child: const Text('Buka pembayaran'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Buka pembayaran'));
    await t.pumpAndSettle();
    expect(find.text('Percobaan pembayaran kedaluwarsa.'), findsOneWidget);
    expect(find.textContaining('Total simulasi:'), findsNothing);
    payment = (_) async => reply({}, 503);
    await t.tap(find.byKey(const ValueKey('btn_check_qris_status')));
    await t.pumpAndSettle();
    expect(
      find.text('Gagal memverifikasi pembayaran. Jangan bayar lagi.'),
      findsOneWidget,
    );
    await t.tap(find.text('Tutup'));
    await t.pumpAndSettle();
    expect(returned, isNull);
    expect(posts, 0);
  }, skip: !qa);

  testWidgets(
    'U10 Food hides the previous reference immediately after manual expiry check',
    (t) async {
      bill['service_type'] = 'FLEX_FOOD';
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentPanel(
              bill: CustomerOrder.fromJson(bill),
              service: 'FLEX_FOOD',
              prepare: true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('QA-ref-1'), findsOneWidget);
      payment = (_) async => reply(qaPayment(bill, status: 'EXPIRED'));
      await t.tap(find.byKey(const ValueKey('btn_check_qris_status')));
      await t.pumpAndSettle();
      expect(find.text('Percobaan pembayaran kedaluwarsa.'), findsOneWidget);
      expect(find.textContaining('QA-ref-1'), findsNothing);
      expect(find.textContaining('Transfer'), findsNothing);
      expect(find.text('Siapkan simulasi'), findsNothing);
      expect(posts, 0);
    },
    skip: !qa,
  );

  testWidgets(
    'U13 a delayed PAID response cannot continue another Food order',
    (t) async {
      bill['service_type'] = 'FLEX_FOOD';
      final pending = Completer<http.Response>();
      var started = false;
      payment = (request) {
        if (request.url.path == '/v1/orders/$nextID/payment') {
          return Future.value(reply(qaPayment(nextBill, reference: 'QA-next')));
        }
        started = true;
        return pending.future;
      };
      var continued = 0;
      final selected = ValueNotifier<Map<String, dynamic>>(bill);
      addTearDown(selected.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: selected,
              builder: (_, data, _) {
                final order = CustomerOrder.fromJson(data);
                return OrderPaymentPanel(
                  key: ValueKey((
                    order.id,
                    order.orderVersion,
                    order.totalCustomerPay,
                    order.paymentStatus,
                    order.status,
                  )),
                  bill: order,
                  service: 'FLEX_FOOD',
                  onContinue: (_) => continued++,
                );
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(started, isTrue);
      selected.value = nextBill;
      await t.pumpAndSettle();
      expect(find.textContaining('QA-next'), findsOneWidget);
      pending.complete(reply(qaPayment(bill, status: 'PAID')));
      await t.pumpAndSettle();
      expect(find.textContaining('QA-next'), findsOneWidget);
      expect(find.textContaining('QA-ref-1'), findsNothing);
      expect(find.text('Lanjutkan pesanan'), findsNothing);
      expect(continued, 0);
      expect(posts, 0);
    },
    skip: !qa,
  );
}
