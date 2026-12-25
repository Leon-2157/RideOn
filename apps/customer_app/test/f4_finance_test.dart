import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'payment_qa_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  final blocked = throwsA(isA<CustomerApiException>());
  final requests = <http.Request>[];
  late Map<String, Object?> health;
  late Map<String, Object?> quote;
  late Map<String, Object?> order;
  late SharedPreferences prefs;
  late MockClient server;
  int? createError;
  bool lookupOffline = false;

  http.Response reply(Object data, [int status = 200]) =>
      http.Response(jsonEncode(data), status);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    requests.clear();
    createError = null;
    lookupOffline = false;
    health = {...qaFinanceHealth, 'environment': CustomerEnvironment.name};
    quote = {'route_source': 'route', 'total_customer_pay': 10000};
    order = {
      'id': 'original',
      'order_code': 'QA-1',
      'order_version': 1,
      'customer_id': 'owner',
      'service_type': 'RIDE_MOTOR',
      'payment_method': 'CASH',
      'payment_status': 'UNPAID',
      'status': 'SEARCHING_DRIVER',
      'total_customer_pay': 10000,
    };
    server = MockClient((req) async {
      requests.add(req);
      switch ('${req.method} ${req.url.path}') {
        case 'GET /v1/health':
          return reply(health);
        case 'POST /v1/auth/login':
          return reply({
            'token': 'mock',
            'user': {'id': 'owner'},
          });
        case 'POST /v1/orders/estimate':
          return reply({...jsonDecode(req.body), ...quote});
        case 'POST /v1/orders':
          final body = jsonDecode(req.body);
          order.addAll({
            'payment_method': body['payment_method'],
            'service_type': body['service_type'],
            'idempotency_key': body['idempotency_key'],
          });
          if (createError != null) return reply({}, createError!);
          return reply({'order': order}, 201);
        case 'GET /v1/orders':
          if (lookupOffline) return reply({}, 503);
          return reply({
            'orders': [order],
            'next_cursor': null,
          });
        case 'GET /v1/orders/original':
          return reply({'order': order});
        default:
          return reply({}, 404);
      }
    });
    api.resetForTest(client: server);
    await api.login('owner', 'mock');
    requests.clear();
  });
  tearDown(api.resetForTest);

  const stops = [ShoppingLocation(name: 'A', lat: 5, lng: 97)];
  const shopping = [
    CustomerOrderItem(
      itemName: 'Teh',
      qty: 1,
      unit: 'botol',
      unitPrice: 0,
      locationIndex: 0,
    ),
  ];
  const menu = [
    CustomerOrderItem(menuId: 'tea', itemName: 'Teh', qty: 1, unitPrice: 5000),
  ];
  Future<OrderEstimate> estimate(
    String service,
    String method, {
    String? promo,
  }) => api.estimateOrder(
    serviceType: service,
    paymentMethod: method,
    promoCode: promo,
    vehicleType: service == 'RIDE_MOBIL' ? 'MOBIL' : 'MOTOR',
    pickupLat: 5,
    pickupLng: 97,
    dropoffLat: 5.01,
    dropoffLng: 97,
    storeId: service == 'FLEX_FOOD' ? 'store' : null,
    itemsSubtotal: service == 'FLEX_FOOD' ? 5000 : 0,
    shoppingLocations: stops,
    items: shopping,
  );
  Future<CustomerOrder> create(
    String service,
    String method, {
    int total = 10000,
    String? promo,
  }) => api.createOrder(
    serviceType: service,
    paymentMethod: method,
    promoCode: promo,
    vehicleType: service == 'RIDE_MOBIL' ? 'MOBIL' : 'MOTOR',
    pickupAddress: 'A',
    dropoffAddress: 'B',
    pickupLat: 5,
    pickupLng: 97,
    dropoffLat: 5.01,
    dropoffLng: 97,
    expectedTotal: total,
    shoppingLocations: stops,
    storeId: service == 'FLEX_FOOD' ? 'store' : null,
    itemsSubtotal: service == 'FLEX_FOOD' ? 5000 : 0,
    items: service == 'FLEX_SEND'
        ? shopping
        : service == 'FLEX_FOOD'
        ? menu
        : const [],
  );

  const supportedOrders = [
    ('RIDE_MOTOR', 'CASH'),
    ('RIDE_MOTOR', 'QRIS'),
    ('RIDE_MOBIL', 'CASH'),
    ('RIDE_MOBIL', 'QRIS'),
    ('FLEX_FOOD', 'QRIS'),
    ('FLEX_SEND', 'CASH'),
  ];
  for (final (service, method) in supportedOrders) {
    test(
      'F4 $service $method: same explicit method on estimate and create',
      () async {
        final est = await estimate(service, method);
        await create(service, method, total: est.totalCustomerPay);
        expect(requests.map((r) => r.url.path), [
          '/v1/health',
          '/v1/orders/estimate',
          '/v1/health',
          '/v1/orders',
        ]);
        for (final request in requests.where((r) => r.method == 'POST')) {
          final body = jsonDecode(request.body);
          expect(body['service_type'], service);
          expect(body['payment_method'], method);
          expect(body.containsKey('promo_code'), isFalse);
          expect(body.containsKey('discount_amount'), isFalse);
        }
      },
      skip: !CustomerEnvironment.qa,
    );
  }

  test('F4 unsupported methods, coupons and non-positive totals never start an intent', () async {
    for (final (service, method) in [
      ('FLEX_FOOD', 'CASH'),
      ('FLEX_SEND', 'QRIS'),
      ('RIDE_MOTOR', 'qris'),
      ('RIDE_MOBIL', 'CARD'),
      ('OTHER', 'CASH'),
    ]) {
      await expectLater(estimate(service, method), blocked);
      await expectLater(create(service, method), blocked);
    }
    await expectLater(estimate('RIDE_MOTOR', 'CASH', promo: 'FREE'), blocked);
    await expectLater(create('FLEX_FOOD', 'QRIS', promo: 'FREE'), blocked);
    for (final total in [0, -1]) {
      await expectLater(create('RIDE_MOTOR', 'CASH', total: total), blocked);
    }
    expect(requests, isEmpty);
    expect(prefs.getKeys(), {CustomerApiService.sessionKey});
  }, skip: !CustomerEnvironment.qa);

  test('F4 rejects a mismatched method, discount, promotion or invalid total returned by estimate', () async {
    final invalidQuotes = [
      {'payment_method': 'CASH'},
      {'promo_applied': true},
      {'promo_code': 'FREE'},
      {'discount_amount': 1},
      {'discount_amount': -1},
      {'discount_amount': 0.5},
      {'total_customer_pay': null},
      {'total_customer_pay': 0},
      {'total_customer_pay': -1},
    ];
    for (final invalid in invalidQuotes) {
      quote = {'total_customer_pay': 10000, ...invalid};
      await expectLater(estimate('FLEX_FOOD', 'QRIS'), blocked);
    }
    expect(
      requests.where((r) => r.method == 'POST').map((r) => r.url.path),
      List.filled(invalidQuotes.length, '/v1/orders/estimate'),
    );
  }, skip: !CustomerEnvironment.qa);

  test('F4 anonymous preflight fails closed before the journal, including numeric lookalikes', () async {
    await estimate('RIDE_MOTOR', 'CASH');
    requests.clear();
    final invalidHealth = [
      {'environment': 'development'},
      {'database': 'offline'},
      {'customer_auth_contract': 1.0},
      {'customer_auth_contract': '1'},
      {'order_contract': 2.0},
      {'order_contract': '2'},
      {'order_contract': 1},
      {'order_contract': null},
      {'finance_qa': false},
      {'finance_qa': 'true'},
      {'finance_qa': null},
    ];
    for (final bad in invalidHealth) {
      health = {...qaFinanceHealth, ...bad};
      await expectLater(estimate('RIDE_MOTOR', 'CASH'), blocked);
      await expectLater(create('RIDE_MOTOR', 'CASH'), blocked);
    }
    for (final r in requests) {
      expect(r.url.path, '/v1/health');
      expect(r.method, 'GET');
      expect(r.followRedirects, isFalse);
      expect(r.headers.containsKey('authorization'), isFalse);
    }
    expect(requests, hasLength(2 * invalidHealth.length));
    expect(prefs.getKeys(), {CustomerApiService.sessionKey});
  }, skip: !CustomerEnvironment.qa);

  test('F4 finance off keeps history, recovery, legacy Food cash and zero-due reads', () async {
    health['finance_qa'] = false;
    order.addAll({
      'service_type': 'FLEX_FOOD',
      'discount_amount': 10000,
      'promo_code': 'LEGACY',
      'total_customer_pay': 0,
      'payment_outcome': 'ZERO_DUE',
    });
    // Keep the mock session but exercise normal HTTP preflight on each read.
    api.clientOverride = null;
    await http.runWithClient(() async {
      expect((await api.recoverActiveOrder())!.paymentMethod, 'CASH');
      final history = await api.getOrderHistory();
      expect(history.orders.single.promoCode, 'LEGACY');
      expect(history.orders.single.discountAmount, 10000);
      order.addAll({'payment_method': 'QRIS', 'order_version': 2});
      final bill = await api.getOrder('original');
      expect(bill.totalCustomerPay, 0);
      expect(bill.paymentOutcome, 'ZERO_DUE');
      if (CustomerEnvironment.qa) {
        final zero = await api.checkOrderPayment(
          bill.id,
          bill.serviceType,
          prepareFor: bill,
          current: () => true,
        );
        expect(zero.status, 'ZERO');
        expect(zero.order.totalCustomerPay, 0);
      } else {
        await expectLater(
          api.checkOrderPayment(bill.id, bill.serviceType, current: () => true),
          blocked,
        );
      }
      expect(api.activeOrder.value?.id, 'original');
      expect(requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        requests.where((r) => r.url.path == '/v1/health'),
        hasLength(CustomerEnvironment.qa ? 4 : 3),
      );
    }, () => server);
  });

  test('Non-QA rejects valid estimates, creates, payment preparation and replacement before any request or journal write', () async {
    final qaOnly = throwsA(
      isA<CustomerApiException>().having(
        (e) => e.message,
        'message',
        'Pesanan baru belum tersedia. Buka Aktivitas untuk melihat pesanan sebelumnya.',
      ),
    );
    // The mock advertises finance even outside QA; the client must still refuse it.
    expect(health['finance_qa'], isTrue);
    for (final (service, method) in supportedOrders) {
      await expectLater(estimate(service, method), qaOnly);
      await expectLater(create(service, method), qaOnly);
    }
    final bill = CustomerOrder.fromJson({
      ...order,
      'status': 'CREATED',
      'payment_method': 'QRIS',
      'payment_status': 'PENDING',
    });
    await expectLater(
      api.checkOrderPayment(
        bill.id,
        bill.serviceType,
        prepareFor: bill,
        current: () => true,
      ),
      throwsA(
        isA<CustomerApiException>().having(
          (e) => e.message,
          'message',
          'Tagihan tidak dapat diverifikasi. Periksa kembali di Aktivitas.',
        ),
      ),
    );
    await expectLater(
      api.replaceOrderPayment(
        PaymentCheck(bill, 'EXPIRED', expiredAttemptId: 73),
        'QRIS',
        current: () => true,
      ),
      qaOnly,
    );
    expect(requests, isEmpty);
    expect(prefs.getKeys(), {CustomerApiService.sessionKey});
    expect(api.activeOrder.value, isNull);
  }, skip: CustomerEnvironment.qa);

  for (final code in [409, 503]) {
    test(
      'F4 $code and offline lookup retain the create key across restart with finance disabled',
      () async {
        createError = code;
        lookupOffline = true;
        await expectLater(
          create('RIDE_MOTOR', 'CASH'),
          throwsA(
            isA<CustomerApiException>().having(
              (e) => e.statusCode,
              'code',
              code,
            ),
          ),
        );
        final key = order['idempotency_key'];
        expect(key, isNotEmpty);
        health['finance_qa'] = false;
        lookupOffline = false;
        api.resetForTest(client: server);
        await api.restoreSession();
        expect((await api.recoverActiveOrder())?.id, 'original');
        expect(requests.last.url.queryParameters['idempotency_key'], key);
        expect(requests.where((r) => r.method == 'POST').length, 1);
      },
      skip: !CustomerEnvironment.qa,
    );
  }
}
