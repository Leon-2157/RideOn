import 'payment_qa_fixture.dart';
import 'send_pin_fixture.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_payment_method_card.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/modules/driver_searching/driver_searching_view.dart';
import 'package:rideon/features/flexride/presentation/modules/driver_tracking/driver_tracking_sheet.dart';
import 'package:rideon/features/flexride/presentation/modules/header/flexride_header.dart';
import 'package:rideon/features/flexride/presentation/modules/location_picker/location_picker_module.dart';
import 'package:rideon/features/flexride/presentation/modules/vehicle_selection/vehicle_selection_sheet.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/modules/header/flexsend_header.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart';
import 'package:rideon/features/flexsend/presentation/modules/tracking/flexsend_state_views.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response reply(Object data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);

const qr = {
  'reference_id': 'ref-1',
  'order_id': 'o-1',
  'status': 'PENDING',
  'payable_amount': 18000,
  'qr_svg': '<svg viewBox="0 0 21 21"><path d="M4 4h1v1H4z"/></svg>',
};

const ride = FlexRideScreen(
  initialState: FlexRideState.vehicleSelect,
  initialPickup: 'A',
  initialPickupLat: 5,
  initialPickupLng: 97,
  initialDropoffLat: 5.01,
  initialDropoffLng: 97,
  initialDestination: 'B',
);

const food = FlexFoodScreen(
  initialState: FlexFoodState.checkout,
  initialFood: {
    'menuId': 'm1',
    'storeId': 's1',
    'title': 'Nasi',
    'resto': 'Warung',
    'stock': 2,
    'storeLat': 5,
    'storeLng': 97,
    'priceInt': 18000,
  },
);

