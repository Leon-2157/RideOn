import 'dart:convert';
import 'package:driver_app/models/order_model.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('OrderModel parses re_broadcast_count and last_broadcast_at', () {
    final model = OrderModel.fromJson({
      'id': 'ord-7b0bd5-uuid',
      'order_code': 'ORD-7B0BD5',
      'service_type': 'FLEX_FOOD',
      'status': 'SEARCHING_DRIVER',
      'payment_method': 'QRIS',
      'payment_status': 'PAID',
      'customer_name': 'Siti',
      'store_name': 'Warung Taufiq',
      'pickup_address': 'Jl Merdeka',
      'dropoff_address': 'Blang Pulo',
      'delivery_fee': 8000,
      'items_subtotal': 25000,
      'total_customer_pay': 33000,
      're_broadcast_count': 3,
      'last_broadcast_at': '2026-12-30T10:00:00Z',
    });

    expect(model.orderCode, 'ORD-7B0BD5');
    expect(model.isFlexFood, isTrue);
    expect(model.isSearchingDriver, isTrue);
    expect(model.reBroadcastCount, 3);
    expect(model.lastBroadcastAt, '2026-12-30T10:00:00Z');
  });

  test('getAvailableOrdersDetailed surfaces orders and has_active_order flag', () async {
    final mockClient = MockClient((req) async {
      expect(req.url.path, '/v1/orders');
      expect(req.url.queryParameters['status'], 'SEARCHING_DRIVER');
      expect(req.url.queryParameters['available'], 'true');
      return http.Response(
        jsonEncode({
          'orders': [
            {
              'id': 'ord-7b0bd5-uuid',
              'order_code': 'ORD-7B0BD5',
              'service_type': 'FLEX_FOOD',
              'status': 'SEARCHING_DRIVER',
              'pickup_address': 'Warung Taufiq',
              'dropoff_address': 'Unimal',
              'delivery_fee': 8000,
              'total_customer_pay': 33000,
              're_broadcast_count': 2,
            }
          ],
          'has_active_order': false,
          'is_verified': true,
        }),
        200,
      );
    });

    DriverApiService().resetForTest(client: mockClient);
    final res = await DriverApiService().getAvailableOrdersDetailed(vehicleType: 'MOTOR');

    expect(res.hasActiveOrder, isFalse);
    expect(res.isVerified, isTrue);
    expect(res.orders.length, 1);
    expect(res.orders.first.orderCode, 'ORD-7B0BD5');
    expect(res.orders.first.reBroadcastCount, 2);
  });

  test('getAvailableOrdersDetailed detects stuck active order flag', () async {
    final mockClient = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'orders': [],
          'has_active_order': true,
          'active_order_id': 'ord-active-1',
        }),
        200,
      );
    });

    DriverApiService().resetForTest(client: mockClient);
    final res = await DriverApiService().getAvailableOrdersDetailed();

    expect(res.hasActiveOrder, isTrue);
    expect(res.activeOrderId, 'ord-active-1');
    expect(res.orders, isEmpty);
  });
}
