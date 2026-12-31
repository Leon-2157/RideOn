import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/features/home/presentation/modules/map/home_map.dart';
import 'package:rideon/features/home/presentation/modules/map/named_pin.dart';

void main() {
  testWidgets('Only open stores appear on compact home map', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = CustomerApiService();
    api.resetForTest(
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({
            'stores': [
              {
                'id': 'a',
                'store_name': 'Tanyoe Corner',
                'is_open': true,
                'lat': 5.21,
                'lng': 97.04,
              },
              {
                'id': 'b',
                'store_name': 'Tutup',
                'is_open': false,
                'lat': 5.22,
                'lng': 97.05,
              },
              {
                'id': 'c',
                'store_name': 'Kopi',
                'is_open': true,
                'lat': 5.23,
                'lng': 97.05,
              },
            ],
          }),
          200,
        ),
      ),
    );
    addTearDown(() => api.resetForTest());
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: HomeMap(active: true, loggedIn: false),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tanyoe Corner'), findsOneWidget);
    expect(find.text('Kopi'), findsOneWidget);
    expect(find.text('Tutup'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  test('Only reveal assigned drivers of current customer while active', () {
    CustomerOrder order(String status) => CustomerOrder(
      id: 'a',
      customerId: 'c',
      status: status,
      serviceType: 'FLEX_FOOD',
      driverId: 'd',
      driverName: 'Joni',
    );
    for (final status in [
      'DRIVER_ASSIGNED',
      'DRIVER_AT_PICKUP',
      'IN_TRANSIT',
    ]) {
      expect(assignedDrivers([order(status)], 'c'), {'d': 'Joni'});
      expect(assignedDrivers([order(status)], 'other'), isEmpty);
      expect(assignedDrivers([order(status)], null), isEmpty);
    }
    for (final status in [
      'CANCELLED',
      'DELIVERED',
      'COMPLETED',
      'SEARCHING_DRIVER',
    ]) {
      expect(assignedDrivers([order(status)], 'c'), isEmpty);
    }
  });
  test('Reject invalid, stale and offline GPS', () {
    final now = DateTime.now();
    final data = {
      'driver_id': 'd',
      'lat': 5.2,
      'lng': 97.1,
      'is_online': true,
      'updated_at': now.millisecondsSinceEpoch,
    };
    expect(livePoint(data, 'd', now), const LatLng(5.2, 97.1));
    expect(livePoint(data, 'e', now), isNull);
    expect(livePoint(data, 'd', now.add(const Duration(minutes: 2))), isNull);
    expect(livePoint({...data, 'is_online': false}, 'd', now), isNull);
    expect(livePoint({...data, 'lat': 91}, 'd', now), isNull);
  });
  testWidgets('Long labels stay within pin bounds at large text scale', (
    tester,
  ) async {
    for (final driver in [true, false]) {
      const name = 'Tanyoe Corner dengan nama yang panjang';
      final pin = namedPin(
        point: const LatLng(5, 97),
        name: name,
        driver: driver,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Center(
              child: SizedBox(
                width: pin.width,
                height: pin.height,
                child: pin.child,
              ),
            ),
          ),
        ),
      );
      expect(find.text(name), findsOneWidget);
      expect(
        find.byIcon(driver ? Icons.delivery_dining : Icons.storefront),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });
}
