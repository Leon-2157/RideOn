import 'food_order_fixture.dart';
import 'dart:convert';
import 'package:driver_app/models/order_model.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:driver_app/widgets/driver_live_map.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:driver_app/screens/radar/radar_flex_food_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Halaman Radar FlexFood Driver Tests (Figma Spesifikasi)', () {
    testWidgets(
        'RadarFlexFoodScreen renders header, map, store, searching card, and bottom navbar',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            enableRadarAnimation: false,
            driverName: 'Joni utama',
            plateNumber: 'BK 4892 ABC',
          ),
        ),
      );

      // Verifikasi Header Driver & GPS SIAP
      expect(find.text('Joni utama'), findsOneWidget);
      expect(find.text('BK 4892 ABC'), findsOneWidget);
      expect(find.text('GPS SIAP'), findsOneWidget);

      // Verifikasi Status Switch Online
      expect(find.text('Status: Online'), findsOneWidget);
      expect(find.text('Geser tombol untuk off'), findsOneWidget);

      // Verifikasi lokasi toko
      expect(find.text('Waroeng Bamboe'), findsOneWidget);

      // Verifikasi Card Searching Floating Pill
      expect(find.text('Mencari orderan terbaik...'), findsOneWidget);

      // Verifikasi Bottom Navbar (4 Tabs)
      expect(find.text('Radar'), findsOneWidget);
      expect(find.text('Aktivitas'), findsOneWidget);
      expect(find.text('Dompet'), findsOneWidget);
      expect(find.text('chat'), findsOneWidget);
    });

    testWidgets(
        'Toggling switch changes driver status between Online and Offline',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            enableRadarAnimation: false,
          ),
        ),
      );

      expect(find.text('Status: Online'), findsOneWidget);

      // Switch ke Offline
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('Status: Offline'), findsOneWidget);
      expect(find.text('Geser tombol untuk on'), findsOneWidget);
      expect(
        find.text('Anda sedang Offline. Aktifkan status untuk bekerja.'),
        findsOneWidget,
      );

      // Switch kembali ke Online
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('Status: Online'), findsOneWidget);
    });

    testWidgets('FlexFood routes to store until server confirms cashier pickup',
        (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = {
        'id': 'food-1', 'status': 'DRIVER_ASSIGNED', 'service_type': 'FLEX_FOOD',
        'order_code': 'ORD-1', 'store_name': 'Tanyoe Corner',
        'pickup_lat': 5.1, 'pickup_lng': 97.1,
        'dropoff_lat': 5.2, 'dropoff_lng': 97.2,
        'dropoff_address': 'Alamat pelanggan',
      };
      SharedPreferences.setMockInitialValues({'driver_jwt_token':'test'});
      final api = DriverApiService();
      var offline = false;
      api.resetForTest(client: MockClient((req) async {
        expect(req.method, 'GET');
        if (offline) return http.Response('{}', 503);
        return http.Response(jsonEncode({'order': {...data, 'pickup_pin':'4958'}}), 200);
      }));
      addTearDown(() => api.resetForTest());
      await api.restoreSession();
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: RadarFlexFoodScreen(
          liveOrder: OrderModel.fromJson(data),
          enableRadarAnimation: false,
          initialOrderState: FlexFoodOrderState.pickupPin,
          onOpenMaps: (target) async => opened.add(target),
        ),
      ));
      await tester.pump();
      DriverLiveMap map() => tester.widget<DriverLiveMap>(find.byType(DriverLiveMap));
      expect(map().pickupLat, 5.1);
      expect(map().dropoffLat, isNull);
      expect(find.text('4958'), findsOneWidget);
      expect(find.byKey(const Key('btn_maps_delivering')), findsNothing);
      await tester.tap(find.byKey(const Key('btn_maps_resto')));
      expect(opened, ['5.1,97.1']);
      offline = true;
      await tester.pump(const Duration(seconds: 5));
      expect(map().dropoffLat, isNull);
      offline = false;
      data['status'] = 'IN_TRANSIT';
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(map().pickupLat, isNull);
      expect(map().dropoffLat, 5.2);
      expect(find.text('4958'), findsNothing);
      await tester.tap(find.byKey(const Key('btn_maps_delivering')));
      expect(opened, ['5.1,97.1','5.2,97.2']);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'Incoming order displays food order sheet and handles accept/reject flow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            enableRadarAnimation: false,
            initialOrderState: FlexFoodOrderState.incoming,
          ),
        ),
      );

      // Verifikasi Elemen Modal Sesuai Figma pemesanan makanan.png
      expect(find.text('ORDERAN BARU MASUK!'), findsOneWidget);
      expect(find.text('PESAN MAKANAN'), findsOneWidget);
      expect(find.text('16 Detik'), findsOneWidget);
      expect(find.text('Pendapatan Bersih'), findsOneWidget);
      expect(find.text('Rp 15.000'), findsOneWidget);
      expect(find.text('Non-Tunai (E-Wallet)'), findsOneWidget);
      expect(find.text('Waroeng Bamboe'), findsAtLeastNWidgets(1));
      expect(find.text('Jl. Dumai, ARUN No. 101 (Fikri)'), findsOneWidget);
      expect(find.text('Total Jarak Tempuh: 4.2 km Estimasi: 11 menit'),
          findsOneWidget);
      expect(find.text('SKIP>>'), findsOneWidget);
      expect(find.text('Terima Order Belanja'), findsOneWidget);

      // Tap Terima Order Belanja -> Menuju Konfirmasi PIN Kasir Toko
      await tester.tap(find.text('Terima Order Belanja'));
      await tester.pumpAndSettle();

      // Verifikasi Layar konfirmasi kode toko.png
      expect(find.text('TUNJUKKAN / SEBUTKAN PIN KE KASIR TOKO'),
          findsOneWidget);
      expect(find.text('4092'), findsOneWidget);
      expect(find.text('Kasir wajib memasukkan 4 angka ini sebelum diserahkan.'),
          findsOneWidget);
      expect(find.text('2x Nasi Goreng Spesial (1 pedas, 1 tidak)'),
          findsOneWidget);
      expect(find.text('1x Nasi Goreng telur (pedas )'), findsOneWidget);
      expect(find.text('ID : I2E4S68'), findsOneWidget);
      expect(
          find.text('Menunggu verifikasi PIN oleh kasir'),
          findsOneWidget);
    });

    testWidgets(
        'Complete food flow from PIN confirmation to Delivery and Completion Dialog',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            enableRadarAnimation: false,
            initialOrderState: FlexFoodOrderState.pickupPin,
          ),
        ),
      );

      // Verifikasi PIN Toko
      expect(find.text('4092'), findsOneWidget);

      expect(find.byKey(const Key('btn_maps_delivering')), findsNothing);
      // Reopening a verified order resumes delivery without a driver override.
      await tester.pumpWidget(const MaterialApp(
        home: RadarFlexFoodScreen(
          key: Key('verified'),
          liveOrder: foodOrder,
          enableRadarAnimation: false,
          initialOrderState: FlexFoodOrderState.delivering,
        ),
      ));
      await tester.pumpAndSettle();

      // Verifikasi Layar Pengantaran (pengataran.png)
      expect(find.text('Lokasi pengantaran'), findsOneWidget);
      expect(find.text('Jl. Dumai, ARUN No. 101 (Fikri)'), findsOneWidget);
      expect(
        find.text(
            'Setelah Customer mengkonfirmasi pesanan di terima otomatis bali ke radar.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.phone), findsOneWidget);
      expect(find.byIcon(Icons.chat_bubble), findsOneWidget);
      expect(find.text('SELESAIKAN PENGANTARAN'), findsOneWidget);

      // Tap Selesaikan Pengantaran -> Muncul Dialog Penyelesaian (iPhone 14 & 15 Pro - 20.png)
      await tester.tap(find.text('SELESAIKAN PENGANTARAN'));
      await tester.pumpAndSettle();

      expect(find.text('Selesaikan Orderan'), findsOneWidget);
      expect(
        find.text(
            'Barang telah diantarkan dengan selamat, tekan tombol selesai untuk kembali keradar dan mencari orderan baru.'),
        findsOneWidget,
      );
      expect(find.text('ID : I2E4S68'), findsOneWidget);
      expect(find.text('5 Okt 2026 13:02 WIB'), findsOneWidget);
      expect(find.text('Rp 15.000'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);

      // Tap Selesai -> Dialog tertutup, kembali ke searching
      await tester.tap(find.text('Selesai'));
      await tester.pumpAndSettle();

      expect(find.text('Mencari orderan terbaik...'), findsOneWidget);
      expect(find.text('Radar'), findsOneWidget);
    });

    testWidgets('Tapping Klik Maps on incoming and delivering state triggers onOpenMaps',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final List<String> openedMaps = [];

      // 1. Test incoming order Klik Maps
      await tester.pumpWidget(
        MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            key: const Key('screen_incoming'),
            enableRadarAnimation: false,
            initialOrderState: FlexFoodOrderState.incoming,
            onOpenMaps: (address) async {
              openedMaps.add(address);
            },
          ),
        ),
      );

      expect(find.byKey(const Key('btn_maps_resto')), findsOneWidget);
      expect(find.byKey(const Key('btn_maps_destination')), findsNothing);

      await tester.tap(find.byKey(const Key('btn_maps_resto')));
      await tester.pumpAndSettle();
      expect(openedMaps, contains('Waroeng Bamboe'));

      // 2. Test delivering state Klik Maps (sesuai screenshot user)
      openedMaps.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: RadarFlexFoodScreen(
            liveOrder: foodOrder,
            key: const Key('screen_delivering'),
            enableRadarAnimation: false,
            initialOrderState: FlexFoodOrderState.delivering,
            onOpenMaps: (address) async {
              openedMaps.add(address);
            },
          ),
        ),
      );

      expect(find.byKey(const Key('btn_maps_delivering')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_maps_delivering')));
      await tester.pumpAndSettle();
      expect(openedMaps, contains('Jl. Dumai, ARUN No. 101'));
    });
  });
}
