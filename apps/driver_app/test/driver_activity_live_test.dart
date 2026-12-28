import 'dart:convert';

import 'package:driver_app/screens/activity/activity_list_screen.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DriverApiService().resetForTest();
  });

  tearDown(() {
    DriverApiService().resetForTest();
  });

  test('getDriverHistoryOrders fetches all driver orders without restricting status', () async {
    Uri? captured;
    final api = DriverApiService();
    api.resetForTest(
      client: MockClient((req) async {
        captured = req.url;
        return http.Response(
          jsonEncode({
            'orders': [
              {
                'id': 'o-1',
                'order_code': 'RD-001',
                'service_type': 'FLEX_FOOD',
                'status': 'DRIVER_ASSIGNED',
                'delivery_fee': 10000,
                'driver_net_earning': 8000,
                'created_at': '2026-12-28T10:00:00Z',
              }
            ]
          }),
          200,
        );
      }),
    );

    final orders = await api.getDriverHistoryOrders('drv-1');
    expect(captured?.path, '/v1/orders');
    expect(captured?.queryParameters['driver_id'], 'drv-1');
    expect(captured?.queryParameters.containsKey('status'), isFalse);
    expect(orders.length, 1);
    expect(orders.first.status, 'DRIVER_ASSIGNED');
  });

  testWidgets('ActivityListScreen displays active, completed, and cancelled orders with accurate badges and total', (tester) async {
    SharedPreferences.setMockInitialValues({
      'driver_jwt_token': 'jwt-drv',
      'driver_user_id': 'u-drv',
      'driver_profile_id': 'drv-1',
      'driver_user_name': 'Driver Test',
      'driver_user_status': 'ACTIVE',
      'driver_vehicle_type': 'MOTOR',
      'driver_vehicle_plate': 'BL 1234 AA',
    });

    final api = DriverApiService();
    api.resetForTest(
      client: MockClient((req) async {
        if (req.url.path == '/v1/orders') {
          return http.Response(
            jsonEncode({
              'orders': [
                {
                  'id': 'o-active',
                  'order_code': 'RD-ACTIVE',
                  'service_type': 'FLEX_FOOD',
                  'status': 'DRIVER_ASSIGNED',
                  'store_name': 'Fran Drink',
                  'pickup_address': 'Fran Drink',
                  'dropoff_address': 'Jl. Merdeka',
                  'delivery_fee': 12000,
                  'driver_net_earning': 10000,
                  'created_at': '2026-12-28T12:00:00Z',
                },
                {
                  'id': 'o-done',
                  'order_code': 'RD-DONE',
                  'service_type': 'FLEX_RIDE',
                  'status': 'COMPLETED',
                  'customer_name': 'Budi',
                  'pickup_address': 'A',
                  'dropoff_address': 'B',
                  'delivery_fee': 15000,
                  'driver_net_earning': 12000,
                  'created_at': '2026-12-28T11:00:00Z',
                },
                {
                  'id': 'o-cancel',
                  'order_code': 'RD-CANCEL',
                  'service_type': 'FLEX_SEND',
                  'status': 'CANCELLED',
                  'customer_name': 'Siti',
                  'pickup_address': 'C',
                  'dropoff_address': 'D',
                  'delivery_fee': 20000,
                  'driver_net_earning': 16000,
                  'created_at': '2026-12-28T10:00:00Z',
                },
              ]
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    await api.restoreSession();

    await tester.pumpWidget(const MaterialApp(home: ActivityListScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('RD-ACTIVE'), findsOneWidget);
    expect(find.text('Sedang Berjalan'), findsOneWidget);
    expect(find.text('RD-DONE'), findsOneWidget);
    expect(find.text('Selesai'), findsOneWidget);
    expect(find.text('RD-CANCEL'), findsOneWidget);
    expect(find.text('Dibatalkan'), findsOneWidget);

    // Header reflects completed vs active and sums ONLY completed order earning (12.000)
    expect(find.text('1 Selesai • 1 Berjalan'), findsOneWidget);
    expect(find.text('Rp 12.000'), findsOneWidget);
  });
}
