import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/checkout_availability.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';
import 'package:rideon/features/flexfood/presentation/modules/food_grid/food_grid_view.dart';

import 'payment_qa_fixture.dart';

http.Response json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status);

void main() {
  final api = CustomerApiService();
  tearDown(api.resetForTest);

  test('validates environment, version, complete keys and allowed methods', () {
    final data = qaCheckoutCapabilities(qris: false);
    final parsed = CheckoutAvailability.fromJson(data, 'qa');
    expect(parsed.methodsFor(CheckoutService.ride), {'CASH'});
    expect(parsed.methodsFor(CheckoutService.food), isEmpty);
    expect(parsed.methodsFor(CheckoutService.send), {'CASH'});
    final methods = data['payment_methods'] as Map<String, List<String>>;
    expect(
      () => CheckoutAvailability.fromJson({
        ...data,
        'checkout_contract': 1.0,
      }, 'qa'),
      throwsFormatException,
    );
    expect(
      () => CheckoutAvailability.fromJson(data, 'development'),
      throwsFormatException,
    );
    expect(
      () => CheckoutAvailability.fromJson({
        ...data,
        'payment_methods': {'FLEX_FOOD': []},
      }, 'qa'),
      throwsFormatException,
    );
    expect(
      () => CheckoutAvailability.fromJson({
        ...data,
        'payment_methods': {
          ...methods,
          'FLEX_FOOD': ['CASH'],
        },
      }, 'qa'),
      throwsFormatException,
    );
  });

  testWidgets('non-QA notice appears without any request', (tester) async {
    final requests = <http.Request>[];
    api.resetForTest(
      client: MockClient((request) async {
        requests.add(request);
        return json({});
      }),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CheckoutAvailabilityNotice())),
    );
    await tester.pump();
    expect(find.text('Pesanan baru belum dapat dibuat'), findsOneWidget);
    expect(find.textContaining('Aktivitas'), findsOneWidget);
    expect(requests, isEmpty);
  }, skip: CustomerEnvironment.qa);

  testWidgets(
    'outage is retryable and readiness is not assumed before response',
    (tester) async {
      final requests = <http.Request>[];
      var unavailable = true;
      api.resetForTest(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/v1/health') return json(qaFinanceHealth);
          return unavailable
              ? json({}, 503)
              : json(qaCheckoutCapabilities(qris: false));
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CheckoutAvailabilityNotice(service: CheckoutService.ride),
          ),
        ),
      );
      expect(find.textContaining('Memeriksa ketersediaan'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Status pesanan tidak dapat diperiksa'), findsOneWidget);
      unavailable = false;
      await tester.tap(find.byKey(const Key('retry_checkout_availability')));
      await tester.pumpAndSettle();
      expect(find.text('Metode pembayaran FlexRide: Tunai'), findsOneWidget);
      expect(find.textContaining('QRIS'), findsNothing);
      expect(requests.map((r) => r.url.path), [
        '/v1/health',
        '/v1/orders/capabilities',
        '/v1/health',
        '/v1/orders/capabilities',
      ]);
      for (final request in requests) {
        expect(request.method, 'GET');
        expect(request.url.origin, 'http://127.0.0.1:18088');
        expect(request.url.hasQuery, isFalse);
        expect(
          request.headers.keys.any((h) => h.toLowerCase() == 'authorization'),
          isFalse,
        );
        expect(request.body, isEmpty);
      }
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets('Food catalog stays usable while QRIS is unavailable', (
    tester,
  ) async {
    final paths = <String>[];
    api.resetForTest(
      client: MockClient((request) async {
        paths.add(request.url.path);
        expect(request.method, 'GET');
        if (request.url.path == '/v1/health') return json(qaFinanceHealth);
        if (request.url.path == '/v1/orders/capabilities') {
          return json(qaCheckoutCapabilities(qris: false));
        }
        return json({'stores': [], 'menus': [], 'promotions': []});
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: FoodGridView(onSelectFood: (_) {})),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pesanan baru FlexFood belum tersedia'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    expect(paths, contains('/v1/stores'));
    expect(paths, contains('/v1/orders/capabilities'));
    expect(paths, isNot(contains('/v1/orders')));
  }, skip: !CustomerEnvironment.qa);

  test('wrong health identity never requests capabilities', () async {
    var requests = 0;
    api.resetForTest(
      client: MockClient((request) async {
        requests++;
        expect(request.url.path, '/v1/health');
        return json({...qaFinanceHealth, 'environment': 'development'});
      }),
    );
    await expectLater(
      api.checkoutAvailability(),
      throwsA(isA<CustomerApiException>()),
    );
    expect(requests, 1);
  }, skip: !CustomerEnvironment.qa);
}
