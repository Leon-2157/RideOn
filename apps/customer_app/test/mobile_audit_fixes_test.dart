import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_summary_cards.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';
import 'package:rideon/features/wallet/presentation/pages/dompet_screen.dart';

void main() {
  setUp(() {
    CustomerApiService.enableLocalFallback = true;
  });

  testWidgets('DompetScreen filter chips fit cleanly on 360dp width',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: DompetScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Semua'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
  });

  testWidgets('DompetScreen disables withdraw submit button when balance is 0',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: DompetScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tarik Saldo'));
    await tester.pumpAndSettle();

    expect(
      find.text('Minimal saldo untuk penarikan adalah Rp 10.000.'),
      findsOneWidget,
    );
    final btn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Ajukan Tarik Saldo'),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('MainScreen system back on non-home tab switches to Beranda',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MainScreen(initialIndex: 2, isLoggedIn: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saldo Aktif RideOn'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('FlexRide'), findsOneWidget);
  });

  test('OsmNominatimService.searchPlaces respects maxDistanceKm filter',
      () async {
    Uri? capturedUri;
    final service = OsmNominatimService(
      httpGetOverride: (uri) async {
        capturedUri = uri;
        return jsonEncode([
          {
            'place_id': 1,
            'lat': '5.2050',
            'lon': '97.0640',
            'display_name': 'Mie Aceh Dekat, Lhokseumawe, Aceh',
            'type': 'restaurant',
          },
          {
            'place_id': 2,
            'lat': '-7.9770',
            'lon': '112.6340',
            'display_name': 'Mie Gacoan, Kota Malang, Jawa Timur',
            'type': 'restaurant',
          },
        ]);
      },
    );

    final results = await service.searchPlaces(
      'Mie',
      nearLat: 5.2041,
      nearLng: 97.0638,
      maxDistanceKm: 80,
    );

    expect(capturedUri?.queryParameters['bounded'], '1');
    expect(results.length, 1);
    expect(results.first.title, contains('Mie Aceh Dekat'));
  });

  testWidgets(
      'CheckoutAddressCard separates label and long address without broken parentheses',
      (tester) async {
    const longAddress =
        'Tambonbaroh, Kecamatan Dewantara, Kabupaten Aceh Utara, Aceh 24354';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CheckoutAddressCard(
            deliveryLabel: 'Lokasi Saat Ini',
            deliveryAddress: longAddress,
            deliveryNotes: '-',
            onChangeAddressTap: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Diantar ke: Lokasi Saat Ini'), findsOneWidget);
    expect(find.text(longAddress), findsOneWidget);
    expect(find.textContaining('Lokasi Saat Ini ('), findsNothing);
  });

  testWidgets(
      'FlexFoodScreen system back from checkout returns to grid inside route',
      (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const FlexFoodScreen(
                        initialState: FlexFoodState.checkout,
                      ),
                    ),
                  );
                },
                child: const Text('Buka FlexFood'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka FlexFood'));
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi Pesanan'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('FlexFood'), findsOneWidget);
    expect(find.text('Buka FlexFood'), findsNothing);
  });

  testWidgets('BerandaScreen switches status bar icons to dark on scroll',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BerandaScreen(),
      ),
    );
    await tester.pumpAndSettle();

    AnnotatedRegion<SystemUiOverlayStyle> region = tester.widget(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();

    region = tester.widget(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.dark);
  });
}
