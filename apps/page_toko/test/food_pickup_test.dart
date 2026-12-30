import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:page_toko/screens/orders/toko_orders_screen.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Cashier enters the driver PIN and can retry a wrong PIN', (tester) async {
    SharedPreferences.setMockInitialValues({'toko_jwt_token': 'test'});
    final pins = <String>[];
    final api = TokoApiService();
    api.clientOverride = MockClient((request) async {
      expect(request.url.path, '/v1/orders/food-1/status');
      final data = jsonDecode(request.body);
      expect(data['status'], 'IN_TRANSIT');
      pins.add(data['pickup_pin']);
      return pins.last == '4958'
          ? http.Response('{"status":"IN_TRANSIT"}', 200)
          : http.Response('{"error":"PIN pengambilan salah"}', 400);
    });
    addTearDown(() => api.clientOverride = null);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      return TextButton(onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const OrderDetailScreen(order: {
          'apiId': 'food-1', 'id': 'ORD-1', 'tab': 'diproses',
          'rawStatus': 'DRIVER_ASSIGNED',
        })),
      ), child: const Text('Buka'));
    })));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(find.text('PIN Ambil Pesanan'), findsNothing);
    for (final pin in ['12', '1234', '4958']) {
      await tester.enterText(find.byType(TextField), pin);
      await tester.ensureVisible(find.text('Verifikasi PIN'));
      await tester.tap(find.text('Verifikasi PIN'));
      await tester.pumpAndSettle();
      if (pin == '12') expect(pins, isEmpty);
      if (pin == '1234') expect(find.text('PIN pengambilan salah'), findsOneWidget);
    }
    expect(pins, ['1234','4958']);
    expect(find.byType(OrderDetailScreen), findsNothing);
  });
}
