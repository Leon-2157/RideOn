import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> order(
  String id, {
  String service = 'RIDE_MOTOR',
  String status = 'COMPLETED',
  String owner = 'owner-A',
}) => {
  'id': id,
  'order_code': 'QA-$id',
  'service_type': service,
  'status': status,
  'customer_id': owner,
  'payment_method': 'CASH',
  'payment_status': status == 'COMPLETED' ? 'PAID' : 'UNPAID',
  'order_version': 3,
  'created_at': '2026-12-18T08:00:00Z',
  'driver_id': 'drv-A',
  'driver_name': 'Driver saat transaksi',
  'pickup_address': 'Lokasi jemput arsip',
  'dropoff_address': 'Tujuan arsip $id',
  'pickup_lat': 5.1,
  'pickup_lng': 97.1,
  'dropoff_lat': 5.2,
  'dropoff_lng': 97.2,
  'delivery_fee': 10000,
  'app_service_fee': 1000,
  'total_customer_pay': 11000,
};

http.Response reply(Map<String, dynamic> data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);
http.Response page([
  List<Map<String, dynamic>> rows = const [],
  String? cursor,
]) => reply({'orders': rows, 'next_cursor': cursor});

void main() {
  final api = CustomerApiService();
  late Future<http.Response> Function(http.Request) serve;

  Future<void> start() async {
    SharedPreferences.setMockInitialValues({
      CustomerApiService.sessionKey: jsonEncode({
        'token': 'token-A',
        'user': {'id': 'owner-A', 'name': 'Customer QA'},
      }),
    });
    api.resetForTest(
      client: MockClient((request) async {
        if (request.url.path == '/v1/auth/login') {
          return reply({
            'token': 'token-B',
            'user': {'id': 'owner-B', 'name': 'Customer B'},
          });
        }
        if (request.url.path == '/v1/orders' &&
            request.url.queryParameters['active'] == 'true') {
          return serve(request);
        }
        return serve(request);
      }),
    );
    await api.restoreSession();
  }

  setUp(() {
    CustomerApiService.enableLocalFallback = false;
    serve = (r) async => r.url.queryParameters['history'] == 'true'
        ? page()
        : reply({'orders': []});
  });
  tearDown(api.resetForTest);

  testWidgets(
    'QA-08: kosong, gagal, perlu masuk, dan sesi kedaluwarsa berbeda',
    (tester) async {
      await start();
      int tries = 0;
      serve = (r) async => r.url.queryParameters['history'] != 'true'
          ? reply({'orders': []})
          : ++tries == 1
          ? reply({'error': 'QA unavailable'}, 503)
          : page();
      await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Gagal memuat pesanan. Coba lagi'), findsOneWidget);
      expect(find.text('Belum ada riwayat pesanan'), findsNothing);
      await tester.tap(find.text('Gagal memuat pesanan. Coba lagi'));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada riwayat pesanan'), findsOneWidget);
      serve = (r) async => r.url.queryParameters['history'] == 'true'
          ? reply({'error': 'expired'}, 401)
          : reply({'orders': []});
      await tester.pumpWidget(
        const MaterialApp(home: AktivitasScreen(refreshTick: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sesi berakhir. Masuk kembali.'), findsOneWidget);
      expect(find.text('Belum ada riwayat pesanan'), findsNothing);
      expect(api.hasSession, isFalse);
      await tester.pumpWidget(
        const MaterialApp(home: AktivitasScreen(key: ValueKey('guest'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Masuk untuk melihat aktivitas.'), findsOneWidget);
    },
  );

  testWidgets(
    'Halaman berikut gagal lalu retry dengan cursor sama; filter mereset cursor',
    (tester) async {
      await start();
      final requests = <Map<String, String>>[];
      int nextReads = 0;
      serve = (r) async {
        final q = r.url.queryParameters;
        if (q['history'] != 'true') return reply({'orders': []});
        requests.add(q);
        if (q['scope'] == 'ACTIVE') {
          return page();
        }
        if (q['service'] == 'FLEX_FOOD') {
          return page([order('food', service: 'FLEX_FOOD')]);
        }
        if (q['cursor'] == 'opaque-next') {
          return ++nextReads == 1 ? reply({}, 503) : page([order('older')]);
        }
        return page(
          List.generate(20, (i) => order('history-$i')),
          'opaque-next',
        );
      };
      await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
      await tester.pumpAndSettle();
      final list = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final next = find.byKey(const Key('activity-next'));
      await tester.scrollUntilVisible(next, 460, scrollable: list);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Gagal memuat halaman. Coba lagi'), findsOneWidget);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(requests.where((q) => q['cursor'] == 'opaque-next'), hasLength(2));
      expect(find.textContaining('Tujuan arsip older'), findsOneWidget);
      await tester.tap(find.text('FlexFood'));
      await tester.pumpAndSettle();
      expect(requests.last['service'], 'FLEX_FOOD');
      expect(requests.last['cursor'], isNull);
      expect(next, findsNothing);
      expect(find.textContaining('Tujuan arsip food'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activity-scope')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sedang berjalan').last);
      // No terminal rows may appear in the active filter.
      await tester.pumpAndSettle();
      expect(requests.last['scope'], 'ACTIVE');
      expect(find.text('Tidak ada pesanan berjalan'), findsOneWidget);
      expect(find.textContaining('Tujuan arsip food'), findsNothing);
    },
  );

  testWidgets('Halaman terlambat milik A tidak mengganti hasil akun B', (
    tester,
  ) async {
    await start();
    final delayed = Completer<http.Response>();
    serve = (r) async {
      if (r.url.queryParameters['history'] != 'true') {
        return reply({'orders': []});
      }
      return r.headers['authorization'] == 'Bearer token-A'
          ? delayed.future
          : page([order('only-B', owner: 'owner-B')]);
    };
    await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
    await tester.pump();
    await api.login('owner-B', 'qa');
    await tester.pumpAndSettle();
    expect(find.textContaining('Tujuan arsip only-B'), findsOneWidget);
    delayed.complete(page([order('only-A')]));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tujuan arsip only-A'), findsNothing);
  });

  for (final (service, screen) in [
    ('FLEX_FOOD', FoodTrackingView),
    ('RIDE_MOTOR', FlexRideScreen),
    ('FLEX_SEND', FlexSendScreen),
  ]) {
    testWidgets(
      'Aktivitas melanjutkan $service dengan ID yang sama tanpa POST',
      (tester) async {
        await start();
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final active = order('resumed', service: service, status: 'IN_TRANSIT');
        final posts = <Uri>[];
        final details = <String>[];
        serve = (r) async {
          if (r.method == 'POST') {
            posts.add(r.url);
            return reply({}, 500);
          }
          if (r.url.path == '/v1/orders/resumed') {
            details.add(r.url.path);
            return reply({'order': active});
          }
          if (r.url.path == '/v1/orders/resumed/tracking') {
            return reply({
              'order_id': 'resumed',
              'customer_id': 'owner-A',
              'driver_id': 'drv-A',
              'order_version': 3,
              'status': 'IN_TRANSIT',
              'server_time': '2026-12-18T08:00:00Z',
              'presence': 'OFFLINE',
            });
          }
          if (r.url.queryParameters['active'] == 'true') {
            return reply({
              'orders': [active],
            });
          }
          if (r.url.queryParameters['history'] == 'true') return reply({}, 503);
          return reply({'favorites': []});
        };
        await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lanjutkan pesanan • IN_TRANSIT'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lanjutkan pelacakan'));
        await tester.pumpAndSettle();
        expect(find.byType(screen), findsOneWidget);
        expect(details.toSet(), {'/v1/orders/resumed'});
        expect(posts, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('U06: struk memisahkan status order, metode, lunas dan refund', (
    tester,
  ) async {
    final variants = [
      (
        'CANCELLED',
        'PAID',
        'REVIEW',
        'Tercatat lunas',
        'memerlukan pemeriksaan',
      ),
      (
        'CANCELLED',
        'PAID',
        'PARTIAL_SIMULATED',
        'Tercatat lunas',
        'Sebagian tercatat. Tidak ada dana yang dikembalikan.',
      ),
      ('CANCELLED', 'UNPAID', null, 'Belum lunas', 'tidak tercatat'),
      ('CREATED', 'PENDING', null, 'Menunggu konfirmasi', 'tidak tercatat'),
      (
        'DELIVERED',
        'RECEIVED',
        null,
        'Diterima, menunggu konfirmasi pelunasan',
        'tidak tercatat',
      ),
      ('CREATED', 'REVIEW', null, 'Sedang ditinjau', 'tidak tercatat'),
      (
        'CREATED',
        'PAID',
        'SUCCESS_SIMULATED',
        'Konfirmasi tercatat. Tidak ada dana yang ditagihkan.',
        'Permintaan selesai. Tidak ada dana yang dikembalikan.',
      ),
    ];
    for (final (status, paid, refund, settlement, refundLabel) in variants) {
      final archived = CustomerOrder.fromJson({
        ...order('receipt', status: status),
        'payment_method': 'QRIS',
        'payment_status': paid,
        'refund_status': refund,
        if (refund == 'SUCCESS_SIMULATED')
          'payment_evidence': {
            'source': 'QRIS_INBOX',
            'received_amount': 11045,
            'unique_code': 45,
            'simulated': true,
          },
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityPaymentDetails(order: archived, paymentMethod: ''),
          ),
        ),
      );
      expect(find.text('Status pesanan'), findsOneWidget);
      expect(find.text(status), findsOneWidget);
      expect(find.text('Status pelunasan'), findsOneWidget);
      expect(find.text(settlement), findsOneWidget);
      expect(find.text(refundLabel), findsOneWidget);
      expect(find.text('QRIS'), findsOneWidget);
      if (refund == 'SUCCESS_SIMULATED') {
        expect(find.text('Nominal tercatat'), findsOneWidget);
        expect(find.text('Rp 11.045'), findsOneWidget);
      }
    }
  });

  testWidgets(
    'Struk memakai subtotal nol yang tersimpan dan rincian historis item',
    (tester) async {
      final archived = CustomerOrder.fromJson({
        ...order('food-receipt', service: 'FLEX_FOOD'),
        'items_subtotal': 0,
        'notes': 'Taruh di meja',
        'items': [
          {
            'item_name': 'Menu arsip',
            'qty': 2,
            'unit': 'buah',
            'unit_price': 2500,
            'subtotal': 0,
            'variant': 'Porsi kecil',
            'addons': ['Saos'],
            'notes': 'Tanpa cabai',
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityPaymentDetails(order: archived, paymentMethod: ''),
          ),
        ),
      );
      expect(find.text('2 buah Menu arsip'), findsOneWidget);
      expect(find.text('Rp 0'), findsNWidgets(2));
      expect(find.textContaining('Varian: Porsi kecil'), findsOneWidget);
      expect(find.textContaining('Tambahan: Saos'), findsOneWidget);
      expect(find.textContaining('Tanpa cabai'), findsOneWidget);
      expect(find.text('Catatan pesanan: Taruh di meja'), findsOneWidget);
    },
  );
}
