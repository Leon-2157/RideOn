import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/order_tracking_state.dart';

void main() {
  final now = DateTime.utc(2026, 12, 18, 12);
  CustomerOrder order({
    String driver = 'driverA',
    int version = 4,
    String status = 'IN_TRANSIT',
    String customer = 'ownerA',
  }) => CustomerOrder.fromJson({
    'id': 'ride',
    'customer_id': customer,
    'driver_id': driver,
    'status': status,
    'order_version': version,
  });
  Map<String, dynamic> snapshot({
    String driver = 'driverA',
    int version = 4,
    String presence = 'ONLINE',
    String customer = 'ownerA',
    int age = 12,
    String status = 'IN_TRANSIT',
  }) => {
    'order_id': 'ride',
    'customer_id': customer,
    'driver_id': driver,
    'order_version': version,
    'status': status,
    'server_time': now.toIso8601String(),
    'presence': presence,
    'presence_expires_at': now
        .add(const Duration(seconds: 30))
        .toIso8601String(),
    'location': {
      'lat': 5.12,
      'lng': 97.14,
      'observed_at': now.subtract(Duration(seconds: age)).toIso8601String(),
      'expires_at': now.add(const Duration(seconds: 20)).toIso8601String(),
    },
  };

  test('Event RTDB telat, order lain, driver salah atau beda akun tidak membangunkan REST', () {
    final state = OrderTrackingState()..bind(order());
    final base = {
      'order_id': 'ride',
      'customer_id': 'ownerA',
      'driver_id': 'driverA',
      'order_version': 4,
      'emitted_at': now.millisecondsSinceEpoch,
    };
    expect(
      state.wakeFor({...base, 'order_version': 3}, 'ownerA', 'ride', now),
      isFalse,
    );
    expect(
      state.wakeFor({...base, 'driver_id': 'driverB'}, 'ownerA', 'ride', now),
      isFalse,
    );
    expect(
      state.wakeFor({...base, 'order_id': 'other'}, 'ownerA', 'ride', now),
      isFalse,
    );
    expect(state.wakeFor(base, 'ownerB', 'ride', now), isFalse);
    expect(state.wakeFor(base, 'ownerA', 'ride', now), isTrue);
    expect(state.wakeFor(base, 'ownerA', 'ride', now), isFalse);
    expect(state.fix, isNull);
  });

  test(
    'GPS kedaluwarsa walau status order tetap sama atau respons terlambat',
    () {
      final state = OrderTrackingState()..bind(order());
      expect(
        state.accept(snapshot(), 'ownerA', const Duration(seconds: 3)),
        const Duration(seconds: 17),
      );
      expect(state.fix?.lat, 5.12);
      expect(
        state.accept(snapshot(), 'ownerA', const Duration(seconds: 21)),
        Duration.zero,
      );
      expect(state.fix, isNull);
      expect(
        state.accept(snapshot(age: 121), 'ownerA', Duration.zero),
        Duration.zero,
      );
      expect(state.fix, isNull);
      expect(
        state.accept(snapshot(presence: 'OFFLINE'), 'ownerA', Duration.zero),
        Duration.zero,
      );
      expect(state.fix, isNull);
    },
  );

  testWidgets(
    'Marker Food hilang saat waktu berlaku GPS habis, tanpa event baru',
    (tester) async {
      final api = CustomerApiService();
      CustomerApiService.enableLocalFallback = false;
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'user': {'id': 'ownerA', 'name': 'Sesi QA'},
          'token': 'synthetic-gps',
        }),
      });
      api.resetForTest(
        client: MockClient((r) async {
          if (r.url.path == '/v1/orders/ride/tracking') {
            final data = snapshot();
            (data['location'] as Map)['expires_at'] = now
                .add(const Duration(seconds: 2))
                .toIso8601String();
            return http.Response(jsonEncode(data), 200);
          }
          final detail = order().toJson()..['service_type'] = 'FLEX_FOOD';
          return http.Response(jsonEncode({'order': detail}), 200);
        }),
      );
      addTearDown(api.resetForTest);
      await api.restoreSession();
      await tester.pumpWidget(
        MaterialApp(
          home: FoodTrackingView(
            orderId: 'ride',
            onBack: () {},
            onFinish: () {},
          ),
        ),
      );
      await tester.pump();
      expect(
        find.textContaining('GPS driver: 5.12000, 97.14000'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('GPS driver:'), findsNothing);
      expect(find.text('Lokasi GPS driver kedaluwarsa.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'Driver dan akun baru tidak mewarisi titik atau respons yang tertunda',
    () {
      final state = OrderTrackingState()..bind(order());
      expect(state.accept(snapshot(), 'ownerA', Duration.zero), isNotNull);
      state.bind(order(driver: 'driverB', version: 5));
      expect(state.fix, isNull);
      expect(state.accept(snapshot(), 'ownerA', Duration.zero), isNull);
      expect(
        state.accept(
          snapshot(driver: 'driverB', version: 5),
          'ownerA',
          Duration.zero,
        ),
        isNotNull,
      );
      state.bind(order(customer: 'ownerB', driver: 'driverB', version: 5));
      expect(state.fix, isNull);
      expect(
        state.accept(
          snapshot(driver: 'driverB', version: 5),
          'ownerB',
          Duration.zero,
        ),
        isNull,
      );
      state.bind(order(customer: 'ownerB', version: 6, status: 'CANCELLED'));
      expect(
        state.accept(
          snapshot(customer: 'ownerB', version: 6, status: 'CANCELLED'),
          'ownerB',
          Duration.zero,
        ),
        isNull,
      );
    },
  );
}
