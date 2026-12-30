import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = true;
    CustomerApiService().resetForTest();
  });

  tearDown(() {
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  testWidgets('AktivitasScreen renders transaction list and receipt modal', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AktivitasScreen(),
      ),
    );

    expect(find.text('Semua'), findsOneWidget);
    expect(find.text('FlexRide'), findsWidgets);
    expect(find.text('Nasi Goreng Mas Fuad'), findsOneWidget);
    expect(find.text('Perjalanan Ojek Motor'), findsOneWidget);

    // Tap on first transaction to show receipt
    await tester.tap(find.text('Nasi Goreng Mas Fuad'));
    await tester.pumpAndSettle();

    expect(find.text('Rangkuman Aktivitas'), findsOneWidget);
  });

  testWidgets('ChatScreen renders driver info and sends message', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ChatScreen(),
      ),
    );

    expect(find.text('Fikri haykal (Driver)'), findsOneWidget);
    expect(find.text('Online ( Sedang di Toko )'), findsOneWidget);
    expect(find.text('Ketik pesan untuk driver...'), findsOneWidget);

    // Tap quick reply
    await tester.tap(find.text('Boleh mas, sekalian aja').first);
    await tester.pump();
  });

  testWidgets('FlexRideScreen performs location input and vehicle selection', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: FlexRideScreen(
          initialPickup: 'Kampus Unimal',
          initialDestination: 'Pasar Inpres',
        ),
      ),
    );

    expect(find.text('LOKASI JEMPUT'), findsOneWidget);
    expect(find.text('TUJUAN PERJALANAN'), findsOneWidget);
    expect(find.text('Alamat Favorit & Riwayat Cepat'), findsOneWidget);

    // Tap proceed to vehicles
    await tester.ensureVisible(find.text('Lanjut Pilih Kendaraan'));
    await tester.tap(find.text('Lanjut Pilih Kendaraan'));
    await tester.pumpAndSettle();

    expect(find.text('Flex Motor'), findsOneWidget);
    expect(find.text('Flex Mobil'), findsOneWidget);

    void expectPurpleIcons() {
      for (final icon in [Icons.two_wheeler_rounded, Icons.directions_car_rounded]) {
        final circle = find.ancestor(
          of: find.byIcon(icon),
          matching: find.byWidgetPredicate((widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).shape == BoxShape.circle),
        );
        final decoration = tester.widget<Container>(circle).decoration as BoxDecoration;
        expect(decoration.color, const Color(0xFF6B48FC));
      }
    }

    expectPurpleIcons();
    await tester.tap(find.text('Flex Mobil'));
    await tester.pumpAndSettle();
    expectPurpleIcons();
  });

  testWidgets('MainScreen switches to Aktivitas and Chat tabs', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MainScreen(),
      ),
    );

    // Tap on Aktivitas tab
    await tester.tap(find.text('Aktivitas'));
    await tester.pumpAndSettle();
    expect(find.byType(AktivitasScreen), findsOneWidget);

    // Tap on Chat tab
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
  });
}
