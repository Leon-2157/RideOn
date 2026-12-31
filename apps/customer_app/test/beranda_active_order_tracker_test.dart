import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/theme/app_theme.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:rideon/features/flexride/presentation/modules/driver_tracking/driver_tracking_sheet.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

MockClient _fastEmptyMockClient() {
  return MockClient((req) async {
    switch (req.url.path) {
      case '/v1/menus':
        return http.Response(jsonEncode({'menus': []}), 200);
      case '/v1/stores':
        return http.Response(jsonEncode({'stores': []}), 200);
      case '/v1/promotions':
        return http.Response(jsonEncode({'promotions': []}), 200);
      case '/v1/tourism':
        return http.Response(
          jsonEncode({'destinations': [], 'tourism': []}),
          200,
        );
      case '/v1/orders':
        return http.Response(jsonEncode({'orders': []}), 200);
      default:
        return http.Response('{}', 200);
    }
  });
}

void main() {
  const activeFoodOrder = CustomerOrder(
    id: 'ord-food-1',
    orderCode: 'FD-101',
    serviceType: 'FLEX_FOOD',
    status: 'IN_TRANSIT',
    storeName: 'Tanyoe Corner',
    driverId: 'drv-1',
    driverName: 'Joni Utama',
    driverPlate: 'BL 4521 AB',
    driverVehicleBrand: 'Honda Vario',
    pickupAddress: 'Tanyoe Corner, Krueng Geukueh',
    pickupLat: 5.2410,
    pickupLng: 97.0245,
    dropoffAddress: 'Kampus Unimal Bukit Indah',
    dropoffLat: 5.2215,
    dropoffLng: 97.0430,
    totalCustomerPay: 28000,
    items: [
      CustomerOrderItem(itemName: 'Mie Aceh', unitPrice: 15000, qty: 1),
      CustomerOrderItem(itemName: 'Es Teh', unitPrice: 5000, qty: 1),
    ],
  );

  const activeRideOrder = CustomerOrder(
    id: 'ord-ride-2',
    orderCode: 'RD-202',
    serviceType: 'RIDE_MOTOR',
    vehicleType: 'MOTOR',
    status: 'IN_TRANSIT',
    driverId: 'drv-2',
    driverName: 'Rahmat Hidayat',
    driverPlate: 'BL 8890 KL',
    driverVehicleBrand: 'Yamaha NMAX',
    pickupAddress: 'Taman Riyadhah',
    pickupLat: 5.1801,
    pickupLng: 97.1507,
    dropoffAddress: 'Stasiun Krueng Geukueh',
    dropoffLat: 5.2400,
    dropoffLng: 97.0200,
    totalCustomerPay: 16000,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest(client: _fastEmptyMockClient());
  });

  tearDown(() {
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  group('Beranda ActiveOrderTrackerSection Tests', () {
    testWidgets(
        'Hidden automatically when no active orders or only completed/cancelled orders exist',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BerandaScreen(
            useLiveOsmForActiveOrders: false,
            initialActiveOrders: [
              CustomerOrder(
                id: 'done-1',
                serviceType: 'FLEX_FOOD',
                status: 'COMPLETED',
              ),
              CustomerOrder(
                id: 'cancel-1',
                serviceType: 'RIDE_MOTOR',
                status: 'CANCELLED',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('beranda_active_order_section')),
        findsNothing,
      );
    });

    testWidgets(
        'Placed directly below FlexRide/FlexFood/FlexSend buttons and above Pilihan Terlaris without overflow on 360px & Dark Mode',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var coords = const {
        'drv-1': DriverLiveCoordinate(
          lat: 5.2350,
          lng: 97.0310,
          heading: 120.0,
        ),
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: BerandaScreen(
            useLiveOsmForActiveOrders: false,
            initialActiveOrders: const [activeFoodOrder],
            initialDriverCoordinates: coords,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final servicesFinder = find.byType(ServicesHeaderSection);
      final trackerFinder =
          find.byKey(const Key('beranda_active_order_section'));
      final foodSectionFinder = find.byType(PilihanTerlarisSection);

      expect(servicesFinder, findsOneWidget);
      expect(trackerFinder, findsOneWidget);
      expect(foodSectionFinder, findsOneWidget);

      final servicesRect = tester.getRect(servicesFinder);
      final trackerRect = tester.getRect(trackerFinder);
      final foodSectionRect = tester.getRect(foodSectionFinder);

      expect(trackerRect.top, greaterThanOrEqualTo(servicesRect.bottom - 1));
      expect(foodSectionRect.top, greaterThanOrEqualTo(trackerRect.bottom - 1));

      expect(find.text('Pengantaran Aktif'), findsOneWidget);
      expect(find.text('Sedang mengantar'), findsOneWidget);
      expect(find.text('Joni Utama'), findsOneWidget);
      expect(find.textContaining('Honda Vario • BL 4521 AB'), findsOneWidget);
      expect(find.text('Lacak'), findsOneWidget);

      // Update driver coordinate and ensure smooth animation settles cleanly
      coords = const {
        'drv-1': DriverLiveCoordinate(
          lat: 5.2280,
          lng: 97.0385,
          heading: 145.0,
        ),
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: BerandaScreen(
            useLiveOsmForActiveOrders: false,
            initialActiveOrders: const [activeFoodOrder],
            initialDriverCoordinates: coords,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Multi-order horizontal carousel swipes cleanly and auto-hides when orders finish',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      List<CustomerOrder> serverOrders = const [
        activeFoodOrder,
        activeRideOrder,
      ];
      int tick = 0;

      late StateSetter outerSetState;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return BerandaScreen(
                refreshTick: tick,
                useLiveOsmForActiveOrders: false,
                activeOrdersLoader: () async => serverOrders,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pengantaran Aktif (2)'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('Joni Utama'), findsOneWidget);

      // Swipe carousel horizontally to second active order
      await tester.drag(
        find.byKey(const Key('active_order_carousel_pageview')),
        const Offset(-340, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('2/2'), findsOneWidget);
      expect(find.text('Rahmat Hidayat'), findsOneWidget);
      expect(find.text('Dalam perjalanan'), findsOneWidget);

      // When all orders become COMPLETED, refreshing hides the tracker completely
      serverOrders = const [
        CustomerOrder(
          id: 'ord-food-1',
          serviceType: 'FLEX_FOOD',
          status: 'COMPLETED',
        ),
        CustomerOrder(
          id: 'ord-ride-2',
          serviceType: 'RIDE_MOTOR',
          status: 'DELIVERED',
        ),
      ];
      outerSetState(() => tick++);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('beranda_active_order_section')),
        findsNothing,
      );
    });

    testWidgets(
        'Tapping active FlexFood or FlexRide card opens full live tracking screen',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Tap FlexFood active order -> opens FoodTrackingView
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: const BerandaScreen(
            useLiveOsmForActiveOrders: false,
            initialActiveOrders: [activeFoodOrder],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('active_order_card_ord-food-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(FoodTrackingView), findsOneWidget);
      expect(find.text('Tanyoe Corner'), findsWidgets);

      // 2. Tap FlexRide active order -> opens DriverTrackingSheet
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: const BerandaScreen(
            useLiveOsmForActiveOrders: false,
            initialActiveOrders: [activeRideOrder],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('active_order_card_ord-ride-2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(DriverTrackingSheet), findsOneWidget);
      expect(find.text('Rahmat Hidayat'), findsWidgets);
    });
  });
}
