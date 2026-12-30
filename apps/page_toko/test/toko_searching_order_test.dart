import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:page_toko/data/toko_state.dart';
import 'package:page_toko/models/store_model.dart';
import 'package:page_toko/models/store_order_model.dart';
import 'package:page_toko/screens/orders/toko_orders_screen.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TokoState.resetForTest();
    TokoApiService().clientOverride = null;
    await TokoApiService().logout();
  });

  test('StoreOrderModel maps unassigned SEARCHING_DRIVER to Mencari Kurir', () {
    final order = StoreOrderModel.fromJson({
      'id': 'ord-7b0bd5-uuid',
      'order_code': 'ORD-7B0BD5',
      'service_type': 'FLEX_FOOD',
      'status': 'SEARCHING_DRIVER',
      'payment_method': 'QRIS',
      'payment_status': 'PAID',
      'customer_name': 'Siti',
      'customer_phone': '081234',
      'driver_name': '',
      'dropoff_address': 'Blang Pulo',
      'items_subtotal': 25000,
      'delivery_fee': 8000,
      'total_customer_pay': 33000,
      'platform_commission_store': 1250,
      'created_at': '2026-12-30T10:00:00Z',
      'items': [
        {
          'id': 'it-1',
          'item_name': 'Nasi Goreng',
          'qty': 1,
          'unit_price': 25000,
          'subtotal': 25000,
        }
      ],
    });

    final map = order.toScreenMap();
    expect(map['tab'], 'diproses');
    expect(map['status'], 'Mencari Kurir');
    expect(map['driverStatus'], 'Pesanan Siap — Sedang Mencari Kurir Terdekat');
  });

  testWidgets(
      'OrderDetailScreen shows Cari Ulang Kurir and Batalkan Pesanan for SEARCHING_DRIVER without driver',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var rebroadcastCalled = false;
    var cancelCalled = false;

    final mockClient = MockClient((req) async {
      if (req.url.path == '/v1/orders/ord-7b0bd5-uuid/rebroadcast') {
        rebroadcastCalled = true;
        return http.Response(
          jsonEncode({
            'ok': true,
            'id': 'ord-7b0bd5-uuid',
            'status': 'SEARCHING_DRIVER',
            'eligible_drivers_count': 2,
            're_broadcast_count': 2,
          }),
          200,
        );
      }
      if (req.url.path == '/v1/orders/ord-7b0bd5-uuid/store-cancel') {
        cancelCalled = true;
        return http.Response(
          jsonEncode({
            'ok': true,
            'id': 'ord-7b0bd5-uuid',
            'status': 'CANCELLED',
            'payment_status': 'REFUNDED',
            'refunded': true,
          }),
          200,
        );
      }
      if (req.url.path == '/v1/orders') {
        return http.Response(jsonEncode({'orders': []}), 200);
      }
      return http.Response('{}', 200);
    });

    TokoApiService().clientOverride = mockClient;
    await TokoApiService().saveSession(
      'test-jwt-token',
      const StoreUser(
        id: 'store-u-1',
        name: 'Taufiq',
        email: 'toko@rideon.my.id',
        phone: '081234',
        role: 'STORE',
        status: 'ACTIVE',
        avatarUrl: '',
        store: StoreProfile(
          id: 'store-1',
          storeName: 'Warung Taufiq',
          category: 'Kuliner',
          description: '',
          address: 'Jl Merdeka',
          lat: 5.20,
          lng: 97.06,
          isOpen: true,
          openTime: '08:00',
          closeTime: '22:00',
          ratingAvg: 4.8,
          walletBalance: 100000,
        ),
      ),
    );
    TokoState.storeId = 'store-1';

    final searchingOrder = StoreOrderModel.fromJson({
      'id': 'ord-7b0bd5-uuid',
      'order_code': 'ORD-7B0BD5',
      'service_type': 'FLEX_FOOD',
      'status': 'SEARCHING_DRIVER',
      'payment_method': 'QRIS',
      'payment_status': 'PAID',
      'customer_name': 'Siti',
      'customer_phone': '081234',
      'driver_name': '',
      'dropoff_address': 'Blang Pulo',
      'items_subtotal': 25000,
      'delivery_fee': 8000,
      'total_customer_pay': 33000,
      'platform_commission_store': 1250,
      'created_at': '2026-12-30T10:00:00Z',
      'items': [
        {
          'id': 'it-1',
          'item_name': 'Nasi Goreng',
          'qty': 1,
          'unit_price': 25000,
          'subtotal': 25000,
        }
      ],
    }).toScreenMap();

    TokoState.orders.value = [searchingOrder];

    await tester.pumpWidget(
      MaterialApp(
        home: OrderDetailScreen(order: searchingOrder),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Pesanan Siap — Sedang Mencari Kurir Terdekat'),
      findsAtLeastNWidgets(1),
    );
    final rebroadcastBtn = find.byKey(const Key('btn_rebroadcast_courier'));
    final cancelBtn = find.byKey(const Key('btn_cancel_searching_order'));
    expect(rebroadcastBtn, findsOneWidget);
    expect(cancelBtn, findsOneWidget);

    await tester.ensureVisible(rebroadcastBtn);
    await tester.tap(rebroadcastBtn);
    await tester.pumpAndSettle();
    expect(rebroadcastCalled, isTrue);

    await tester.ensureVisible(cancelBtn);
    await tester.tap(cancelBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ya, Batalkan'));
    await tester.pumpAndSettle();
    expect(cancelCalled, isTrue);
  });
}