Future<void> open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(432, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: Text('Home'))),
  );
  Navigator.of(tester.element(find.text('Home')))
      .push(MaterialPageRoute<void>(builder: (_) => screen));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<void> resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  final api = CustomerApiService();
  final requests = <String>[];
  final estimates = <Map<String, dynamic>>[];
  Completer<void>? quoteGate;
  late Map<String, dynamic> order;
  late Future<http.Response> Function(http.Request request) respond;
  late bool verified;
  late bool committed;
  late bool paymentPrepared;
  late int placed;
  late List<String> ids;

  CheckoutView checkout() => CheckoutView(
    storeId: 's1',
    pickupLat: 5,
    pickupLng: 97,
    dropoffLat: 5.01,
    dropoffLng: 97,
    menuId: 'm1',
    foodTitle: 'Nasi',
    restaurantName: 'Warung',
    deliveryAddress: 'B',
    cartQuantity: 1,
    subtotalPrice: 16000,
    estimate: const OrderEstimate(
      serviceType: 'FLEX_FOOD',
      vehicleType: 'MOTOR',
      routeSource: 'route',
      itemsSubtotal: 16000,
      totalCustomerPay: 18000,
    ),
    deliveryFee: 1000,
    serviceFee: 1000,
    totalPrice: 18000,
    kitchenNotes: '',
    spicyLevel: 1,
    extraEgg: false,
    onBack: () {},
    onAddMoreItems: () {},
    onPlaceOrder: () => placed++,
    onOrderCreated: ids.add,
  );

  VoidCallback place(WidgetTester tester) => tester
      .widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Pesan Makanan Sekarang Rp 18000'),
      )
      .onPressed!;
  CheckoutPaymentMethodCard payment(WidgetTester tester) =>
      tester.widget(find.byType(CheckoutPaymentMethodCard));
  VehicleSelectionSheet vehicles(WidgetTester tester) =>
      tester.widget(find.byType(VehicleSelectionSheet));
  Future<void> prepareSend(WidgetTester tester) async {
    await open(tester, const FlexSendScreen());
    await tester.tap(find.text('+ Masukkan Toko / Pasar Pertama'));
    await tester.pumpAndSettle();
    await selectShoppingStop(tester, 1);
    await tester.tap(find.textContaining('Tambah Barang').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('input_item_name')), 'Jeruk');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_save_item')));
    await tester.pumpAndSettle();
  }

  FlexSendStateViewBuilder send(WidgetTester tester) =>
      tester.widget(find.byType(FlexSendStateViewBuilder));
  int getCount(String call) => requests.where((path) => path == call).length;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    placed = 0;
    verified = true;
    committed = false;
    paymentPrepared = false;
    ids = [];
    requests.clear();
    estimates.clear();
    quoteGate = null;
    order = {
      'id': 'o-1',
      'customer_id': 'A',
      'order_code': 'SYNTHETIC-1',
      'status': 'SEARCHING_DRIVER',
      'order_version': 1,
      'total_customer_pay': 18000,
    };
    respond = (req) async => reply({'order': order});
    api.resetForTest(
      client: MockClient((req) async {
        requests.add('${req.method} ${req.url.path}');
        switch (req.url.path) {
          case '/v1/health':
            return reply(qaFinanceHealth);
          case '/v1/auth/login':
            final id = jsonDecode(req.body)['identifier'];
            return reply({
              'token': 'session-$id',
              'user': {
                'id': id,
                'phone': '6281234567890',
                'phone_verified': verified,
                'has_password': true,
              },
            });
          case '/v1/auth/addresses':
            return reply({
              'addresses': [
                {
                  'address': 'B',
                  'id': 'b',
                  'lat': 5.01,
                  'lng': 97,
                  'is_default': true,
                },
              ],
            });
          case '/v1/orders/estimate':
            final quote = jsonDecode(req.body) as Map<String, dynamic>;
            estimates.add(quote);
            if (quoteGate != null) await quoteGate!.future;
            return reply({
              ...quote,
              'route_source': 'route',
              'total_customer_pay': 18000,
            });
          case '/v1/orders':
            if (req.method == 'GET') {
              return reply({
                'orders': [if (committed) order],
              });
            }
            order['service_type'] = jsonDecode(req.body)['service_type'];
            order['payment_method'] = jsonDecode(req.body)['payment_method'];
            if (order['payment_method'] == 'QRIS') order['status'] = 'CREATED';
            order['payment_status'] = order['payment_method'] == 'QRIS'
                ? 'PENDING'
                : 'UNPAID';
            order['idempotency_key'] = jsonDecode(req.body)['idempotency_key'];
          case '/v1/orders/o-1/payment':
            if (req.method == 'POST') paymentPrepared = true;
            if (order['payment_status'] == 'PAID') {
              return reply(qaPaymentSummary('PAID'));
            }
            return reply(
              paymentPrepared
                  ? qaPayment(order, reference: 'ref-1')
                  : qaPaymentSummary('NOT_AVAILABLE'),
            );
          case '/v1/favorites':
            return reply({'favorites': []});
        }
        return respond(req);
      }),
    );
  });
  tearDown(() => api.resetForTest());

  testWidgets('Food guest cannot start cash or QRIS tracking', (tester) async {
    await open(tester, checkout());
    place(tester)();
    await tester.pump();
    payment(tester).onSelectMethod('qris');
    await tester.pump();
    expect(find.textContaining('Masuk sebelum'), findsWidgets);
    expect(requests, isEmpty);
    expect(ids, isEmpty);
    expect(placed, 0);
  });

  for (final scenario in [
    'blank id',
    'offline',
    'expired',
    'wrong owner',
    'cancelled',
  ]) {
    testWidgets('Food $scenario never invokes either tracking callback', (
      tester,
    ) async {
      await api.login('A', 'test');
      respond = (_) async => switch (scenario) {
        'blank id' => reply({...order, 'id': '  '}),
        'expired' => reply({}, 401),
        'wrong owner' => reply({...order, 'customer_id': 'B'}),
        'cancelled' => reply({...order, 'status': 'CANCELLED'}),
        _ => reply({}, 503),
      };
      await open(tester, checkout());
      place(tester)();
      await tester.pump();
      await tester.pump();
      expect(getCount('POST /v1/orders'), 1);
      expect(ids, isEmpty);
      expect(placed, 0);
      expect(find.byType(CheckoutView), findsOneWidget);
    }, skip: !CustomerEnvironment.qa);
  }

  testWidgets('Food QRIS locks before the first account check', (tester) async {
    verified = false;
    await api.login('A', 'test');
    final profile = Completer<http.Response>();
    respond = (req) async => req.url.path == '/v1/auth/me'
        ? profile.future
        : reply({...order, 'qris': qr});
    await open(tester, checkout());
    final buy = place(tester);
    buy();
    buy();
    await tester.pump();
    expect(getCount('GET /v1/auth/me'), 1);
    expect(getCount('POST /v1/orders'), 0);
    profile.complete(
      reply({
        'user': {
          'id': 'A',
          'phone': '6281234567890',
          'phone_verified': true,
          'has_password': true,
        },
      }),
    );
    await tester.pump();
    expect(ids, ['o-1']);
    expect(getCount('POST /v1/orders'), 1);
    await tester.pumpWidget(const SizedBox());
  }, skip: !CustomerEnvironment.qa);

  testWidgets(
    'Lost Food response recovers the committed ID without a second POST',
    (tester) async {
      await api.login('A', 'test');
      respond = (req) async {
        committed = true;
        return reply({}, 503);
      };
      await open(tester, checkout());
      place(tester)();
      await tester.pump();
      await resume(tester);
      expect(ids, ['o-1']);
      expect(placed, 0);
      expect(getCount('POST /v1/orders'), 1);
      expect(getCount('GET /v1/orders'), greaterThan(0));
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'Food cash is disabled and QRIS selection alone never reserves stock',
    (tester) async {
      await api.login('A', 'test');
      final pending = Completer<http.Response>();
      respond = (_) => pending.future;
      await open(tester, checkout());
      final buy = place(tester);
      payment(tester).onSelectMethod('tunai');
      payment(tester).onSelectMethod('qris');
      await tester.pump();
      expect(find.textContaining('Tunai belum tersedia'), findsOneWidget);
      expect(payment(tester).selectedPaymentMethod, 'qris');
      expect(getCount('POST /v1/orders'), 0);
      buy();
      buy();
      payment(tester).onSelectMethod('qris');
      await tester.pump();
      expect(getCount('POST /v1/orders'), 1);
      expect(placed, 0);
      pending.complete(reply(order));
      await tester.pump();
      buy();
      expect(ids, ['o-1']);
      expect(placed, 0);
      expect(order['payment_method'], 'QRIS');
      expect(getCount('POST /pay/qris/generate'), 0);
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'Food U11–12: QRIS twice before await, then reselect/resume do not repost',
    (tester) async {
      await api.login('A', 'test');
      final pending = Completer<http.Response>();
      order['status'] = 'CREATED';
      respond = (req) async {
        if (req.url.path == '/pay/qris/generate') return reply(qr);
        if (req.method == 'POST') return pending.future;
        return reply(order);
      };
      await open(tester, checkout());
      final buy = place(tester);
      final select = payment(tester).onSelectMethod;
      select('qris');
      select('qris');
      buy();
      await tester.pump();
      expect(payment(tester).isPreparingQris, isTrue);
      pending.complete(reply(order));
      await tester.pump();
      select('qris');
      await resume(tester);
      expect(ids, ['o-1']);
      expect(placed, 0);
      expect(getCount('POST /v1/orders'), 1);
      expect(getCount('POST /pay/qris/generate'), 0);
      expect(getCount('POST /v1/orders/o-1/payment'), 1);
      expect(getCount('GET /v1/orders/o-1'), greaterThan(0));
      expect(payment(tester).panel, isNotNull);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'Food retains QRIS on uncertain cancel and only unlocks editing after GET confirms',
    (tester) async {
      await api.login('A', 'test');
      order.addAll({'status': 'CREATED', 'qris': qr});
      respond = (req) async =>
          req.method == 'PATCH' ? reply({}, 503) : reply(order);
      await open(tester, checkout());
      place(tester)();
      await tester.pump();
      payment(tester).onSelectMethod('tunai');
      await tester.pump();
      expect(find.text('Batalkan pesanan QRIS?'), findsNothing);
      final cancel = find.text('Batalkan QRIS untuk mengubah pesanan');
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Batalkan pesanan QRIS?'), findsOneWidget);
      expect(getCount('PATCH /v1/orders/o-1/status'), 0);
      await tester.tap(find.text('Batalkan pesanan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(payment(tester).selectedPaymentMethod, 'qris');
      expect(find.text('Referensi tagihan: ref-1'), findsOneWidget);
      order.addAll({'status': 'CANCELLED', 'order_version': 2});
      await tester.tap(find.text('Cek ulang'));
      await tester.pump();
      expect(getCount('PATCH /v1/orders/o-1/status'), 1);
      expect(payment(tester).selectedPaymentMethod, 'qris');
      expect(payment(tester).panel, isNull);
      expect(getCount('POST /v1/orders'), 1);
      expect(placed, 0);
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets('Food back leaves tracking and does not recreate checkout', (
    tester,
  ) async {
    await api.login('A', 'test');
    await open(tester, food);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Konfirmasi Pesanan'));
    await tester.pumpAndSettle();
    place(tester)();
    await tester.pumpAndSettle();
    expect(find.byType(FoodTrackingView), findsNothing);
    order.addAll({
      'payment_status': 'PAID',
      'status': 'WAITING_STORE_CONFIRM',
      'order_version': 2,
    });
    await resume(tester);
    await tester.pumpAndSettle();
    final proceed = find.text('Lanjutkan pesanan');
    await tester.ensureVisible(proceed);
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    final tracking = tester.widget<FoodTrackingView>(
      find.byType(FoodTrackingView),
    );
    expect(tracking.orderId, 'o-1');
    await resume(tester);
    tracking.onBack();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.byType(CheckoutView), findsNothing);
    expect(getCount('POST /v1/orders'), 1);
    expect(getCount('PATCH /v1/orders/o-1/status'), 0);
  }, skip: !CustomerEnvironment.qa);

  testWidgets('Ride driver acceptance wins a cancel race; Back only leaves', (
    tester,
  ) async {
    await api.login('A', 'test');
    final cancel = Completer<http.Response>();
    respond = (req) async =>
        req.method == 'PATCH' ? cancel.future : reply(order);
    await open(tester, ride);
    final buy = vehicles(tester).onOrder;
    buy();
    buy();
    await tester.pump();
    await tester.pump();
    final search = tester.widget<DriverSearchingView>(
      find.byType(DriverSearchingView),
    );
    search.onCancel();
    search.onCancel();
    await tester.pump();
    expect(find.byType(DriverSearchingView), findsOneWidget);
    order.addAll({
      'status': 'DRIVER_ASSIGNED',
      'order_version': 2,
      'driver_name': 'Driver A',
    });
    cancel.complete(reply({}, 409));
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<DriverTrackingSheet>(find.byType(DriverTrackingSheet))
          .driverName,
      'Driver A',
    );
    await resume(tester);
    tester.widget<FlexRideHeader>(find.byType(FlexRideHeader)).onBack();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(getCount('POST /v1/orders'), 1);
    expect(getCount('PATCH /v1/orders/o-1/status'), 1);
  }, skip: !CustomerEnvironment.qa);

  for (final status in ['DRIVER_ASSIGNED', 'CANCELLED', 'COMPLETED']) {
    testWidgets('Ride ignores a late $status for A and keeps polling B', (
      tester,
    ) async {
      await api.login('A', 'test');
      final old = Completer<http.Response>();
      respond = (req) async {
        if (req.method == 'PATCH') {
          return reply({...order, 'status': 'CANCELLED', 'order_version': 2});
        }
        if (req.url.path == '/v1/orders/o-1') return old.future;
        return reply(order);
      };
      await open(tester, ride);
      vehicles(tester).onOrder();
      await tester.pump();
      await tester.pump();
      expect(getCount('GET /v1/orders/o-1'), 1);
      tester
          .widget<DriverSearchingView>(find.byType(DriverSearchingView))
          .onCancel();
      await tester.pump();
      await tester.pump();
      order['id'] = 'o-2';
      vehicles(tester).onOrder();
      await tester.pump();
      await tester.pump();
      old.complete(
        reply({
          'id': 'o-1',
          'status': status,
          'order_version': 3,
          'driver_name': 'A',
        }),
      );
      await tester.pump();
      expect(api.activeOrder.value?.id, 'o-2');
      expect(find.byType(DriverSearchingView), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      expect(getCount('GET /v1/orders/o-2'), greaterThan(1));
      await tester.pumpWidget(const SizedBox());
    }, skip: !CustomerEnvironment.qa);
  }

  testWidgets(
    'F4 Ride switching to QRIS invalidates both cash quotes before submit',
    (tester) async {
      await api.login('A', 'test');
      await open(tester, ride);
      expect(estimates.map((q) => q['payment_method']), ['CASH', 'CASH']);
      expect(vehicles(tester).selectedVehiclePrice, 18000);
      quoteGate = Completer<void>();
      vehicles(tester).onSelectPaymentMethod!('qris');
      vehicles(tester).onOrder();
      await tester.pump();
      expect(vehicles(tester).selectedVehiclePrice, isNull);
      expect(estimates.skip(2).map((q) => q['payment_method']), [
        'QRIS',
        'QRIS',
      ]);
      expect(getCount('POST /v1/orders'), 0);
      quoteGate!.complete();
      await tester.pump();
      expect(vehicles(tester).selectedVehiclePrice, 18000);
      vehicles(tester).onOrder();
      await tester.pump();
      expect(order['payment_method'], 'QRIS');
      expect(getCount('POST /v1/orders'), 1);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets('Ride closing QRIS is not a cancellation or another order', (
    tester,
  ) async {
    await api.login('A', 'test');
    order.addAll({'status': 'CREATED', 'payment_method': 'QRIS', 'qris': qr});
    await open(tester, ride);
    vehicles(tester).onSelectPaymentMethod!('qris');
    await tester.pump();
    tester.widget<FlexRideHeader>(find.byType(FlexRideHeader)).onBack();
    await tester.pump();
    tester
        .widget<LocationPickerModule>(find.byType(LocationPickerModule))
        .onProceedToVehicles();
    await tester.pump();
    await tester.pump();
    expect(vehicles(tester).paymentMethod, 'qris');
    String? method;
    respond = (req) async {
      if (req.method == 'POST') method = jsonDecode(req.body)['payment_method'];
      return reply(order);
    };
    vehicles(tester).onOrder();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(method, 'QRIS');
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(getCount('POST /v1/orders'), 1);
    expect(getCount('PATCH /v1/orders/o-1/status'), 0);
  }, skip: !CustomerEnvironment.qa);

  testWidgets(
    'Send waits for ID and keeps it through outage, recheck and Back',
    (tester) async {
      await api.login('A', 'test');
      final pending = Completer<http.Response>();
      var offline = false;
      respond = (req) async {
        if (req.method == 'POST') return pending.future;
        if (offline) return reply({}, 503);
        return reply(order);
      };
      await prepareSend(tester);
      expect(estimates.last['payment_method'], 'CASH');
      expect(estimates.last.containsKey('promo_code'), isFalse);
      final start = send(tester).onStartSearching;
      start();
      start();
      await tester.pump();
      expect(send(tester).currentState, FlexSendState.form);
      expect(order['payment_method'], 'CASH');
      expect(getCount('POST /v1/orders'), 1);
      pending.complete(reply(order));
      await tester.pump();
      await tester.pump();
      expect(send(tester).activeOrderId, 'o-1');
      offline = true;
      send(tester).onCancelSearching();
      send(tester).onCancelSearching();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(send(tester).currentState, FlexSendState.searching);
      expect(send(tester).activeOrderId, 'o-1');
      expect(find.text('Cek ulang'), findsOneWidget);
      offline = false;
      await resume(tester);
      tester.widget<FlexSendHeader>(find.byType(FlexSendHeader)).onBack!();
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(getCount('PATCH /v1/orders/o-1/status'), 1);
      expect(getCount('POST /v1/orders'), 1);
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'Send stale read from cancelled A cannot replace the next order',
    (tester) async {
      await api.login('A', 'test');
      final old = Completer<http.Response>();
      respond = (req) async {
        if (req.method == 'PATCH') {
          return reply({...order, 'status': 'CANCELLED', 'order_version': 2});
        }
        if (req.url.path == '/v1/orders/o-1') return old.future;
        return reply(order);
      };
      await prepareSend(tester);
      send(tester).onStartSearching();
      await tester.pump();
      await tester.pump();
      expect(getCount('GET /v1/orders/o-1'), 1);
      send(tester).onCancelSearching();
      await tester.pump();
      expect(send(tester).currentState, FlexSendState.form);
      order['id'] = 'o-2';
      send(tester).onStartSearching();
      await tester.pump();
      old.complete(
        reply({'id': 'o-1', 'status': 'CANCELLED', 'order_version': 2}),
      );
      await tester.pump();
      expect(send(tester).activeOrderId, 'o-2');
      expect(send(tester).currentState, FlexSendState.searching);
      await tester.pump(const Duration(seconds: 11));
      expect(getCount('GET /v1/orders/o-2'), greaterThan(1));
      await tester.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets('Send receipt stays cash-only after resume', (tester) async {
    await api.login('A', 'test');
    await open(tester, ShoppingReceiptView(orderId: 'o-1', onFinish: () {}));
    await resume(tester);
    expect(
      find.textContaining('FlexSend hanya mendukung tunai'),
      findsOneWidget,
    );
    expect(getCount('POST /pay/qris/generate'), 0);
    expect(getCount('POST /v1/orders/o-1/payment'), 0);
  });

  testWidgets(
    'A late QRIS create cannot bind to another session or start payment',
    (tester) async {
      await api.login('A', 'test');
      final pending = Completer<http.Response>();
      respond = (_) => pending.future;
      await open(tester, checkout());
      place(tester)();
      await tester.pump();
      expect(getCount('POST /v1/orders'), 1);
      await api.logout();
      await api.login('B', 'test');
      pending.complete(reply(order));
      await tester.pump();
      await resume(tester);
      expect(ids, isEmpty);
      expect(placed, 0);
      expect(getCount('POST /pay/qris/generate'), 0);
      expect(getCount('GET /v1/orders/o-1'), 0);
    },
    skip: !CustomerEnvironment.qa,
  );
}
