import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexfood/presentation/pages/food_detail_page.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';

void main() {
  final api = CustomerApiService();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const food = {
    'menuId': 'bihun',
    'title': 'Bihun Goreng',
    'desc': 'Bihun dengan bawang dan telur.',
    'resto': 'Tanyoe Corner',
    'priceInt': 12000,
    'rating': '4.7',
  };
  tearDown(() {
    CustomerApiService.enableLocalFallback = false;
    api.resetForTest();
  });
  testWidgets(
    'Uses restaurant logo and keeps store score separate when reviews are unavailable',
    (tester) async {
      api.resetForTest(
        client: MockClient((req) async {
          if (req.url.path == '/v1/stores') {
            return http.Response(
              jsonEncode({
                'stores': [
                  {'id': 'other', 'store_name': 'Other'},
                  {
                    'id': 'shop',
                    'store_name': 'Tanyoe Corner',
                    'logo_url': 'assets/restaurant-logo.png',
                    'avatar_url': 'assets/avatar.png',
                    'banner_url': 'assets/banner.png',
                    'rating_avg': 5,
                  },
                ],
              }),
              200,
            );
          }
          expect(req.url.path, '/v1/menus/reviews');
          return http.Response('404 page not found', 404);
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: FoodDetailPage(food: {...food, 'storeId': 'shop'}),
        ),
      );
      await tester.pumpAndSettle();
      final images = tester.widgetList<RideOnNetworkImage>(
        find.byType(RideOnNetworkImage),
      );
      expect(
        images.map((image) => image.imageUrl),
        contains('assets/restaurant-logo.png'),
      );
      expect(find.text('5.0'), findsOneWidget);
      expect(find.text('Ulasan menu belum tersedia.'), findsOneWidget);
      expect(find.text('Coba lagi'), findsNothing);
      expect(find.text('Checkout'), findsOneWidget);
    },
  );

  testWidgets(
    'Detail loads public order reviews and can retry on small screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int requests = 0;
      api.resetForTest(
        client: MockClient((req) async {
          expect(req.url.queryParameters['menu_id'], 'bihun');
          if (++requests == 1) return http.Response('{}', 503);
          return http.Response(
            jsonEncode({
              'count': 2,
              'average': 4.5,
              'reviews': [
                {'score': 4, 'comment': 'Enak sekali'},
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(home: FoodDetailPage(food: food)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rp 12.000'), findsOneWidget);
      expect(find.text('Bihun dengan bawang dan telur.'), findsOneWidget);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      expect(find.text('4.5'), findsOneWidget);
      expect(find.text('Enak sekali'), findsOneWidget);
      expect(find.text('Checkout'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Home selection opens details before customization and checkout',
    (tester) async {
      CustomerApiService.enableLocalFallback = true;
      await tester.pumpWidget(
        const MaterialApp(home: FlexFoodScreen(initialFood: food)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Detail Menu'), findsOneWidget);
      expect(find.textContaining('Konfirmasi Pesanan'), findsNothing);
      expect(find.textContaining('Belum ada penilaian'), findsOneWidget);
      await tester.tap(find.text('Checkout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Level 1 (Tidak Pedas)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Konfirmasi Pesanan'));
      await tester.tap(find.textContaining('Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Menu'), findsNothing);
      expect(find.text('Rincian Pembayaran'), findsOneWidget);
    },
  );
}
