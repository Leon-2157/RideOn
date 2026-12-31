import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:page_toko/data/toko_state.dart';
import 'package:page_toko/models/store_order_model.dart';
import 'package:page_toko/screens/orders/store_driver_tracking.dart';
import 'package:page_toko/screens/home/toko_home_screen.dart';

void main() {
  final now = DateTime.now();
  Map<String, dynamic> fix(String id, double lat, {int age = 0}) => {
    'driver_id': id,
    'lat': lat,
    'lng': 97.06,
    'updated_at': now.subtract(Duration(seconds: age)).millisecondsSinceEpoch,
  };
  Map<String, dynamic> order(String status, {String driver = 'd'}) =>
      StoreOrderModel.fromJson({
        'id': 'food-1',
        'order_code': 'ORD-1',
        'status': status,
        'service_type': 'FLEX_FOOD',
        'driver_id': driver,
        'driver_name': 'Joni',
        'driver_vehicle_plate': 'BL 1234',
        'dropoff_lat': 5.23,
        'dropoff_lng': 97.07,
        'driver_location': fix(driver, 5.19, age: 70),
      }).toScreenMap();
  tearDown(() {
    TokoState.orders.value = [];
  });

  test('Only assigned, pickup and delivery orders are trackable', () {
    for (final s in [
      'WAITING_STORE_CONFIRM',
      'STORE_PREPARING',
      'SEARCHING_DRIVER',
      'DELIVERED',
      'COMPLETED',
      'CANCELLED',
    ]) {
      expect(canTrackDriver(order(s)), isFalse);
    }
    for (final s in ['DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT']) {
      expect(canTrackDriver(order(s)), isTrue);
    }
    expect(canTrackDriver(order('DRIVER_ASSIGNED', driver: '')), isFalse);
    expect(
      canTrackDriver(order('DRIVER_ASSIGNED')..['serviceType'] = 'FLEX_RIDE'),
      isFalse,
    );
  });
  test('Ignore other drivers, expired fixes, offline and impossible GPS', () {
    for (final data in [
      fix('other', 5),
      fix('d', 5, age: 301),
      fix('d', 95),
      fix('d', 5)..['is_online'] = false,
      fix('d', 0)..['lng'] = 0,
    ]) {
      expect(DriverFix.parse(data, 'd', now), isNull);
    }
    expect(
      DriverFix.parse(
        fix('d', 5)..['updated_at'] = now.toIso8601String(),
        'd',
        now,
      ),
      isNotNull,
    );
  });
  testWidgets('Home shows the active order and removes it on cancellation', (
    tester,
  ) async {
    TokoState.orders.value = [order('DRIVER_ASSIGNED')];
    await tester.pumpWidget(const MaterialApp(home: TokoHomeScreen()));
    expect(find.text('Pantau driver (1)'), findsOneWidget);
    expect(find.text('ORD-1 · Joni'), findsOneWidget);
    TokoState.orders.value = [order('CANCELLED')];
    await tester.pump();
    expect(find.byType(DriverTrackingButton), findsNothing);
  });
  testWidgets('Fallback GPS, movement, PIN, reassignment and completion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(340, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final a = StreamController<Object?>.broadcast(),
        b = StreamController<Object?>.broadcast();
    addTearDown(a.close);
    addTearDown(b.close);
    TokoState.orders.value = [order('DRIVER_ASSIGNED')];
    await tester.pumpWidget(
      MaterialApp(
        home: StoreDriverTracking(
          orderId: 'food-1',
          locations: (id) => id == 'd' ? a.stream : b.stream,
          tileLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    MarkerLayer layer() => tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(layer().markers.last.point.latitude, 5.19);
    expect(find.textContaining('Lokasi terakhir'), findsOneWidget);
    expect(find.textContaining('Menuju toko'), findsOneWidget);
    a.add(fix('d', 5.2));
    await tester.pumpAndSettle();
    expect(layer().markers.last.point.latitude, 5.2);
    TokoState.orders.value = [order('IN_TRANSIT')];
    await tester.pump();
    expect(layer().markers.first.point.latitude, 5.23);
    expect(layer().markers.last.point.latitude, 5.2);
    expect(find.textContaining('Menuju pelanggan'), findsOneWidget);
    TokoState.orders.value = [order('IN_TRANSIT', driver: 'other')];
    await tester.pump();
    expect(a.hasListener, isFalse);
    expect(b.hasListener, isTrue);
    expect(layer().markers.last.point.latitude, 5.19);
    TokoState.orders.value = [order('DELIVERED')];
    await tester.pump();
    expect(b.hasListener, isFalse);
    expect(find.byType(FlutterMap), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
