import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/order_rating_section.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_completed_dialog.dart';
import 'package:rideon/features/flexride/presentation/modules/dialogs/flexride_completion_dialog.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/shopping_completion_dialog.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum _Flow {
  food('U14', 'FLEX_FOOD'),
  ride('U15', 'RIDE_MOTOR'),
  send('U16', 'FLEX_SEND');

  const _Flow(this.audit, this.service);
  final String audit;
  final String service;

  void open(BuildContext context, VoidCallback finish) {
    switch (this) {
      case food:
        showFoodOrderCompletedDialog(
          context,
          restaurantName: 'Restoran QA',
          menuSummary: '1 × Nasi',
          driverName: 'Driver QA',
          driverPlate: 'QA',
          deliveryLabel: 'Rumah',
          deliveryAddress: 'Alamat QA',
          orderCode: 'C10',
          totalPrice: 12000,
          orderId: 'order-1',
          onFinish: finish,
        );
      case ride:
        showFlexRideCompletionDialog(
          context,
          activeOrderId: 'order-1',
          orderCode: 'C10',
          driverName: 'Driver QA',
          driverPlate: 'QA',
          selectedVehicle: 'Motor',
          selectedVehiclePrice: 12000,
          isLiveMode: true,
          onCompleted: finish,
        );
      case send:
        showFlexSendCompletionDialog(
          context,
          locations: const [],
          orderId: 'order-1',
          orderCode: 'C10',
          driverName: 'Driver QA',
          driverPlate: 'QA',
          selectedPaymentMethod: 'qris',
          actualGrandTotal: 12000,
          onFinish: finish,
        );
    }
  }
}

http.Response _json(Map<String, dynamic> value, [int status = 200]) =>
    http.Response(
      jsonEncode(value),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _order(
  _Flow flow, {
  String id = 'order-1',
  String status = 'COMPLETED',
  String method = 'CASH',
  String payment = 'PAID',
  bool eligible = true,
  int? driverRating,
  int? storeRating,
}) => {
  'id': id,
  'order_code': 'C10',
  'customer_id': 'A',
  'service_type': flow.service,
  'order_version': 5,
  'status': status,
  'payment_method': method,
  'payment_status': payment,
  'total_customer_pay': 12000,
  'driver_id': 'driver-1',
  if (flow == _Flow.food) 'store_id': 'store-1',
  'can_rate': eligible,
  'can_rate_driver': eligible,
  'can_rate_store': eligible && flow == _Flow.food,
  'rating_driver_score': driverRating,
  'rating_store_score': storeRating,
};

http.Response _ack(String id, Map<String, dynamic> scores) => _json({
  'order_id': id,
  'saved': true,
  'can_rate': false,
  'can_rate_driver': false,
  'can_rate_store': false,
  'rating_driver_score': scores['driver_score'],
  'rating_store_score': scores['store_score'],
}, 201);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, _Flow flow, VoidCallback finish) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => flow.open(context, finish),
            child: const Text('Buka dialog'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Buka dialog'));
}

