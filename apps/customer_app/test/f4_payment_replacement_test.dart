import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/widgets/order_payment_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'payment_qa_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group(
    'QA payment simulation and replacement',
    _paymentReplacement,
    skip: !CustomerEnvironment.qa,
  );
}

void _paymentReplacement() {
  final api = CustomerApiService();
  final blocked = throwsA(isA<CustomerApiException>());
  const path = '/v1/orders/qa-order';
  late Map<String, dynamic> bill;
  late String status;
  late bool finance;
  late MockClient server;
  final calls = <String>[];
  final posts = <Map<String, dynamic>>[];
  late Future<http.Response> Function(String) replace;

  http.Response reply(Object value, [int code = 200]) =>
      http.Response(jsonEncode(value), code);
  http.Response commit(String method) {
    bill.addAll({
      'order_version': 4,
      'payment_method': method,
      'payment_status': method == 'CASH' ? 'UNPAID' : 'PENDING',
      'status': method == 'CASH' ? 'SEARCHING_DRIVER' : 'CREATED',
    });
    status = 'NOT_AVAILABLE';
    return reply({
      'order_id': bill['id'],
      'order_version': 4,
      'payment_method': method,
      'status': bill['status'],
    });
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    posts.clear();
    finance = true;
    status = 'EXPIRED';
    bill = {
      'id': 'qa-order',
      'order_code': 'QA-1',
      'order_version': 3,
      'customer_id': 'owner',
      'service_type': 'RIDE_MOTOR',
      'status': 'CREATED',
      'payment_status': 'PENDING',
      'payment_method': 'QRIS',
      'total_customer_pay': 10000,
    };
    replace = (method) async => commit(method);
    server = MockClient((req) async {
      if (req.url.path == '/v1/health') {
        return reply({...qaFinanceHealth, 'finance_qa': finance});
      }
      calls.add('${req.method} ${req.url.path}');
      switch (calls.last) {
        case 'POST /v1/auth/login':
          return reply({
            'token': 'mock',
            'user': {'id': 'owner'},
          });
        case 'GET /v1/orders':
          return reply({
            'orders': [bill],
          });
        case 'GET $path':
          return reply({'order': bill});
        case 'GET $path/payment':
          if (status == 'NOT_AVAILABLE') return reply(qaPaymentSummary(status));
          if (status == 'SUMMARY') return reply(qaPaymentSummary('EXPIRED'));
          return reply(qaPayment(bill, status: status, attemptId: 73));
        case 'POST $path/payment-replacement':
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          posts.add(body);
          return replace(body['payment_method']);
        case 'POST $path/payment':
          return reply(qaPayment(bill, attemptId: 74, reference: 'QA-new'));
        default:
          return reply({}, 404);
      }
    });
    api.resetForTest(client: server);
    await api.login('owner', 'mock');
    calls.clear();
  });
  tearDown(api.resetForTest);

  Future<PaymentCheck> check() async {
    if (api.activeOrder.value == null) await api.recoverActiveOrder();
    return api.checkOrderPayment(
      'qa-order',
      bill['service_type'],
      current: () => true,
    );
  }

  Future<CustomerOrder> change(PaymentCheck expired, String method) =>
      api.replaceOrderPayment(expired, method, current: () => true);
  Future<void> panel(
    WidgetTester t, {
    ValueChanged<CustomerOrder>? onContinue,
  }) async {
    // Initialize the order session in the widget test's clock zone.
    await api.recoverActiveOrder();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrderPaymentPanel(
            bill: CustomerOrder.fromJson(bill),
            service: bill['service_type'],
            prepare: true,
            onContinue: onContinue,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'F4 Food expired QRIS: one replacement, re-read, explicit new simulation only',
    (t) async {
      bill['service_type'] = 'FLEX_FOOD';
      await panel(t);
      expect(find.text('Ganti ke tunai'), findsNothing);
      expect(find.textContaining('Referensi tagihan:'), findsNothing);
      expect(
        find.text('Tagihan ini tidak dapat dibayar. Jangan transfer dana.'),
        findsOneWidget,
      );
      final button = find.widgetWithText(TextButton, 'Ganti QRIS kedaluwarsa');
      final tap = t.widget<TextButton>(button).onPressed!;
      tap();
      tap();
      await t.pumpAndSettle();
      expect(posts.single, {
        'order_version': 3,
        'base_amount': 10000,
        'attempt_id': 73,
        'payment_method': 'QRIS',
      });
      expect(
        calls[calls.indexOf('POST $path/payment-replacement') + 1],
        'GET $path',
      );
      expect(calls, isNot(contains('POST $path/payment')));
      expect(api.activeOrder.value?.orderVersion, 4);
      await t.tap(find.text('Siapkan tagihan'));
      await t.pumpAndSettle();
      expect(find.text('Referensi tagihan: QA-new'), findsOneWidget);
      expect(calls.where((c) => c == 'POST $path/payment'), hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'F4 Ride cash replacement continues tracking only from the re-read unpaid order',
    (t) async {
      CustomerOrder? continued;
      await panel(t, onContinue: (order) => continued = order);
      await t.tap(find.text('Ganti ke tunai'));
      await t.pumpAndSettle();
      expect(posts.single, {
        'order_version': 3,
        'base_amount': 10000,
        'attempt_id': 73,
        'payment_method': 'CASH',
      });
      expect(continued, isNull);
      expect(find.text('Pembayaran tercatat.'), findsNothing);
      await t.tap(find.text('Lanjutkan pesanan'));
      await t.pumpAndSettle();
      expect(continued?.id, 'qa-order');
      expect(continued?.paymentMethod, 'CASH');
      expect(continued?.paymentStatus, 'UNPAID');
      expect(continued?.status, 'SEARCHING_DRIVER');
      expect(calls.where((c) => c.startsWith('POST')), [
        'POST $path/payment-replacement',
      ]);
      await t.pumpWidget(const SizedBox());
      api.resetForTest(client: server);
      await api.restoreSession();
      expect((await api.recoverActiveOrder())?.paymentMethod, 'CASH');
    },
  );

  testWidgets(
    'F4 RECEIVED and premature PAID are not settlement and never permit replacement',
    (t) async {
      status = 'RECEIVED';
      await panel(t, onContinue: (_) => fail('must not advance'));
      expect(find.textContaining('belum dikonfirmasi lunas'), findsOneWidget);
      for (final state in ['RECEIVED', 'PENDING']) {
        status = 'PAID';
        bill['payment_status'] = state;
        await t.tap(find.text('Cek status pembayaran'));
        await t.pumpAndSettle();
        expect(find.textContaining('Pembayaran tercatat'), findsNothing);
        expect(find.text('Lanjutkan pesanan'), findsNothing);
        expect(find.text('Ganti QRIS kedaluwarsa'), findsNothing);
      }
      bill.addAll({
        'order_version': 4,
        'payment_status': 'PAID',
        'status': 'SEARCHING_DRIVER',
      });
      await t.tap(find.text('Cek status pembayaran'));
      await t.pumpAndSettle();
      expect(find.text('Pembayaran tercatat.'), findsOneWidget);
      expect(find.text('Lanjutkan pesanan'), findsOneWidget);
      expect(posts, isEmpty);
    },
  );

  testWidgets(
    'F4 finance disabled keeps status readable but blocks prepare and replacement',
    (t) async {
      finance = false;
      await panel(t);
      expect(find.text('Ganti QRIS kedaluwarsa'), findsNothing);
      status = 'NOT_AVAILABLE';
      bill['order_version'] = 4;
      await t.tap(find.text('Cek status pembayaran'));
      await t.pumpAndSettle();
      expect(find.textContaining('Pembayaran belum tersedia'), findsOneWidget);
      expect(find.text('Siapkan tagihan'), findsNothing);
      expect(calls.where((c) => c.startsWith('POST')), isEmpty);
    },
  );

  test('F4 a summary or late receipt cannot authorize replacement, nor can Food switch to cash', () async {
    bill['service_type'] = 'FLEX_FOOD';
    status = 'SUMMARY';
    final summary = await check();
    expect(summary.expiredAttemptId, isNull);
    await expectLater(change(summary, 'QRIS'), blocked);
    status = 'EXPIRED';
    final expired = await check();
    await expectLater(change(expired, 'CASH'), blocked);
    status = 'RECEIVED';
    await expectLater(change(expired, 'QRIS'), blocked);
    expect(posts, isEmpty);
  });

  for (final (field, value) in [
    ('order_version', 4),
    ('total_customer_pay', 11000),
  ]) {
    test('F4 stale $field prevents replacement before POST', () async {
      final expired = await check();
      bill[field] = value;
      await expectLater(change(expired, 'QRIS'), blocked);
      expect(posts, isEmpty);
    });
  }

  for (final code in [409, 503, 200]) {
    test(
      'F4 $code with no confirmed version change reads original ID, never regenerates',
      () async {
        final expired = await check();
        replace = (_) async => reply({
          'order_id': 'unrelated',
          'order_version': 4,
          'payment_method': 'QRIS',
          'status': 'CREATED',
        }, code);
        await expectLater(change(expired, 'QRIS'), blocked);
        expect(calls.last, 'GET $path');
        expect(api.activeOrder.value?.id, 'qa-order');
        expect(api.activeOrder.value?.orderVersion, 3);
        expect(calls.where((c) => c.startsWith('POST')), [
          'POST $path/payment-replacement',
        ]);
      },
    );
  }

  test('F4 lost acknowledgement reconciles committed version and rejects concurrent and stale attempts', () async {
    final expired = await check();
    final started = Completer<void>();
    final release = Completer<void>();
    replace = (method) async {
      started.complete();
      await release.future;
      commit(method);
      throw http.ClientException('lost acknowledgement');
    };
    final first = change(expired, 'QRIS');
    await started.future;
    await expectLater(change(expired, 'CASH'), blocked);
    release.complete();
    expect((await first).orderVersion, 4);
    expect(calls.last, 'GET $path');
    await expectLater(change(expired, 'QRIS'), blocked);
    expect(calls.where((c) => c.startsWith('POST')), [
      'POST $path/payment-replacement',
    ]);
  });
}