Future<void> _section(
  WidgetTester tester,
  CustomerOrder order, {
  VoidCallback? onSaved,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: OrderRatingSection(order: order, onSaved: onSaved),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  late FutureOr<http.Response> Function(http.Request) read;
  late FutureOr<http.Response> Function(String, Map<String, dynamic>) write;
  late List<(String, Map<String, dynamic>)> posts;
  late List<String> reads;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    posts = [];
    reads = [];
    read = (request) => throw StateError('Unexpected read: ${request.url}');
    write = _ack;
    api.resetForTest(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '/v1/auth/login') {
          final owner = jsonDecode(request.body)['identifier'];
          return _json({
            'token': 'jwt-$owner',
            'user': {
              'id': owner,
              'name': owner,
              'role': 'CUSTOMER',
              'status': 'ACTIVE',
            },
          });
        }
        expect(request.headers['Authorization'], 'Bearer jwt-A');
        if (request.method == 'GET') {
          reads.add(path);
          return read(request);
        }
        expect(request.method, 'POST');
        final match = RegExp(r'^/v1/orders/([\w-]+)/rating$').firstMatch(path);
        expect(match, isNotNull, reason: 'Completion must not write to $path');
        final id = match![1]!;
        final scores = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add((id, scores));
        return write(id, scores);
      }),
    );
  });

  tearDown(() => api.resetForTest());

  for (final flow in _Flow.values) {
    group('${flow.audit} ${flow.name}', () {
      for (final choose in [false, true]) {
        testWidgets(
          'Selesai skips ${choose ? 'a draft' : 'an empty rating'} with no POST',
          (tester) async {
            read = (_) => _json({'order': _order(flow)});
            var finished = 0;
            await api.login('A', 'qa');
            await _open(tester, flow, () => finished++);
            expect(find.byIcon(Icons.star_rounded), findsNothing);
            expect(
              find.byIcon(Icons.star_border_rounded),
              findsNWidgets(flow == _Flow.food ? 10 : 5),
            );
            expect(
              tester
                  .widget<OutlinedButton>(
                    find.widgetWithText(OutlinedButton, 'Kirim Rating'),
                  )
                  .onPressed,
              isNull,
            );
            if (choose) await _tap(tester, find.byTooltip('Driver: 2 dari 5'));
            await _tap(tester, find.text('Selesai'));
            expect(finished, 1);
            expect(find.byType(OrderRatingSection), findsNothing);
            expect(posts, isEmpty);
          },
        );
      }

      testWidgets(
        '503 keeps the choice and retry sends only the same deliberate score',
        (tester) async {
          final first = Completer<http.Response>();
          read = (_) => _json({'order': _order(flow)});
          write = (id, scores) =>
              posts.length == 1 ? first.future : _ack(id, scores);
          var finished = 0;
          await api.login('A', 'qa');
          await _open(tester, flow, () => finished++);
          await _tap(tester, find.byTooltip('Driver: 3 dari 5'));
          expect(posts, isEmpty);
          final send = find.text('Kirim Rating');
          await tester.ensureVisible(send);
          await tester.tap(send);
          await tester.tap(send);
          await tester.pumpAndSettle();
          expect(posts.single.$2, {'driver_score': 3});
          expect(find.text('Mengirim…'), findsOneWidget);
          first.complete(_json({'error': 'QA unavailable'}, 503));
          await tester.pumpAndSettle();
          expect(finished, 0);
          expect(
            find.text('Rating belum terkonfirmasi. Coba kirim lagi.'),
            findsOneWidget,
          );
          expect(find.textContaining('Tersimpan'), findsNothing);
          expect(find.byIcon(Icons.star_rounded), findsNWidgets(3));
          await _tap(tester, find.text('Coba Kirim Lagi'));
          expect(posts.map((p) => p.$2), [
            {'driver_score': 3},
            {'driver_score': 3},
          ]);
          expect(find.text('Rating Driver Tersimpan · 3/5'), findsOneWidget);
          expect(find.text('Kirim Rating'), findsNothing);
          expect(finished, 0);
          await _tap(tester, find.text('Selesai'));
          expect(finished, 1);
          expect(posts, hasLength(2));
        },
      );

      testWidgets('cancelled never offers rating or invokes completion', (
        tester,
      ) async {
        read = (_) => _json({
          'order': _order(flow, status: 'CANCELLED', driverRating: 5),
        });
        var finished = 0;
        await api.login('A', 'qa');
        await _open(tester, flow, () => finished++);
        expect(find.text('Pesanan Dibatalkan'), findsOneWidget);
        expect(
          find.text('Rating tidak tersedia untuk pesanan ini.'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.star_rounded), findsNothing);
        expect(find.text('Kirim Rating'), findsNothing);
        expect(find.text('Selesai'), findsNothing);
        await _tap(tester, find.text('Tutup'));
        expect(posts, isEmpty);
        expect(finished, 0);
      });

      testWidgets('F4 DELIVERED and RECEIVED still await confirmation', (
        tester,
      ) async {
        read = (_) => _json({
          'order': _order(
            flow,
            status: 'DELIVERED',
            method: 'CASH',
            payment: 'RECEIVED',
          ),
        });
        await api.login('A', 'qa');
        await _open(tester, flow, () => fail('not completed'));
        expect(
          find.text('Tunai · Diterima, menunggu konfirmasi pelunasan'),
          findsOneWidget,
        );
        expect(find.textContaining('Pembayaran tercatat'), findsNothing);
        expect(find.text('Selesai'), findsNothing);
        await _tap(tester, find.text('Tutup'));
        expect(posts, isEmpty);
      });

      for (final method in ['CASH', 'QRIS']) {
        testWidgets(
          'DELIVERED with $method pending is not completion or rating',
          (tester) async {
            read = (_) => _json({
              'order': _order(
                flow,
                status: 'DELIVERED',
                method: method,
                payment: method == 'CASH' ? 'UNPAID' : 'PENDING',
              ),
            });
            var finished = 0;
            await api.login('A', 'qa');
            await _open(tester, flow, () => finished++);
            expect(find.text('Pesanan Telah Sampai'), findsOneWidget);
            expect(
              find.text(
                method == 'CASH'
                    ? 'Tunai · Menunggu konfirmasi tunai'
                    : 'QRIS · Menunggu konfirmasi QRIS',
              ),
              findsOneWidget,
            );
            expect(find.textContaining('Pembayaran tercatat'), findsNothing);
            expect(find.textContaining('Lunas'), findsNothing);
            expect(find.text('Pembayaran Selesai!'), findsNothing);
            expect(find.text('Kirim Rating'), findsNothing);
            expect(find.text('Selesai'), findsNothing);
            await _tap(tester, find.text('Tutup'));
            expect(posts, isEmpty);
            expect(finished, 0);
          },
        );
      }
    });
  }

  testWidgets(
    'Food accepts a store-only review; a lost ACK does not rewrite it',
    (tester) async {
      read = (_) => _json({
        'order': _order(
          _Flow.food,
          eligible: posts.isEmpty,
          storeRating: posts.isEmpty ? null : 4,
        ),
      });
      write = (_, _) => _json({'error': 'lost acknowledgement'}, 503);
      await api.login('A', 'qa');
      var saved = 0;
      await _section(
        tester,
        CustomerOrder.fromJson(_order(_Flow.food)),
        onSaved: () => saved++,
      );
      await _tap(tester, find.byTooltip('Restoran: 4 dari 5'));
      await _tap(tester, find.text('Kirim Rating'));
      expect(saved, 0);
      expect(posts.single.$2, {'store_score': 4});
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
      await _tap(tester, find.text('Coba Kirim Lagi'));
      expect(posts, hasLength(1));
      expect(saved, 1);
      expect(find.text('Rating Restoran Tersimpan · 4/5'), findsOneWidget);
      expect(find.textContaining('Rating Driver Tersimpan'), findsNothing);
      expect(find.text('Kirim Rating'), findsNothing);
    },
  );

  testWidgets('Food sends two intentionally different choices in one review', (
    tester,
  ) async {
    final order = _order(_Flow.food);
    read = (_) => _json({'order': order});
    await api.login('A', 'qa');
    await _section(tester, CustomerOrder.fromJson(order));
    await _tap(tester, find.byTooltip('Driver: 2 dari 5'));
    await _tap(tester, find.byTooltip('Restoran: 5 dari 5'));
    expect(posts, isEmpty);
    await _tap(tester, find.text('Kirim Rating'));
    expect(posts.single.$2, {'driver_score': 2, 'store_score': 5});
    expect(find.text('Rating Driver Tersimpan · 2/5'), findsOneWidget);
    expect(find.text('Rating Restoran Tersimpan · 5/5'), findsOneWidget);
  });

  testWidgets('missing flags fail closed; only stored scores render as saved', (
    tester,
  ) async {
    await api.login('A', 'qa');
    final raw = _order(_Flow.food, storeRating: 3)
      ..remove('can_rate')
      ..remove('can_rate_store')
      ..remove('can_rate_driver');
    final order = CustomerOrder.fromJson(raw);
    expect(order.canRate, isFalse);
    expect(order.ratingDriverScore, 0);
    await _section(tester, order);
    expect(find.text('Rating Restoran Tersimpan · 3/5'), findsOneWidget);
    expect(find.text('Rating Driver tidak tersedia'), findsOneWidget);
    expect(find.text('Kirim Rating'), findsNothing);
    expect(posts, isEmpty);
    expect(reads, isEmpty);
  });

  testWidgets('Selesai can close during a pending read without a late POST', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final order = _json({'order': _order(_Flow.food)});
    read = (_) => reads.length == 1 ? order : pending.future;
    var finished = 0;
    await api.login('A', 'qa');
    await _open(tester, _Flow.food, () => finished++);
    await _tap(tester, find.byTooltip('Driver: 4 dari 5'));
    await _tap(tester, find.text('Kirim Rating'));
    expect(reads, hasLength(2));
    await tester.ensureVisible(find.text('Selesai'));
    await tester.tap(find.text('Selesai'));
    pending.complete(order);
    await tester.pumpAndSettle();
    expect(finished, 1);
    expect(posts, isEmpty);
  });

  testWidgets('losing the session during preflight prevents a POST or finish', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final order = _json({'order': _order(_Flow.ride)});
    read = (_) => reads.length == 1 ? order : pending.future;
    var finished = 0;
    await api.login('A', 'qa');
    await _open(tester, _Flow.ride, () => finished++);
    await _tap(tester, find.byTooltip('Driver: 4 dari 5'));
    await _tap(tester, find.text('Kirim Rating'));
    expect(reads, hasLength(2));
    await api.logout();
    await api.login('B', 'qa');
    pending.complete(order);
    await tester.pumpAndSettle();
    expect(posts, isEmpty);
    expect(find.text('Kirim Rating'), findsNothing);
    expect(find.text('Selesai'), findsNothing);
    expect(
      find.text('Status pesanan belum dapat dikonfirmasi.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Tutup'));
    expect(finished, 0);
  });

  testWidgets(
    'a late rating ACK cannot save the next order in the same section',
    (tester) async {
      final pending = Completer<http.Response>();
      final first = _order(_Flow.ride);
      final second = _order(_Flow.ride, id: 'order-2');
      read = (request) => _json({
        'order': request.url.path.endsWith('order-1') ? first : second,
      });
      write = (_, _) => pending.future;
      var saved = 0;
      await api.login('A', 'qa');
      await _section(
        tester,
        CustomerOrder.fromJson(first),
        onSaved: () => saved++,
      );
      await _tap(tester, find.byTooltip('Driver: 2 dari 5'));
      await _tap(tester, find.text('Kirim Rating'));
      expect(posts.single.$1, 'order-1');
      await _section(
        tester,
        CustomerOrder.fromJson(second),
        onSaved: () => saved++,
      );
      pending.complete(_ack('order-1', {'driver_score': 2}));
      await tester.pumpAndSettle();
      expect(saved, 0);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Kirim Rating'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets('preflight cannot send a draft to a different driver', (
    tester,
  ) async {
    final before = _order(_Flow.ride);
    final after = {...before, 'order_version': 6, 'driver_id': 'driver-2'};
    read = (_) => _json({'order': after});
    await api.login('A', 'qa');
    await _section(tester, CustomerOrder.fromJson(before));
    await _tap(tester, find.byTooltip('Driver: 4 dari 5'));
    await _tap(tester, find.text('Kirim Rating'));
    expect(
      find.text('Rating belum terkonfirmasi. Coba kirim lagi.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(posts, isEmpty);
  });

  testWidgets('U16 receipt stays close-only until COMPLETED', (tester) async {
    read = (_) => _json({'order': _order(_Flow.send)});
    var finished = 0;
    await api.login('A', 'qa');
    Future<void> receipt(String status) => tester.pumpWidget(
      MaterialApp(
        home: ShoppingReceiptView(
          orderId: 'order-1',
          orderStatus: status,
          onFinish: () => finished++,
        ),
      ),
    );
    await receipt('DELIVERED');
    expect(find.text('Lihat ringkasan selesai'), findsNothing);
    await _tap(tester, find.text('Tutup rincian'));
    expect(finished, 1);
    expect(reads, isEmpty);
    await receipt('COMPLETED');
    await _tap(tester, find.text('Lihat ringkasan selesai'));
    expect(find.text('Pesanan Selesai!'), findsOneWidget);
    expect(find.text('Kirim Rating'), findsOneWidget);
    await _tap(tester, find.text('Selesai'));
    expect(finished, 2);
    expect(posts, isEmpty);
  });

  test('rating API rejects empty, zero and non-completed submissions before any POST', () async {
    read = (_) => _json({
      'order': _order(_Flow.send, status: 'DELIVERED', payment: 'UNPAID'),
    });
    await api.login('A', 'qa');
    await expectLater(
      api.submitRating('order-1'),
      throwsA(isA<CustomerApiException>()),
    );
    await expectLater(
      api.submitRating('order-1', driverScore: 0),
      throwsA(isA<CustomerApiException>()),
    );
    expect(reads, isEmpty);
    await expectLater(
      api.submitRating('order-1', driverScore: 4),
      throwsA(isA<CustomerApiException>()),
    );
    expect(reads, ['/v1/orders/order-1']);
    expect(posts, isEmpty);
  });
}
