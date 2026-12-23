import 'send_pin_fixture.dart';
import 'payment_qa_fixture.dart';

import 'package:rideon/core/widgets/rideon_network_image.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/theme/app_theme.dart';
import 'package:rideon/core/widgets/order_account_guard.dart';
import 'package:rideon/core/widgets/promo_voucher_bar.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';
import 'package:rideon/features/chat/presentation/modules/conversation/quick_replies_bar.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:rideon/features/favorit/presentation/pages/favorit_screen.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/customization/food_customization_sheet.dart';
import 'package:rideon/features/flexfood/presentation/modules/food_grid/food_grid_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/leaderboard/top20_leaderboard_sheet.dart';
import 'package:rideon/features/flexfood/presentation/modules/restaurant/restaurant_view.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/modules/location_picker/location_picker_module.dart';
import 'package:rideon/features/flexride/presentation/modules/vehicle_selection/vehicle_selection_sheet.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/modules/form/place_picker_bottom_sheet.dart';
import 'package:rideon/features/flexsend/presentation/modules/form/shopping_form_view.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart';
import 'package:rideon/features/flexsend/presentation/modules/tracking/driver_found_view.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:rideon/features/home/presentation/pages/promo_detail_screen.dart';
import 'package:rideon/features/home/presentation/pages/wisata_detail_screen.dart';
import 'package:rideon/features/pengaturan/presentation/pages/pengaturan_akun_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Valid 1x1 transparent PNG in base64 for QrisMatrixImage decoding test.
const _kValid1x1PngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

MockClient _emptyLiveMockClient() {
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
      case '/v1/favorites':
        return http.Response(jsonEncode({'favorites': []}), 200);
      case '/v1/orders':
        return http.Response(jsonEncode({'orders': []}), 200);
      default:
        return http.Response('{}', 200);
    }
  });
}

const _activeBanku20 = {
  'id': 'promo-banku',
  'code': 'BANKU20',
  'title': 'Diskon 20% Banku City',
  'service_type': 'FLEX_FOOD',
  'store_id': 'store-banku',
  'store_name': 'Banku City Resto & Cafe',
  'is_active': true,
  'discount_type': 'PERCENTAGE',
  'discount_value': 20,
  'min_order_amount': 20000,
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest(client: _emptyLiveMockClient());
  });

  tearDown(() {
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  group('MenuCustomization & Dynamic FoodCustomizationSheet (Temuan E3)', () {
    test('parses valid drink/food JSON and handles null or malformed JSON safely', () {
      const drinkJson =
          '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}';
      final drinkCustom = MenuCustomization.tryParse(drinkJson);
      expect(drinkCustom, isNotNull);
      expect(drinkCustom!.hasVariantGroup, isTrue);
      expect(drinkCustom.variantGroup!.title, 'Variant');
      expect(drinkCustom.variantGroup!.options.map((e) => e.label), [
        'Original',
        'Less Sugar',
      ]);
      expect(drinkCustom.hasAddons, isFalse);

      expect(MenuCustomization.tryParse(null), isNull);
      expect(MenuCustomization.tryParse(''), isNull);
      expect(MenuCustomization.tryParse('{broken json'), isNull);
    });

    testWidgets(
      'renders Drink customization (Variant Original / Less Sugar, zero toppings)',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final notesCtrl = TextEditingController();
        addTearDown(notesCtrl.dispose);

        FoodCustomizationSelection? result;
        final drinkCustom = MenuCustomization.tryParse(
          '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showFoodCustomizationSheet(
                      context: context,
                      initialCartQuantity: 1,
                      kitchenNotesController: notesCtrl,
                      foodTitle: 'Es Kopi Susu Gula Aren',
                      foodDesc: 'Espresso arabika + susu segar + gula aren',
                      foodImage: 'assets/images/drink/image.png',
                      foodPrice: 15000,
                      customization: drinkCustom,
                      onConfirmDynamic: (sel) => result = sel,
                    );
                  },
                  child: const Text('OPEN_DRINK'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_DRINK'));
        await tester.pumpAndSettle();

        expect(find.text('Es Kopi Susu Gula Aren'), findsOneWidget);
        expect(find.textContaining('Variant'), findsWidgets);
        expect(find.text('Original'), findsOneWidget);
        expect(find.text('Less Sugar'), findsOneWidget);
        expect(find.textContaining('Tambahan Topping'), findsNothing);
        expect(find.textContaining('Tingkat Kepedasan'), findsNothing);

        await tester.tap(find.text('Less Sugar'));
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.selectedVariantLabel, 'Less Sugar');
        expect(result!.selectedAddons, isEmpty);
        expect(result!.totalPrice, 15000);
        expect(result!.composedNotes, contains('Variant: Less Sugar'));
      },
    );

    testWidgets(
      'renders Food customization (Tingkat Kepedasan + Tambahan Topping price calculation)',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final notesCtrl = TextEditingController();
        addTearDown(notesCtrl.dispose);

        FoodCustomizationSelection? result;
        final foodCustom = MenuCustomization.tryParse(
          '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Tidak Pedas","price":0},{"label":"Pedas Sedang","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk","price":2000}]}',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showFoodCustomizationSheet(
                      context: context,
                      initialCartQuantity: 1,
                      kitchenNotesController: notesCtrl,
                      foodTitle: 'Nasi Goreng Spesial',
                      foodPrice: 18000,
                      customization: foodCustom,
                      onConfirmDynamic: (sel) => result = sel,
                    );
                  },
                  child: const Text('OPEN_FOOD'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_FOOD'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tingkat Kepedasan'), findsWidgets);
        expect(find.textContaining('Tambahan Topping'), findsOneWidget);
        expect(find.text('Tambah Telur Dadar'), findsOneWidget);

        await tester.tap(find.text('Pedas Sedang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tambah Telur Dadar'));
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.selectedVariantLabel, 'Pedas Sedang');
        expect(result!.selectedAddons, ['Tambah Telur Dadar']);
        expect(result!.unitExtraPrice, 4000);
        expect(result!.totalPrice, 22000);
      },
    );

    testWidgets(
      'renders menu with null customization without blocking confirmation',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final notesCtrl = TextEditingController();
        addTearDown(notesCtrl.dispose);

        FoodCustomizationSelection? result;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showFoodCustomizationSheet(
                      context: context,
                      initialCartQuantity: 1,
                      kitchenNotesController: notesCtrl,
                      foodTitle: 'Air Mineral',
                      foodPrice: 5000,
                      customization: null,
                      onConfirmDynamic: (sel) => result = sel,
                    );
                  },
                  child: const Text('OPEN_PLAIN'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_PLAIN'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tingkat Kepedasan'), findsNothing);
        expect(find.textContaining('Tambahan Topping'), findsNothing);
        expect(find.textContaining('Variant'), findsNothing);

        await tester.tap(find.textContaining('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.totalPrice, 5000);
      },
    );
  });

  group('WisataDetailScreen, PromoDetailScreen & PromoVoucherBar (Temuan A2, A3)', () {
    testWidgets(
      'WisataDetailScreen renders destination and opens FlexRideScreen with destination prefilled',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const wisata = WisataItemModel(
          id: 'tour-u-1',
          title: 'Pantai Ujong Blang',
          subtitle: 'Pantai Favorit Lhokseumawe',
          locationLabel: 'Banda Sakti, Lhokseumawe',
          description: 'Pantai pasir indah dengan panorama matahari terbenam.',
          imageAsset: 'assets/images/wisata/gunung_rinjani.png',
          lat: 5.1972,
          lng: 97.1436,
        );

        await tester.pumpWidget(
          const MaterialApp(home: WisataDetailScreen(wisata: wisata)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pantai Ujong Blang'), findsOneWidget);
        expect(find.text('Banda Sakti, Lhokseumawe'), findsOneWidget);
        expect(
          find.text('Pantai pasir indah dengan panorama matahari terbenam.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Pesan FlexRide ke Tujuan Ini'));
        await tester.pumpAndSettle();

        expect(find.byType(FlexRideScreen), findsOneWidget);
        final destField = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Ketik tujuan perjalananmu...'),
        );
        expect(destField.controller?.text, 'Pantai Ujong Blang');
      },
    );

    testWidgets(
      'PromoDetailScreen links to the restaurant without promising a discount',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [_activeBanku20],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores/store-banku') {
              return http.Response(
                jsonEncode({
                  'store': {
                    'id': 'store-banku',
                    'store_name': 'Banku City Resto & Cafe',
                    'category': 'Restoran',
                    'address': 'Jl. Merdeka Lhokseumawe',
                    'is_open': true,
                    'rating_avg': 4.9,
                    'menus': [
                      {
                        'id': 'menu-kopi',
                        'store_id': 'store-banku',
                        'name': 'Es Kopi Susu Gula Aren',
                        'price': 15000,
                        'category': 'Minuman',
                        'photo_url': 'assets/images/drink/image.png',
                        'is_available': true,
                        'stock': 5,
                        'store_is_open': true,
                      },
                    ],
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        const promo = PromoItemModel(
          id: 'promo-banku',
          imageAsset: 'assets/images/promo/promo1.png',
          title: 'Diskon 20% Banku City',
          voucherCode: 'BANKU20',
          description: 'Berlaku khusus menu di Banku City Resto & Cafe.',
          serviceType: 'FLEX_FOOD',
          storeId: 'store-banku',
          storeName: 'Banku City Resto & Cafe',
          discountType: 'PERCENTAGE',
          discountValue: 20,
          minOrderAmount: 20000,
          maxDiscountAmount: 15000,
        );

        await tester.pumpWidget(
          const MaterialApp(home: PromoDetailScreen(promo: promo)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Diskon 20% Banku City'), findsOneWidget);
        expect(find.text('BANKU20'), findsOneWidget);
        expect(
          find.text('Lihat Banku City Resto & Cafe tanpa promo'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('btn_use_promo_now')));
        await tester.pumpAndSettle();

        expect(find.byType(RestaurantView), findsOneWidget);
        expect(find.text('Banku City Resto & Cafe'), findsWidgets);
        expect(find.text('Es Kopi Susu Gula Aren'), findsOneWidget);
      },
    );

    testWidgets('PromoVoucherBar applies and removes voucher code cleanly', (
      tester,
    ) async {
      String? applied;
      bool removed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PromoVoucherBar(
              serviceType: 'FLEX_FOOD',
              appliedCode: '',
              discountAmount: 0,
              onApplyCode: (code) => applied = code,
              onRemoveCode: () => removed = true,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'banku20');
      await tester.tap(find.text('Pakai'));
      await tester.pump();

      expect(applied, 'BANKU20');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PromoVoucherBar(
              serviceType: 'FLEX_FOOD',
              appliedCode: 'BANKU20',
              discountAmount: 5000,
              onApplyCode: (_) {},
              onRemoveCode: () => removed = true,
            ),
          ),
        ),
      );

      expect(find.text('Voucher BANKU20 aktif'), findsOneWidget);
      expect(find.text('Hemat Rp 5.000'), findsOneWidget);

      await tester.tap(find.byTooltip('Hapus promo'));
      await tester.pump();
      expect(removed, isTrue);
    });
  });

  group('QrisMatrixImage & UserAvatar (Temuan H1, A5)', () {
    testWidgets(
      'QrisMatrixImage renders Image.memory for PNG base64, CustomPaint for SVG, and honest loading otherwise',
      (tester) async {
        // 1. PNG base64
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: QrisMatrixImage(qrPngBase64: _kValid1x1PngBase64),
            ),
          ),
        );
        expect(find.byType(Image), findsOneWidget);

        // 2. SVG fallback
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: QrisMatrixImage(
                qrSvg: '<svg viewBox="0 0 21 21"><path d="M0 0h1v1h-1z M1 1h1v1h-1z"/></svg>',
              ),
            ),
          ),
        );
        expect(find.byType(CustomPaint), findsWidgets);

        // 3. Loading state (never fake QR icon)
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: QrisMatrixImage())),
        );
        expect(
          find.text('Menyiapkan kode QRIS dari server pembayaran...'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.qr_code_2_rounded), findsNothing);
      },
    );

    testWidgets(
      'UserAvatar resolves /uploads/ server path via network URL and renders initials fallback when empty',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: UserAvatar(
                photoUrl: '/uploads/customer_avatar/test.jpg',
                name: 'Cut Meutia',
              ),
            ),
          ),
        );
        final img = tester.widget<Image>(find.byType(Image));
        expect(img.image, isA<CustomerMediaImage>());
        expect(
          (img.image as CustomerMediaImage).url,
          endsWith('/uploads/customer_avatar/test.jpg'),
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: UserAvatar(photoUrl: '', name: 'Cut Meutia'),
            ),
          ),
        );
        expect(find.text('CM'), findsOneWidget);
      },
    );
  });

  group(
    'Zero-Hardcode Live Mode Empty States (enableLocalFallback == false)',
    () {
      testWidgets(
        'BerandaScreen shows honest empty states and zero hardcoded dummy data',
        (tester) async {
          tester.view.physicalSize = const Size(1080, 2400);
          tester.view.devicePixelRatio = 2.5;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: BerandaScreen())),
          );
          await tester.pumpAndSettle();

          expect(find.text('Bakso Urat'), findsNothing);
          expect(find.text('Gunung Rinjani'), findsNothing);
          expect(find.text('Belum ada promo aktif saat ini.'), findsOneWidget);
          expect(
            find.text('Belum ada menu kuliner tersedia saat ini.'),
            findsOneWidget,
          );
          expect(
            find.text('Belum ada rekomendasi wisata saat ini.'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'FavoritScreen, AktivitasScreen, ChatScreen, FlexSendScreen have zero dummy data in live mode',
        (tester) async {
          tester.view.physicalSize = const Size(1080, 2400);
          tester.view.devicePixelRatio = 2.5;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          // FavoritScreen
          await tester.pumpWidget(const MaterialApp(home: FavoritScreen()));
          await tester.pumpAndSettle();
          expect(find.text('Kebab Turki'), findsNothing);
          expect(find.text('Bakso Urat'), findsNothing);

          // AktivitasScreen
          await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
          await tester.pumpAndSettle();
          expect(find.text('Nasi Goreng Mas Fuad'), findsNothing);
          expect(find.text('Gufran Fadlurrahman'), findsNothing);

          // ChatScreen inbox
          await tester.pumpWidget(
            const MaterialApp(home: ChatScreen(initialShowDetail: false)),
          );
          await tester.pumpAndSettle();
          expect(find.text('CS AI RideOn 24/7'), findsOneWidget);
          expect(find.text('Pikri Haykal'), findsNothing);
          expect(find.text('Fikri haykal (Driver)'), findsNothing);

          // FlexSendScreen starts empty even if initialEmpty: false
          await tester.pumpWidget(
            const MaterialApp(home: FlexSendScreen(initialEmpty: false)),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Daging Sapi'), findsNothing);
          expect(
            find.textContaining('Pasar Tradisional Terdekat'),
            findsNothing,
          );
        },
      );

      testWidgets(
        'RangkumanAktivitasScreen hides ActivityLoyaltyCard in live mode and renders real CustomerOrder items, distance, and promo discount (Temuan C2, C3)',
        (tester) async {
          tester.view.physicalSize = const Size(1080, 2400);
          tester.view.devicePixelRatio = 2.5;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          const realOrder = CustomerOrder(
            id: 'ord-c3-1',
            orderCode: 'RO-2026-8899',
            customerId: 'u-receipt-qa',
            orderVersion: 3,
            serviceType: 'FLEX_FOOD',
            status: 'COMPLETED',
            paymentMethod: 'QRIS',
            paymentStatus: 'PAID',
            pickupAddress: 'Banku City Resto & Cafe, Bukit Indah',
            dropoffAddress: 'Kampus Unimal Blang Pulo',
            distanceKm: 2.4,
            itemsSubtotal: 15000,
            deliveryFee: 6000,
            appServiceFee: 2000,
            discountAmount: 3000,
            totalCustomerPay: 20000,
            promoCode: 'BANKU20',
            driverId: 'drv-201',
            driverName: 'Zulkifli Gampong Blang Pulo',
            driverPlate: 'BL 4512 N',
            driverVehicleBrand: 'Honda Beat Street Hitam',
            items: [
              CustomerOrderItem(
                itemName: 'Es Kopi Susu Gula Aren',
                unitPrice: 15000,
                qty: 1,
                subtotal: 15000,
                notes: 'Variant: Less Sugar • Kurangi es',
              ),
            ],
          );

          SharedPreferences.setMockInitialValues({
            CustomerApiService.sessionKey: jsonEncode({
              'token': 'receipt-qa',
              'user': {'id': 'u-receipt-qa', 'name': 'Customer QA'},
            }),
          });
          CustomerApiService().resetForTest(
            client: MockClient((request) async {
              return request.url.path == '/v1/orders/ord-c3-1'
                  ? http.Response(
                      jsonEncode({'order': realOrder.toJson()}),
                      200,
                    )
                  : http.Response('{}', 404);
            }),
          );
          await CustomerApiService().restoreSession();
          await tester.pumpWidget(
            MaterialApp(
              home: RangkumanAktivitasScreen(
                activity: const {
                  'id': 'ord-c3-1',
                  'service': 'FlexFood',
                  'metode': 'QRIS',
                },
                order: realOrder,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ActivityLoyaltyCard), findsNothing);
          expect(
            find.textContaining('NASI GORENG + TELUR MATA SAPI'),
            findsNothing,
          );
          expect(
            find.text('Driver: Zulkifli Gampong Blang Pulo'),
            findsOneWidget,
          );
          expect(
            find.text('Banku City Resto & Cafe, Bukit Indah'),
            findsOneWidget,
          );
          expect(find.text('Kampus Unimal Blang Pulo'), findsOneWidget);
          expect(find.textContaining('2.4 km'), findsOneWidget);
          expect(find.text('1x Es Kopi Susu Gula Aren'), findsOneWidget);
          expect(
            find.textContaining('Variant: Less Sugar • Kurangi es'),
            findsOneWidget,
          );
          expect(find.text('Diskon Promo (BANKU20)'), findsOneWidget);
          expect(find.text('-Rp 3.000'), findsOneWidget);
          expect(find.text('Rp 20.000'), findsWidgets);
        },
      );
    },
  );

  group('Account Settings, Google-User Adaptation & Restaurant Favorite Toggle (Temuan B2, I1, I2)', () {
    testWidgets(
      'PengaturanAkunScreen shows Pengguna RideOn in live mode without a nonfunctional theme choice',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(home: PengaturanAkunScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pengguna RideOn'), findsOneWidget);
        expect(find.text('Peter'), findsNothing);

        expect(find.text('Ubah Tema'), findsNothing);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('customer_theme_preference'), isNull);
      },
    );

    testWidgets(
      'KeamananAkunScreen and AlamatEmailScreen hide current password field when hasPasswordOverride is false',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(
            home: KeamananAkunScreen(hasPasswordOverride: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('field_old_password')), findsNothing);
        expect(find.text('Kata Sandi Saat ini *'), findsNothing);

        await tester.pumpWidget(
          const MaterialApp(
            home: AlamatEmailScreen(
              currentEmail: '',
              hasPasswordOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('field_email_password')), findsNothing);
        expect(find.text('Konfirmasi Kata Sandi Akun'), findsNothing);
      },
    );

    testWidgets(
      'RestaurantView Heart button calls POST /v1/favorites and DELETE /v1/favorites/{id}',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final calls = <String>[];
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-test',
                  'user': {
                    'id': 'u-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6281234567890',
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/stores/store-1') {
              return http.Response(
                jsonEncode({
                  'store': {
                    'id': 'store-1',
                    'store_name': 'Banku City Resto & Cafe',
                    'category': 'Restoran',
                    'is_open': true,
                    'rating_avg': 4.9,
                    'menus': [],
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/favorites') {
              return http.Response(jsonEncode({'favorites': []}), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/favorites') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              expect(body['target_type'], 'STORE');
              expect(body['store_id'], 'store-1');
              return http.Response(jsonEncode({'id': 'fav-store-1'}), 201);
            }
            if (req.method == 'DELETE' &&
                req.url.path == '/v1/favorites/fav-store-1') {
              return http.Response(jsonEncode({'deleted': true}), 200);
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(
          MaterialApp(
            home: RestaurantView(
              storeId: 'store-1',
              restaurantName: 'Banku City Resto & Cafe',
              cartQuantity: 0,
              subtotalPrice: 0,
              onBack: () {},
              onOpenCustomization: () {},
              onGoToCheckout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final favBtn = find.byKey(const Key('btn_favorite_store'));
        expect(favBtn, findsOneWidget);

        // Tap once -> POST /v1/favorites
        await tester.tap(favBtn);
        await tester.pumpAndSettle();
        expect(calls, contains('POST /v1/favorites'));

        // Tap again -> DELETE /v1/favorites/fav-store-1
        await tester.tap(favBtn);
        await tester.pumpAndSettle();
        expect(calls, contains('DELETE /v1/favorites/fav-store-1'));
      },
    );

    testWidgets(
      'VoiceCallOverlay reports unavailable in live mode without auto-jumping to 01:32 or Fikri haykal (Temuan D2)',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: VoiceCallOverlay(peerName: 'Zulkifli Gampong Blang Pulo'),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 3));

        expect(find.text('Zulkifli Gampong Blang Pulo'), findsOneWidget);
        expect(find.text('Berdering...'), findsNothing);
        expect(
          find.textContaining('Panggilan suara belum tersedia'),
          findsOneWidget,
        );
        expect(find.text('01:32'), findsNothing);
        expect(find.textContaining('Fikri haykal'), findsNothing);
      },
    );

    testWidgets(
      'ensureAccountReadyForOrder blocks ordering when Google user lacks phone or password (Decision 5)',
      (tester) async {
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-google-new',
                  'user': {
                    'id': 'u-google-1',
                    'name': 'User Google Baru',
                    'email': 'google@rideon.id',
                    'phone': '',
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': false,
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/auth/me') {
              return http.Response(
                jsonEncode({
                  'user': {
                    'id': 'u-google-1',
                    'name': 'User Google Baru',
                    'email': 'google@rideon.id',
                    'phone': '',
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': false,
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('google@rideon.id', 'dummy');

        bool? allowed;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    allowed = await ensureAccountReadyForOrder(context);
                  },
                  child: const Text('CHECK_GUARD'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('CHECK_GUARD'));
        await tester.pumpAndSettle();

        expect(find.text('Lengkapi Data Akun'), findsOneWidget);
        expect(find.text('Atur Nomor WA'), findsOneWidget);

        await tester.tap(find.text('Nanti'));
        await tester.pumpAndSettle();
        expect(allowed, isFalse);
      },
    );
  });

  group('Regression Tests for C1-C4 Edge Cases (Bugs 1-5)', () {
    test('CustomerApiService.resolveUrl preserves assets/ and data:image URIs while resolving server paths', () {
      final api = CustomerApiService();
      expect(
        api.resolveUrl('assets/images/drink/image.png'),
        'assets/images/drink/image.png',
      );
      expect(
        api.resolveUrl('data:image/png;base64,$_kValid1x1PngBase64'),
        'data:image/png;base64,$_kValid1x1PngBase64',
      );
      expect(
        api.resolveUrl('/uploads/avatars/customer-1.png'),
        '${CustomerEnvironment.local}/uploads/avatars/customer-1.png',
      );
      expect(api.resolveUrl('https://cdn.rideon.id/a.png'), isEmpty);
    });

    testWidgets(
      'PromoVoucherBar filters out store-specific promos when storeId is null or mismatched even if serviceType is ALL',
      (tester) async {
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [
                    {
                      'id': 'p-banku',
                      'code': 'BANKU20',
                      'title': 'Diskon 20% Banku City',
                      'discount_type': 'PERCENTAGE',
                      'discount_value': 20,
                      'min_order_amount': 20000,
                      'max_discount_amount': 15000,
                      'service_type': 'ALL',
                      'store_id': 'store-banku',
                      'is_active': true,
                    },
                    {
                      'id': 'p-general',
                      'code': 'MAKANHEMAT',
                      'title': 'Diskon Makan Umum',
                      'discount_type': 'FIXED',
                      'discount_value': 5000,
                      'min_order_amount': 15000,
                      'max_discount_amount': 5000,
                      'service_type': 'FLEX_FOOD',
                      'store_id': '',
                      'is_active': true,
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PromoVoucherBar(
                serviceType: 'FLEX_FOOD',
                storeId: null,
                appliedCode: '',
                discountAmount: 0,
                onApplyCode: (_) {},
                onRemoveCode: () {},
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pilih Promo'));
        await tester.pumpAndSettle();

        expect(find.text('Diskon Makan Umum'), findsOneWidget);
        expect(find.textContaining('Kode: MAKANHEMAT'), findsOneWidget);
        expect(find.text('Diskon 20% Banku City'), findsNothing);
        expect(find.textContaining('Kode: BANKU20'), findsNothing);
      },
    );

    testWidgets(
      'Promo deep link keeps the cart but never applies discounts, even above the old threshold',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final orderRequests = <String>[];
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path.startsWith('/v1/orders') && req.method == 'POST') {
              orderRequests.add(req.url.path);
            }
            if (req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'mock',
                  'user': {'id': 'buyer'},
                }),
                200,
              );
            }
            if (req.url.path == '/v1/auth/addresses') {
              return http.Response(
                jsonEncode({
                  'addresses': [
                    {'address': 'Rumah', 'lat': 5.19, 'lng': 97.15},
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [_activeBanku20],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores/store-banku') {
              return http.Response(
                jsonEncode({
                  'store': {
                    'id': 'store-banku',
                    'store_name': 'Banku City Resto & Cafe',
                    'address': 'Lhokseumawe',
                    'is_open': true,
                    'lat': 5.1801,
                    'lng': 97.1507,
                    'rating_avg': 4.8,
                    'menus': [
                      {
                        'id': 'menu-tea',
                        'store_id': 'store-banku',
                        'name': 'Es Teh Manis',
                        'description': 'Teh melati dingin segar',
                        'category': 'Minuman',
                        'price': 6000,
                        'is_available': true,
                        'stock': 5,
                        'store_is_open': true,
                        'photo_url': 'assets/images/drink/image.png',
                        'customization_json': '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}',
                      },
                      {
                        'id': 'menu-kopi',
                        'store_id': 'store-banku',
                        'name': 'Es Kopi Susu Gula Aren',
                        'description':
                            'Espresso arabika + susu segar + gula aren',
                        'category': 'Minuman',
                        'price': 15000,
                        'is_available': true,
                        'stock': 5,
                        'store_is_open': true,
                        'photo_url': 'assets/images/drink/image.png',
                        'customization_json': '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}',
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/health') {
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            }
            if (req.url.path == '/v1/orders/estimate') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              expect(body.containsKey('promo_code'), isFalse);
              expect(body['payment_method'], 'QRIS');
              final sub = (body['items_subtotal'] as num?)?.toInt() ?? 0;
              final code = (body['promo_code'] ?? '').toString().toUpperCase();
              final gross = sub + 6000 + 2000;
              final meetsMin = code == 'BANKU20' && gross >= 20000;
              return http.Response(
                jsonEncode({
                  'service_type': 'FLEX_FOOD',
                  'vehicle_type': 'MOTOR',
                  'route_source': 'route',
                  'distance_km': 1.2,
                  'duration_min': 6,
                  'delivery_fee': 6000,
                  'app_service_fee': 2000,
                  'items_subtotal': sub,
                  'talangan_est_amount': 0,
                  'discount_amount': meetsMin ? 4600 : 0,
                  'promo_code': code,
                  'promo_applied': meetsMin,
                  'promo_message': meetsMin
                      ? ''
                      : 'Minimal transaksi promo ini adalah Rp 20000.',
                  'total_customer_pay': meetsMin ? gross - 4600 : gross,
                }),
                200,
              );
            }
            if (req.url.path == '/v1/favorites') {
              return http.Response(jsonEncode({'favorites': []}), 200);
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('buyer', 'mock');
        const promo = PromotionItem(
          id: 'promo-banku',
          code: 'BANKU20',
          title: 'Diskon 20% Banku City Resto & Cafe',
          description:
              'Nikmati potongan langsung 20% di Banku City Resto & Cafe.',
          discountType: 'PERCENTAGE',
          discountValue: 20,
          minOrderAmount: 20000,
          maxDiscountAmount: 15000,
          serviceType: 'FLEX_FOOD',
          storeId: 'store-banku',
          storeName: 'Banku City Resto & Cafe',
          isActive: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PromoDetailScreen(
              promo: PromoItemModel.fromPromotion(
                promo,
                fallbackBanner: 'assets/images/banners/img_promo_1.jpg',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_use_promo_now')));
        await tester.pumpAndSettle();

        expect(find.byType(RestaurantView), findsOneWidget);
        expect(find.text('Es Teh Manis'), findsOneWidget);

        // Step 1: Select Es Teh Manis (Rp 6.000 -> gross Rp 14.000 < Rp 20.000)
        await tester.tap(find.text('+Tambah').first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Less Sugar'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(find.byType(PromoVoucherBar), findsNothing);
        expect(
          find.textContaining('Promo dan diskon belum tersedia'),
          findsOneWidget,
        );

        // Both drinks stay in the cart (Rp 21.000 + Rp 8.000 before discount).
        await tester.tap(find.text('Tambah menu lain dari restoran ini'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('+Tambah').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Less Sugar'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(find.text('Voucher BANKU20 aktif'), findsNothing);
        expect(find.text('Hemat Rp 4.600'), findsNothing);
        final checkout = tester.widget<CheckoutView>(find.byType(CheckoutView));
        expect(find.text('Variant: Less Sugar'), findsNWidgets(2));
        expect(checkout.subtotalPrice, 21000);
        if (CustomerEnvironment.qa) {
          expect(checkout.estimate?.totalCustomerPay, 29000);
          expect(orderRequests, contains('/v1/orders/estimate'));
        } else {
          expect(checkout.estimate, isNull);
          expect(orderRequests, isEmpty);
        }
      },
    );

    testWidgets(
      'PlacePickerBottomSheet hides fake distances in live mode and prompts OpenStreetMap search',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlacePickerBottomSheet(
                locationIndex: 1,
                onPlaceSelected: (_, _) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('1.2 km'), findsNothing);
        expect(find.textContaining('2.4 km'), findsNothing);
        expect(find.textContaining('OpenStreetMap'), findsOneWidget);
      },
    );

    testWidgets(
      'ShoppingReceiptView computes grand total without double-counting appServiceFee or discountAmount and renders parkingFeeOverride',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Simulate FlexSendScreen passing net totalOngkir = 10000 (base 12000 + appService 2000 - discount 4000)
        // plus talanganActualOverride = 25000 and parkingFeeOverride = 3000 -> expected total = 28000 + 10000 = 38000
        await tester.pumpWidget(
          MaterialApp(
            home: ShoppingReceiptView(
              baseOngkir: 12000,
              extraStopFee: 0,
              itemQuotaFee: 0,
              appServiceFee: 2000,
              discountAmount: 4000,
              promoCode: 'FLEXSENDAMAN',
              totalOngkir: 10000,
              totalTalangan: 25000,
              talanganActualOverride: 25000,
              parkingFeeOverride: 3000,
              onFinish: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Rp 3.000'),
          findsOneWidget,
        ); // Retribusi Parkir Belanja
        expect(
          find.text('Rp 28.000'),
          findsOneWidget,
        ); // Subtotal Uang Talangan
        expect(
          find.text('Rp 10.000'),
          findsOneWidget,
        ); // Subtotal Ongkir Driver
        expect(find.text('Rp 38.000'), findsWidgets); // TOTAL PELUNASAN
      },
    );

    testWidgets(
      'showTop20LeaderboardSheet invokes onToggleFavorite callback when heart icon is tapped',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        String? toggledMenuId;
        final items = <Map<String, dynamic>>[
          {
            'menuId': 'm-kopi',
            'storeId': 's-banku',
            'title': 'Es Kopi Susu Gula Aren',
            'store': 'Banku City Resto & Cafe',
            'rating': '5.0',
            'soldCount': 2,
            'price': 'Rp 15.000',
            'rawPrice': 15000,
            'image': 'assets/images/drink/image.png',
            'fav': false,
          },
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showTop20LeaderboardSheet(
                      context: context,
                      items: items,
                      onSelectFood: (_) {},
                      onToggleFavorite: (menu) async {
                        toggledMenuId = menu['menuId'] as String;
                        items.first['fav'] = !(items.first['fav'] as bool);
                      },
                    );
                  },
                  child: const Text('OPEN_TOP20'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_TOP20'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
        await tester.tap(find.byIcon(Icons.favorite_border_rounded));
        await tester.pumpAndSettle();

        expect(toggledMenuId, 'm-kopi');
        expect(items.first['fav'], isTrue);
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      },
    );
  });

  group('Regression Tests for Review Round Fixes', () {
    testWidgets(
      'CheckoutView blocks live order when deliveryAddress is placeholder "Alamat pengantaran belum diatur"',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final api = CustomerApiService()
          ..resetForTest(
            client: MockClient((req) async {
              if (req.url.path == '/v1/auth/login') {
                return http.Response(
                  '{"token":"mock","user":{"id":"A","phone":"6281234567890","phone_verified":true}}',
                  200,
                );
              }
              return http.Response('{}', 404);
            }),
          );
        await api.login('A', 'test');
        bool placed = false;
        await tester.pumpWidget(
          MaterialApp(
            home: CheckoutView(
              deliveryLabel: 'Rumah',
              deliveryAddress: 'Alamat pengantaran belum diatur',
              deliveryNotes: '-',
              restaurantName: 'Banku City Resto & Cafe',
              foodTitle: 'Es Kopi Susu Gula Aren',
              cartQuantity: 1,
              subtotalPrice: 15000,
              deliveryFee: 6000,
              serviceFee: 2000,
              totalPrice: 23000,
              kitchenNotes: '',
              spicyLevel: 0,
              extraEgg: false,
              onBack: () {},
              onAddMoreItems: () {},
              onPlaceOrder: () => placed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final orderBtn = find.text('Pesan Makanan Sekarang Rp 23000');
        await tester.ensureVisible(orderBtn);
        expect(
          tester
              .widget<ElevatedButton>(
                find.ancestor(
                  of: orderBtn,
                  matching: find.byType(ElevatedButton),
                ),
              )
              .onPressed,
          isNull,
        );
        expect(placed, isFalse);
        expect(find.textContaining('belum diatur'), findsWidgets);
      },
    );

    testWidgets(
      'LocationPickerModule preserves lat/lng when selecting saved address from search suggestions',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final api = CustomerApiService();
        api.resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/auth/login') {
              return http.Response('{"token":"test","user":{"id":"A"}}', 200);
            }
            return http.Response(
              jsonEncode({
                'addresses': [
                  {
                    'id': 'addr-1',
                    'label': 'Rumah Utama',
                    'address': 'Jl. Merdeka Lhokseumawe',
                    'lat': 5.1801,
                    'lng': 97.1507,
                    'is_default': true,
                  },
                ],
              }),
              200,
            );
          }),
        );
        await api.login('A', 'test');

        final pickupCtrl = TextEditingController(text: 'Kampus Unimal');
        final destCtrl = TextEditingController();
        addTearDown(pickupCtrl.dispose);
        addTearDown(destCtrl.dispose);

        double? capturedLat;
        double? capturedLng;
        String? capturedAddr;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LocationPickerModule(
                pickupController: pickupCtrl,
                destinationController: destCtrl,
                onSelectSavedAddress: (_) {},
                onPickViaMap: () {},
                onProceedToVehicles: () {},
                nominatimService: OsmNominatimService(
                  httpGetOverride: (_) async => '[]',
                ),
                onPlaceCoordinatesSelected:
                    ({
                      bool isPickup = false,
                      required String address,
                      double? lat,
                      double? lng,
                    }) {
                      if (!isPickup) {
                        capturedAddr = address;
                        capturedLat = lat;
                        capturedLng = lng;
                      }
                    },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Ketik tujuan perjalananmu...'),
          'Rumah',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Rumah Utama'));
        await tester.pumpAndSettle();

        expect(capturedAddr, 'Jl. Merdeka Lhokseumawe');
        expect(capturedLat, 5.1801);
        expect(capturedLng, 97.1507);
      },
    );

    testWidgets(
      'FlexRideScreen cancels live MySQL order when user cancels during searchingDriver',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final calls = <String>[];
        Map<String, dynamic>? cancelPayload;
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-ride-test',
                  'user': {
                    'id': 'u-ride-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/health') {
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders/estimate') {
              return http.Response(
                jsonEncode({
                  'route_source': 'route',
                  'service_type': 'RIDE_MOTOR',
                  'vehicle_type': 'MOTOR',
                  'distance_km': 2.0,
                  'duration_min': 6,
                  'delivery_fee': 8000,
                  'app_service_fee': 2000,
                  'total_customer_pay': 10000,
                }),
                200,
              );
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders') {
              return http.Response(
                jsonEncode({
                  'id': 'ord-ride-cancel-1',
                  'order_code': 'ORD-RIDE01',
                  'service_type': 'RIDE_MOTOR',
                  'status': 'SEARCHING_DRIVER',
                  'payment_method': 'CASH',
                  'payment_status': 'UNPAID',
                  'total_customer_pay': 10000,
                }),
                201,
              );
            }
            if (req.method == 'GET' &&
                req.url.path == '/v1/orders/ord-ride-cancel-1') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-ride-cancel-1',
                    'order_code': 'ORD-RIDE01',
                    'service_type': 'RIDE_MOTOR',
                    'status': 'SEARCHING_DRIVER',
                  },
                }),
                200,
              );
            }
            if (req.method == 'PATCH' &&
                req.url.path == '/v1/orders/ord-ride-cancel-1/status') {
              cancelPayload = jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({'id': 'ord-ride-cancel-1', 'status': 'CANCELLED'}),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(
          const MaterialApp(
            home: FlexRideScreen(
              initialState: FlexRideState.vehicleSelect,
              initialPickup: 'Kampus Unimal',
              initialPickupLat: 5.2041,
              initialPickupLng: 97.0638,
              initialDestination: 'Pantai Ujong Blang',
              initialDropoffLat: 5.1972,
              initialDropoffLng: 97.1436,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final tunaiBtn = find.text('Tunai / Cash Langsung');
        await tester.ensureVisible(tunaiBtn);
        await tester.tap(tunaiBtn);
        await tester.pump();

        final orderBtn = find.byKey(const Key('btn_pesan_flexride_order'));
        await tester.ensureVisible(orderBtn);
        await tester.tap(orderBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(calls, contains('POST /v1/orders'));
        expect(find.text('BATALKAN PEMESANAN'), findsOneWidget);

        await tester.tap(find.text('BATALKAN PEMESANAN'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(calls, contains('PATCH /v1/orders/ord-ride-cancel-1/status'));
        expect(cancelPayload?['status'], 'CANCELLED');
      },
      skip: !CustomerEnvironment.qa,
    );

    testWidgets(
      'AktivitasScreen formats ISO-8601 created_at without RenderFlex overflow on 360px screen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-act-1',
                  'user': {
                    'id': 'u-act-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/orders') {
              return http.Response(
                jsonEncode({
                  'next_cursor': null,
                  'orders': [
                    if (req.url.queryParameters['history'] == 'true')
                      {
                        'id': 'ord-act-1',
                        'order_version': 2,
                        'customer_id': 'u-act-1',
                        'order_code': 'ORD-ACT1',
                        'service_type': 'FLEX_FOOD',
                        'status': 'COMPLETED',
                        'payment_method': 'CASH',
                        'store_name': 'Banku City Resto & Cafe',
                        'total_customer_pay': 125000,
                        'created_at': '2026-11-21T06:45:00+07:00',
                      },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
        await tester.pumpAndSettle();

        expect(find.textContaining('2026-11-21T'), findsNothing);
        expect(find.textContaining('Nov 2026'), findsOneWidget);
        expect(find.text('Rp 125.000'), findsOneWidget);
      },
    );

    testWidgets(
      'FlexSendScreen uses backend extra_stop_fee and sends unit_price 0 for manual shopping items',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? createdOrderPayload;
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-fs-1',
                  'user': {
                    'id': 'u-fs-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/auth/addresses') {
              return http.Response(
                jsonEncode({
                  'addresses': [
                    {
                      'id': 'addr-default-1',
                      'label': 'Rumah',
                      'address': 'Jl. Merdeka No. 10, Lhokseumawe',
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'is_default': true,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/health') {
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders/estimate') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final stops = (body['extra_stops'] as num?)?.toInt() ?? 0;
              final extraFee = stops * 3000;
              return http.Response(
                jsonEncode({
                  'service_type': 'FLEX_SEND',
                  'route_source': 'route',
                  'vehicle_type': 'MOTOR',
                  'extra_stops': stops,
                  'extra_stop_fee': extraFee,
                  'delivery_fee': 8000 + extraFee,
                  'app_service_fee': 2000,
                  'items_subtotal': 0,
                  'total_customer_pay': 10000 + extraFee,
                }),
                200,
              );
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders') {
              createdOrderPayload =
                  jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({
                  'id': 'ord-fs-1',
                  'order_code': 'ORD-FS01',
                  'service_type': 'FLEX_SEND',
                  'status': 'SEARCHING_DRIVER',
                }),
                201,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/orders/ord-fs-1') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-fs-1',
                    'order_code': 'ORD-FS01',
                    'service_type': 'FLEX_SEND',
                    'status': 'SEARCHING_DRIVER',
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(const MaterialApp(home: FlexSendScreen()));
        await tester.pumpAndSettle();

        // Add location 1
        await tester.tap(find.text('+ Masukkan Toko / Pasar Pertama'));
        await tester.pumpAndSettle();
        await selectShoppingStop(tester, 1);
        await tester.pumpAndSettle();

        // Add item to location 1
        await tester.tap(find.textContaining('Tambah Barang').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('input_item_name')),
          'Telur Ayam',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_save_item')));
        await tester.pumpAndSettle();

        // Add location 2
        await tester.ensureVisible(find.byKey(const Key('btn_add_location')));
        await tester.tap(find.byKey(const Key('btn_add_location')));
        await tester.pumpAndSettle();
        await selectShoppingStop(tester, 2);
        await tester.pumpAndSettle();

        // Add item to location 2
        final addItemButtons = find.textContaining('Tambah Barang');
        await tester.ensureVisible(addItemButtons.last);
        await tester.tap(addItemButtons.last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('input_item_name')),
          'Vitamin C',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_save_item')));
        await tester.pumpAndSettle();

        // Live estimate must show backend's 3.000 extra stop fee & 8.000 base fare
        expect(find.text('Rp 8.000'), findsOneWidget);
        expect(find.text('+Rp 3.000'), findsOneWidget);

        await tester.tap(find.text('Cari Driver Belanja'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(createdOrderPayload, isNotNull);
        final items = createdOrderPayload!['items'] as List<dynamic>;
        expect(items, hasLength(2));
        expect(items.every((it) => (it as Map)['unit_price'] == 0), isTrue);
      },
      skip: !CustomerEnvironment.qa,
    );

    testWidgets(
      'DriverFoundView hides manual skip button & fake ETA in live mode, and ShoppingReceiptView renders live talanganActualOverride cleanly on 360px viewport',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: DriverFoundView(
              driverName: 'Zulkifli',
              driverPlate: 'BL 4512 N',
              onBack: () {},
              onProceed: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('btn_lanjut_driver_ini')), findsNothing);
        expect(find.text('Estimasi tiba 3 mnt'), findsNothing);
        expect(find.text('Menuju lokasi belanja'), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            home: ShoppingReceiptView(
              locations: [
                FlexSendLocation(
                  name: 'Pasar Inpres',
                  address: 'Jl. Perdagangan',
                  items: [FlexSendItem(name: 'Beras', qty: 1, price: 0)],
                ),
              ],
              baseOngkir: 8000,
              appServiceFee: 2000,
              totalOngkir: 10000,
              totalTalangan: 0,
              talanganActualOverride: 65000,
              parkingFeeOverride: 2000,
              onFinish: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rp 65.000'), findsOneWidget);
        expect(find.text('Rp 67.000'), findsOneWidget);

        final close = find.text('Tutup rincian');
        await tester.ensureVisible(close);
        expect(close, findsOneWidget);
        expect(find.text('QRIS (Non-Tunai)'), findsNothing);
        expect(
          find.textContaining('Nota ini bukan bukti pembayaran'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Final Polish: FlexSend Dropoff Picker, Clickable FoodGrid Promos & Live UI Cleanups', () {
    testWidgets(
      'FlexSendScreen guards unset delivery address, lets user pick OSM dropoff via Ubah, refreshes estimate, and creates order',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final estimatePayloads = <Map<String, dynamic>>[];
        Map<String, dynamic>? createdOrderPayload;

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-fs-dropoff',
                  'user': {
                    'id': 'u-fs-d1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/auth/addresses') {
              return http.Response(jsonEncode({'addresses': []}), 200);
            }
            if (req.url.path == '/v1/health') {
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders/estimate') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              estimatePayloads.add(body);
              final hasDropoffCoords =
                  ((body['dropoff_lat'] as num?)?.toDouble() ?? 0) != 0;
              return http.Response(
                jsonEncode({
                  'service_type': 'FLEX_SEND',
                  'route_source': 'route',
                  'vehicle_type': 'MOTOR',
                  'extra_stops': 0,
                  'extra_stop_fee': 0,
                  'delivery_fee': hasDropoffCoords ? 11000 : 8000,
                  'app_service_fee': 2000,
                  'items_subtotal': 0,
                  'total_customer_pay': hasDropoffCoords ? 13000 : 10000,
                }),
                200,
              );
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders') {
              createdOrderPayload =
                  jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({
                  'id': 'ord-fs-dropoff-1',
                  'order_code': 'ORD-FSD1',
                  'service_type': 'FLEX_SEND',
                  'status': 'SEARCHING_DRIVER',
                }),
                201,
              );
            }
            if (req.method == 'GET' &&
                req.url.path == '/v1/orders/ord-fs-dropoff-1') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-fs-dropoff-1',
                    'order_code': 'ORD-FSD1',
                    'service_type': 'FLEX_SEND',
                    'status': 'SEARCHING_DRIVER',
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        final mockNominatim = OsmNominatimService(
          httpGetOverride: (_) async => jsonEncode([
            {
              'place_id': 'osm-merdeka-88',
              'name': 'Jl. Merdeka No. 88',
              'display_name':
                  'Jl. Merdeka No. 88, Banda Sakti, Lhokseumawe, Aceh',
              'lat': '5.1812',
              'lon': '97.1499',
              'address': {
                'road': 'Jl. Merdeka No. 88',
                'suburb': 'Banda Sakti',
                'city': 'Lhokseumawe',
              },
            },
          ]),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(
              nominatimService: mockNominatim,
              userPositionLoader: () async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Alamat Pengantaran card is visible with unset state and Ubah button
        expect(find.byKey(const Key('flexsend_dropoff_card')), findsOneWidget);
        expect(find.text('Alamat Pengantaran'), findsOneWidget);
        expect(find.textContaining('Belum diatur'), findsOneWidget);
        expect(
          find.byKey(const Key('btn_edit_dropoff_address')),
          findsOneWidget,
        );

        // Add location 1 + item 1
        await tester.tap(find.text('+ Masukkan Toko / Pasar Pertama'));
        await tester.pumpAndSettle();
        await selectShoppingStop(tester, 1);
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Tambah Barang').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('input_item_name')),
          'Beras 5kg',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_save_item')));
        await tester.pumpAndSettle();

        // Attempt submit without dropoff address -> blocked + picker opened
        await tester.tap(find.text('Cari Driver Belanja'));
        await tester.pumpAndSettle();

        expect(createdOrderPayload, isNull);
        expect(find.text('Pilih Alamat Pengantaran'), findsOneWidget);
        expect(find.text('Apotek Terdekat'), findsNothing);

        // Dismiss picker and re-open explicitly via the "Ubah" button on the dropoff card
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        final ubahBtn = find.byKey(const Key('btn_edit_dropoff_address'));
        await tester.ensureVisible(ubahBtn);
        await tester.tap(ubahBtn);
        await tester.pumpAndSettle();
        expect(find.text('Pilih Alamat Pengantaran'), findsOneWidget);

        // Search OpenStreetMap Nominatim for dropoff address and select result
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Ketik alamat pengantaran, jalan, perumahan...',
          ),
          'Merdeka',
        );
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pumpAndSettle();

        expect(find.text('Jl. Merdeka No. 88'), findsOneWidget);
        await tester.tap(find.text('Jl. Merdeka No. 88'));
        await tester.pumpAndSettle();

        expect(
          find.text('Jl. Merdeka No. 88, Banda Sakti, Lhokseumawe'),
          findsOneWidget,
        );
        if (!CustomerEnvironment.qa) {
          await tester.tap(find.text('Cari Driver Belanja'));
          await tester.pumpAndSettle();
          expect(estimatePayloads, isEmpty);
          expect(createdOrderPayload, isNull);
          expect(find.byType(ShoppingFormView), findsOneWidget);
          return;
        }
        // The QA estimate refreshes with the chosen coordinates.
        expect(
          estimatePayloads.any(
            (p) =>
                (p['dropoff_lat'] as num?)?.toDouble() == 5.1812 &&
                (p['dropoff_lng'] as num?)?.toDouble() == 97.1499,
          ),
          isTrue,
        );
        expect(find.text('Rp 11.000'), findsOneWidget);

        // Submit again -> order succeeds with selected dropoff address & coordinates
        await tester.tap(find.text('Cari Driver Belanja'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(createdOrderPayload, isNotNull);
        expect(
          createdOrderPayload!['dropoff_address'],
          'Jl. Merdeka No. 88, Banda Sakti, Lhokseumawe',
        );
        expect(createdOrderPayload!['dropoff_lat'], 5.1812);
        expect(createdOrderPayload!['dropoff_lng'], 97.1499);
      },
    );

    testWidgets(
      'FlexSendScreen populates formatted GPS label when GPS succeeds without saved addresses',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(
              userPositionLoader: () async => const LatLng(5.1801, 97.1507),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lokasi Saat Ini (5.1801, 97.1507)'), findsOneWidget);
        expect(find.textContaining('Belum diatur'), findsNothing);
      },
    );

    testWidgets(
      'FoodGridView live mode hides btn_ai_food_recommender and promo slider, and hides hardcoded 15-20 mnt before GPS resolves',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/menus') {
              return http.Response(
                jsonEncode({
                  'menus': [
                    {
                      'id': 'menu-1',
                      'store_id': 'store-banku',
                      'name': 'Es Kopi Susu Gula Aren',
                      'description': 'Kopi susu gula aren segar',
                      'category': 'Minuman',
                      'price': 15000,
                      'photo_url': '',
                      'store_name': 'Banku City Resto & Cafe',
                      'is_available': true,
                      'stock': 5,
                      'store_is_open': true,
                      'rating_avg': 4.9,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-banku',
                      'store_name': 'Banku City Resto & Cafe',
                      'category': 'Restoran',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'rating_avg': 4.9,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [
                    {
                      'id': 'promo-grid-1',
                      'code': 'BANKU25',
                      'title': 'Diskon 25% Banku City',
                      'description': 'Promo spesial akhir pekan di Banku City.',
                      'service_type': 'FLEX_FOOD',
                      'store_id': 'store-banku',
                      'discount_type': 'PERCENTAGE',
                      'discount_value': 25,
                      'min_order_amount': 30000,
                      'max_discount_amount': 15000,
                      'is_active': true,
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(home: FoodGridView(onSelectFood: (_) {})),
        );
        await tester.pumpAndSettle();

        // Hardcoded '15-20 mnt' must not appear before GPS resolves
        expect(find.text('15-20 mnt'), findsNothing);
        expect(find.text('Banku City Resto & Cafe'), findsWidgets);

        // C5: AI button and promo banner slider removed from FoodGridView
        expect(find.byKey(const Key('btn_ai_food_recommender')), findsNothing);
        expect(find.byKey(const Key('food_promo_banner_0')), findsNothing);
      },
    );

    testWidgets(
      'RangkumanAktivitasScreen hides heart icon without storeId and persists STORE favorite toggle via API in live mode',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // 1. Order without storeId (FlexRide) -> heart icon hidden
        const rideOrder = CustomerOrder(
          id: 'ord-ride-no-store',
          orderCode: 'RO-RIDE-1',
          serviceType: 'RIDE_MOTOR',
          status: 'COMPLETED',
          storeId: '',
          pickupAddress: 'Kampus Unimal',
          dropoffAddress: 'Pantai Ujong Blang',
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: RangkumanAktivitasScreen(
              activity: {
                'id': 'ord-ride-no-store',
                'service': 'FlexRide',
                'metode': 'Tunai',
              },
              order: rideOrder,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('btn_activity_favorite_store')),
          findsNothing,
        );

        // 2. Order with storeId (FlexFood) -> loads initial favorite and persists DELETE / POST
        final calls = <String>[];
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-act-fav',
                  'user': {
                    'id': 'u-fav-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/favorites') {
              return http.Response(
                jsonEncode({
                  'favorites': [
                    {
                      'id': 'fav-existing-1',
                      'target_type': 'STORE',
                      'store_id': 'store-banku',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.method == 'GET' &&
                req.url.path == '/v1/orders/ord-food-fav') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-food-fav',
                    'order_code': 'RO-FOOD-1',
                    'service_type': 'FLEX_FOOD',
                    'status': 'COMPLETED',
                    'store_id': 'store-banku',
                    'store_name': 'Banku City Resto & Cafe',
                  },
                }),
                200,
              );
            }
            if (req.method == 'DELETE' &&
                req.url.path == '/v1/favorites/fav-existing-1') {
              return http.Response(jsonEncode({'deleted': true}), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/favorites') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              expect(body['target_type'], 'STORE');
              expect(body['store_id'], 'store-banku');
              return http.Response(jsonEncode({'id': 'fav-new-2'}), 201);
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        const foodOrder = CustomerOrder(
          id: 'ord-food-fav',
          orderCode: 'RO-FOOD-1',
          serviceType: 'FLEX_FOOD',
          status: 'COMPLETED',
          storeId: 'store-banku',
          storeName: 'Banku City Resto & Cafe',
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: RangkumanAktivitasScreen(
              key: ValueKey('rangkuman_food_fav'),
              activity: {
                'id': 'ord-food-fav',
                'service': 'FlexFood',
                'metode': 'Tunai',
              },
              order: foodOrder,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final heartBtn = find.byKey(const Key('btn_activity_favorite_store'));
        expect(heartBtn, findsOneWidget);
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

        // Tap once -> DELETE /v1/favorites/fav-existing-1
        await tester.tap(heartBtn);
        await tester.pumpAndSettle();
        expect(calls, contains('DELETE /v1/favorites/fav-existing-1'));
        expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);

        // Tap again -> POST /v1/favorites
        await tester.tap(heartBtn);
        await tester.pumpAndSettle();
        expect(calls, contains('POST /v1/favorites'));
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'FavoritScreen omits hardcoded 15-20 mnt before GPS and FoodCustomizationSheet & RestaurantView format prices with thousand separators',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-fav-dur',
                  'user': {
                    'id': 'u-fav-d',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/favorites') {
              return http.Response(
                jsonEncode({
                  'favorites': [
                    {
                      'id': 'fav-s1',
                      'target_type': 'STORE',
                      'store_id': 'store-banku',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/menus') {
              return http.Response(jsonEncode({'menus': []}), 200);
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-banku',
                      'store_name': 'Banku City Resto & Cafe',
                      'category': 'Restoran',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'rating_avg': 4.9,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/auth/addresses') {
              return http.Response(jsonEncode({'addresses': []}), 200);
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(const MaterialApp(home: FavoritScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Restoran'));
        await tester.pumpAndSettle();

        expect(find.text('Banku City Resto & Cafe'), findsOneWidget);
        expect(find.textContaining('15-20 mnt'), findsNothing);
        expect(find.text('Lokasi mitra'), findsNothing);

        // RestaurantView cart bar uses thousand separator
        await tester.pumpWidget(
          MaterialApp(
            home: RestaurantView(
              storeId: 'store-banku',
              restaurantName: 'Banku City Resto & Cafe',
              cartQuantity: 2,
              subtotalPrice: 30000,
              onBack: () {},
              onOpenCustomization: () {},
              onGoToCheckout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 Pesanan Rp 30.000'), findsOneWidget);

        // FoodCustomizationSheet confirm button uses thousand separator
        final notesCtrl = TextEditingController();
        addTearDown(notesCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showFoodCustomizationSheet(
                      context: context,
                      initialCartQuantity: 1,
                      kitchenNotesController: notesCtrl,
                      foodTitle: 'Mie Aceh Spesial',
                      foodPrice: 25000,
                    );
                  },
                  child: const Text('OPEN_FMT'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_FMT'));
        await tester.pumpAndSettle();
        expect(find.text('Konfirmasi Pesanan Rp 25.000'), findsOneWidget);
      },
    );

    testWidgets(
      'FlexFoodScreen FoodGridView promo banners filter inactive promos, keep ALL promos in FlexFood, and transition store promo in-place without duplicate stack',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/menus') {
              return http.Response(jsonEncode({'menus': []}), 200);
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-banku',
                      'store_name': 'Banku City Resto & Cafe',
                      'category': 'Restoran',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'rating_avg': 4.9,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores/store-banku') {
              return http.Response(
                jsonEncode({
                  'store': {
                    'id': 'store-banku',
                    'store_name': 'Banku City Resto & Cafe',
                    'category': 'Restoran',
                    'is_open': true,
                    'rating_avg': 4.9,
                    'menus': [],
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [
                    {..._activeBanku20, 'id': 'promo-banku-20'},
                    {
                      'id': 'promo-send-1',
                      'code': 'FLEXSENDAMAN',
                      'title': 'Kirim Hemat FlexSend',
                      'service_type': 'FLEX_SEND',
                      'is_active': true,
                      'discount_type': 'FIXED',
                      'discount_value': 5000,
                    },
                    {
                      'id': 'promo-inactive-1',
                      'code': 'EXPIRED99',
                      'title': 'Promo Sudah Berakhir',
                      'service_type': 'FLEX_FOOD',
                      'discount_type': 'FIXED',
                      'discount_value': 9000,
                      'is_active': false,
                    },
                    {
                      'id': 'promo-all-1',
                      'code': 'RIDEON10',
                      'title': 'Diskon Semua Layanan 10%',
                      'description': 'Berlaku untuk semua layanan RideOn.',
                      'service_type': 'ALL',
                      'discount_type': 'PERCENTAGE',
                      'discount_value': 10,
                      'is_active': true,
                    },
                    {
                      'id': 'promo-store-1',
                      'code': 'BANKU25',
                      'title': 'Diskon 25% Banku City',
                      'description': 'Khusus Banku City.',
                      'service_type': 'FLEX_FOOD',
                      'store_id': 'store-banku',
                      'discount_type': 'PERCENTAGE',
                      'discount_value': 25,
                      'is_active': true,
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(const MaterialApp(home: FlexFoodScreen()));
        await tester.pumpAndSettle();

        // Inactive promo must not appear, and FoodGridView has no promo banners or AI recommender
        expect(find.text('Promo Sudah Berakhir'), findsNothing);
        expect(find.byKey(const Key('food_promo_banner_0')), findsNothing);
        expect(find.byKey(const Key('btn_ai_food_recommender')), findsNothing);

        // Deep-link PromoDetailScreen for FLEX_SEND promo -> opens FlexSendScreen
        const sendPromo = PromoItemModel(
          id: 'promo-send-1',
          imageAsset: AppAssets.promo1,
          title: 'Kirim Hemat FlexSend',
          voucherCode: 'FLEXSENDAMAN',
          serviceType: 'FLEX_SEND',
          discountType: 'FIXED',
          discountValue: 5000,
        );
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: PromoDetailScreen(promo: sendPromo),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('FLEXSENDAMAN'), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn_use_promo_now')));
        await tester.pumpAndSettle();
        expect(find.byType(FlexSendScreen), findsOneWidget);

        // Deep-link PromoDetailScreen for store-bound BANKU20 -> opens RestaurantView
        const storePromo = PromoItemModel(
          id: 'promo-banku-20',
          imageAsset: AppAssets.promo1,
          title: 'Diskon 20% Banku City',
          voucherCode: 'BANKU20',
          serviceType: 'FLEX_FOOD',
          storeId: 'store-banku',
          storeName: 'Banku City Resto & Cafe',
          discountType: 'PERCENTAGE',
          discountValue: 20,
        );
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: PromoDetailScreen(promo: storePromo),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('BANKU20'), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn_use_promo_now')));
        await tester.pumpAndSettle();
        expect(find.byType(RestaurantView), findsOneWidget);
      },
    );

    testWidgets(
      'RangkumanAktivitasScreen prevents premature toggle before GET /v1/favorites resolves, handles async store_id arrival, and recovers on HTTP 500',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final favLoadCompleter = Completer<http.Response>();
        final calls = <String>[];
        bool failPost = true;

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-race-1',
                  'user': {
                    'id': 'u-race-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' &&
                req.url.path == '/v1/orders/ord-async-1') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-async-1',
                    'order_code': 'RO-ASYNC-1',
                    'service_type': 'FLEX_FOOD',
                    'status': 'COMPLETED',
                    'store_id': 'store-banku',
                    'store_name': 'Banku City Resto & Cafe',
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/favorites') {
              return favLoadCompleter.future;
            }
            if (req.method == 'POST' && req.url.path == '/v1/favorites') {
              if (failPost) {
                return http.Response(
                  jsonEncode({'error': 'server error'}),
                  500,
                );
              }
              return http.Response(jsonEncode({'id': 'fav-ok-1'}), 201);
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        // Launch with order: null so store_id arrives asynchronously via GET /v1/orders/ord-async-1
        await tester.pumpWidget(
          const MaterialApp(
            home: RangkumanAktivitasScreen(
              activity: {
                'id': 'ord-async-1',
                'service': 'FlexFood',
                'metode': 'Tunai',
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Heart button is now visible after GET /v1/orders/ord-async-1, while GET /v1/favorites is still pending
        final heartBtn = find.byKey(const Key('btn_activity_favorite_store'));
        expect(heartBtn, findsOneWidget);

        // Tapping while GET /v1/favorites is still pending must NOT issue premature POST
        await tester.tap(heartBtn);
        await tester.pump();
        expect(calls.where((c) => c == 'POST /v1/favorites'), isEmpty);

        // Complete GET /v1/favorites with empty list
        favLoadCompleter.complete(
          http.Response(jsonEncode({'favorites': []}), 200),
        );
        await tester.pumpAndSettle();

        // Tap heart -> POST returns HTTP 500 -> stays unfavorited and re-enables button
        await tester.tap(heartBtn);
        await tester.pumpAndSettle();
        expect(calls.where((c) => c == 'POST /v1/favorites'), hasLength(1));
        expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
        expect(
          find.textContaining('Gagal memperbarui favorit'),
          findsOneWidget,
        );

        // Retry when server succeeds -> becomes favorited
        failPost = false;
        await tester.tap(heartBtn);
        await tester.pumpAndSettle();
        expect(calls.where((c) => c == 'POST /v1/favorites'), hasLength(2));
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'FlexSendScreen allows switching to saved address via Ubah and renders without overflow on 360px viewport with long address and 3 stops',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final estimatePayloads = <Map<String, dynamic>>[];
        Map<String, dynamic>? createdOrderPayload;

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-fs-360',
                  'user': {
                    'id': 'u-fs-360',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/auth/addresses') {
              return http.Response(
                jsonEncode({
                  'addresses': [
                    {
                      'id': 'addr-1',
                      'label': 'Rumah',
                      'address': 'Jl. Merdeka No. 10, Banda Sakti, Lhokseumawe',
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'is_default': true,
                    },
                    {
                      'id': 'addr-2',
                      'label': 'Kantor Kampus Unimal',
                      'address': 'Jl. Kampus Bukit Indah Blok C No. 123, Muara Satu, Kota Lhokseumawe, Aceh 24355',
                      'lat': 5.2041,
                      'lng': 97.0638,
                      'is_default': false,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/health') {
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders/estimate') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              estimatePayloads.add(body);
              final stops = (body['extra_stops'] as num?)?.toInt() ?? 0;
              final extraFee = stops * 3000;
              return http.Response(
                jsonEncode({
                  'service_type': 'FLEX_SEND',
                  'route_source': 'route',
                  'vehicle_type': 'MOTOR',
                  'extra_stops': stops,
                  'extra_stop_fee': extraFee,
                  'delivery_fee': 9000 + extraFee,
                  'app_service_fee': 2000,
                  'items_subtotal': 0,
                  'total_customer_pay': 11000 + extraFee,
                }),
                200,
              );
            }
            if (req.method == 'POST' && req.url.path == '/v1/orders') {
              createdOrderPayload =
                  jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({
                  'id': 'ord-fs-360',
                  'order_code': 'ORD-360',
                  'service_type': 'FLEX_SEND',
                  'status': 'SEARCHING_DRIVER',
                }),
                201,
              );
            }
            if (req.method == 'GET' &&
                req.url.path == '/v1/orders/ord-fs-360') {
              return http.Response(
                jsonEncode({
                  'order': {
                    'id': 'ord-fs-360',
                    'order_code': 'ORD-360',
                    'service_type': 'FLEX_SEND',
                    'status': 'SEARCHING_DRIVER',
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(userPositionLoader: () async => null),
          ),
        );
        await tester.pumpAndSettle();

        // Default saved address loaded
        expect(
          find.text('Jl. Merdeka No. 10, Banda Sakti, Lhokseumawe'),
          findsOneWidget,
        );

        // Add 3 shopping locations with 1 item each on 360px screen (must not overflow)
        final stops = [
          ('Pasar Tradisional Terdekat', 'Beras 5kg'),
          ('Apotek Terdekat', 'Vitamin C'),
          ('Supermarket Terdekat', 'Minyak Goreng'),
        ];
        for (int i = 0; i < stops.length; i++) {
          if (i == 0) {
            await tester.tap(find.text('+ Masukkan Toko / Pasar Pertama'));
          } else {
            final addBtn = find.byKey(const Key('btn_add_location'));
            await tester.ensureVisible(addBtn);
            await tester.tap(addBtn);
          }
          await tester.pumpAndSettle();
          await selectShoppingStop(tester, i + 1);
          final addItemBtns = find.textContaining('Tambah Barang');
          await tester.ensureVisible(addItemBtns.last);
          await tester.tap(addItemBtns.last);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('input_item_name')),
            stops[i].$2,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('btn_save_item')));
          await tester.pumpAndSettle();
        }

        // Scroll back up to Ubah dropoff address and pick the second saved address
        final ubahBtn = find.byKey(const Key('btn_edit_dropoff_address'));
        await tester.ensureVisible(ubahBtn);
        await tester.tap(ubahBtn);
        await tester.pumpAndSettle();

        expect(find.text('Alamat Tersimpan Anda'), findsOneWidget);
        expect(find.text('Kantor Kampus Unimal'), findsOneWidget);

        await tester.tap(find.text('Kantor Kampus Unimal'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Jl. Kampus Bukit Indah Blok C No. 123, Muara Satu, Kota Lhokseumawe, Aceh 24355',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        if (!CustomerEnvironment.qa) {
          await tester.tap(find.text('Cari Driver Belanja'));
          await tester.pumpAndSettle();
          expect(estimatePayloads, isEmpty);
          expect(createdOrderPayload, isNull);
          expect(find.byType(ShoppingFormView), findsOneWidget);
          return;
        }
        expect(
          estimatePayloads.any(
            (p) =>
                (p['dropoff_lat'] as num?)?.toDouble() == 5.2041 &&
                (p['dropoff_lng'] as num?)?.toDouble() == 97.0638,
          ),
          isTrue,
        );

        await tester.tap(find.text('Cari Driver Belanja'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(createdOrderPayload, isNotNull);
        expect(
          createdOrderPayload!['dropoff_address'],
          'Jl. Kampus Bukit Indah Blok C No. 123, Muara Satu, Kota Lhokseumawe, Aceh 24355',
        );
        expect(createdOrderPayload!['dropoff_lat'], 5.2041);
        expect(createdOrderPayload!['dropoff_lng'], 97.0638);
      },
    );

    testWidgets(
      'FlexSendScreen populates reverse-geocoded GPS address, falls back on blank geocode, and skips empty default saved address',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // 1. Reverse-geocoding returns human-readable street address
        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(
              userPositionLoader: () async => const LatLng(5.1801, 97.1507),
              reverseGeocoder: (_, _) async =>
                  'Jl. Merdeka, Banda Sakti, Lhokseumawe',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Jl. Merdeka, Banda Sakti, Lhokseumawe'),
          findsOneWidget,
        );

        // 2. Whitespace-only reverse-geocoding falls back cleanly to formatted GPS label
        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(
              key: const ValueKey('fs_blank_geocode'),
              userPositionLoader: () async => const LatLng(5.1801, 97.1507),
              reverseGeocoder: (_, _) async => '   ',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Lokasi Saat Ini (5.1801, 97.1507)'), findsOneWidget);

        // 3. Empty default saved address falls back to first non-empty saved address
        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-empty-def',
                  'user': {
                    'id': 'u-ed-1',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.method == 'GET' && req.url.path == '/v1/auth/addresses') {
              return http.Response(
                jsonEncode({
                  'addresses': [
                    {
                      'id': 'addr-empty-def',
                      'label': 'Kosong',
                      'address': '   ',
                      'lat': 0,
                      'lng': 0,
                      'is_default': true,
                    },
                    {
                      'id': 'addr-valid',
                      'label': 'Rumah Valid',
                      'address': 'Jl. Pase No. 42, Lhokseumawe',
                      'lat': 5.1822,
                      'lng': 97.1488,
                      'is_default': false,
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );
        await CustomerApiService().login('cut@rideon.id', 'secret123');

        await tester.pumpWidget(
          MaterialApp(
            home: FlexSendScreen(
              key: const ValueKey('fs_skip_empty_default'),
              userPositionLoader: () async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Jl. Pase No. 42, Lhokseumawe'), findsOneWidget);
      },
    );

    testWidgets(
      '360px narrow viewport renders FoodGridView, FavoritScreen, RestaurantView cart bar, and FoodCustomizationSheet without RenderFlex overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/v1/auth/login') {
              return http.Response(
                jsonEncode({
                  'token': 'jwt-360-ui',
                  'user': {
                    'id': 'u-360',
                    'name': 'Cut Meutia',
                    'email': 'cut@rideon.id',
                    'phone': '6285260000101',
                    'phone_verified': true,
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                    'has_password': true,
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/menus') {
              return http.Response(jsonEncode({'menus': []}), 200);
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-banku',
                      'store_name': 'Banku City Resto & Cafe Lhokseumawe',
                      'category': 'Restoran & Kafe Nusantara',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'rating_avg': 4.9,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/promotions') {
              return http.Response(
                jsonEncode({
                  'promotions': [
                    {
                      'id': 'promo-360',
                      'code': 'BANKU25',
                      'title': 'Diskon 25% Banku City Resto',
                      'service_type': 'FLEX_FOOD',
                      'store_id': 'store-banku',
                      'discount_type': 'PERCENTAGE',
                      'discount_value': 25,
                      'is_active': true,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/favorites') {
              return http.Response(
                jsonEncode({
                  'favorites': [
                    {
                      'id': 'fav-360',
                      'target_type': 'STORE',
                      'store_id': 'store-banku',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/auth/addresses') {
              return http.Response(jsonEncode({'addresses': []}), 200);
            }
            return http.Response('{}', 200);
          }),
        );
        await CustomerApiService().login('cut@rideon.id', 'secret123');

        // 1. FoodGridView on 360px viewport
        await tester.pumpWidget(
          MaterialApp(home: FoodGridView(onSelectFood: (_) {})),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Banku City Resto & Cafe Lhokseumawe'),
          findsOneWidget,
        );

        // 2. FavoritScreen (Restoran sub-tab) on 360px viewport
        await tester.pumpWidget(const MaterialApp(home: FavoritScreen()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restoran'));
        await tester.pumpAndSettle();
        expect(
          find.text('Banku City Resto & Cafe Lhokseumawe'),
          findsOneWidget,
        );

        // 3. RestaurantView cart bar with large formatted price on 360px viewport
        await tester.pumpWidget(
          MaterialApp(
            home: RestaurantView(
              storeId: 'store-banku',
              restaurantName: 'Banku City Resto & Cafe',
              cartQuantity: 4,
              subtotalPrice: 125000,
              onBack: () {},
              onOpenCustomization: () {},
              onGoToCheckout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('4 Pesanan Rp 125.000'), findsOneWidget);

        // 4. FoodCustomizationSheet confirm button with large formatted price on 360px viewport
        final notesCtrl = TextEditingController();
        addTearDown(notesCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showFoodCustomizationSheet(
                      context: context,
                      initialCartQuantity: 3,
                      kitchenNotesController: notesCtrl,
                      foodTitle: 'Paket Rendang Spesial Keluarga',
                      foodPrice: 45000,
                    );
                  },
                  child: const Text('OPEN_360'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_360'));
        await tester.pumpAndSettle();
        expect(find.text('Konfirmasi Pesanan Rp 135.000'), findsOneWidget);
      },
    );

    testWidgets(
      'FoodGridView live mode renders 3 canonical categories, hides fake distance, and has no AI button',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/menus') {
              return http.Response(
                jsonEncode({
                  'menus': [
                    {
                      'id': 'menu-1',
                      'store_id': 'store-1',
                      'name': 'Mie Aceh Kepiting',
                      'category': 'Makanan',
                      'price': 35000,
                      'photo_url': '',
                      'store_name': 'Banku City Resto & Cafe',
                      'is_available': true,
                      'stock': 5,
                      'store_is_open': true,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-1',
                      'store_name': 'Banku City Resto & Cafe',
                      'category': 'Restoran',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'banner_url': '',
                      'logo_url': '',
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: FoodGridView(onSelectFood: (_) {}, initialTabIndex: 1),
          ),
        );
        await tester.pumpAndSettle();

        // Zero AI button & Zero 'Sekitar Anda'
        expect(find.text('Tanya AI Menu'), findsNothing);
        expect(find.byKey(const Key('btn_ai_food_recommender')), findsNothing);
        expect(find.text('Sekitar Anda'), findsNothing);

        // Canonical 3 categories are present
        expect(find.text('Makanan'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(find.text('Minuman'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(find.text('Cemilan'), findsOneWidget);

        // No hardcoded foodNasiGoreng asset
        expect(
          find.image(const AssetImage(AppAssets.foodNasiGoreng)),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ChatScreen (driver mode) hides btn_ai_quick_replies but preserves QuickRepliesBar',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(
            home: ChatScreen(
              orderId: 'order-123',
              driverName: 'Budi Santoso',
              isCustomerService: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // btn_ai_quick_replies is removed
        expect(
          find.byKey(const ValueKey('btn_ai_quick_replies')),
          findsNothing,
        );
        expect(find.text('Saran Balasan AI'), findsNothing);

        // QuickRepliesBar is preserved with standard quick replies
        expect(find.byType(QuickRepliesBar), findsOneWidget);
        expect(find.text('Sudah di titik jemput'), findsOneWidget);
        expect(find.text('Mohon ditunggu sebentar'), findsOneWidget);
        await tester.drag(find.byType(ListView).last, const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(find.text('Terima kasih kak'), findsOneWidget);
      },
    );

    testWidgets(
      'FavoritScreen live mode hides fake distance Lokasi mitra and does not fallback to foodNasiGoreng',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/auth/me') {
              return http.Response(
                jsonEncode({
                  'user': {
                    'id': 'user-1',
                    'email': 'user@example.com',
                    'name': 'User Test',
                  },
                }),
                200,
              );
            }
            if (req.url.path == '/v1/favorites') {
              return http.Response(
                jsonEncode({
                  'favorites': [
                    {
                      'id': 'fav-store-1',
                      'target_type': 'STORE',
                      'store_id': 'store-1',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(
                jsonEncode({
                  'stores': [
                    {
                      'id': 'store-1',
                      'store_name': 'Banku City Resto & Cafe',
                      'category': 'Restoran',
                      'is_open': true,
                      'lat': 5.1801,
                      'lng': 97.1507,
                      'banner_url': '',
                      'logo_url': '',
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(const MaterialApp(home: FavoritScreen()));
        await tester.pumpAndSettle();

        // Zero fake distance
        expect(find.text('Lokasi mitra'), findsNothing);
        expect(find.text('Sekitar Anda'), findsNothing);

        // No foodNasiGoreng asset
        expect(
          find.image(const AssetImage(AppAssets.foodNasiGoreng)),
          findsNothing,
        );
      },
    );
  });

  group('Regresi 5 Temuan Pengujian HP (V1.1)', () {
    setUp(() {
      CustomerApiService.enableLocalFallback = false;
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      'AppTheme.lightTheme renders CheckoutView, VehicleSelectionSheet and ShoppingFormView with promos disabled',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(client: _emptyLiveMockClient());

        // 1. CheckoutView (Temuan 3)
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: CheckoutView(
              onBack: () {},
              onAddMoreItems: () {},
              onPlaceOrder: () {},
              cartQuantity: 1,
              subtotalPrice: 14000,
              spicyLevel: 1,
              extraEgg: false,
              kitchenNotes: '',
              deliveryFee: 5000,
              serviceFee: 2000,
              totalPrice: 21000,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PromoVoucherBar), findsNothing);
        expect(
          find.textContaining('Promo dan diskon belum tersedia'),
          findsOneWidget,
        );

        // 2. VehicleSelectionSheet (Temuan 2)
        final noteCtrl = TextEditingController();
        addTearDown(noteCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Stack(
                children: [
                  VehicleSelectionSheet(
                    pickupText: 'Jl. Medan - Banda Aceh',
                    destinationText: 'Lhokseumawe',
                    selectedVehicle: 'Flex Motor',
                    selectedVehiclePrice: 14000,
                    pickupNoteController: noteCtrl,
                    onSelectVehicle: (_, _) {},
                    onOrder: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PromoVoucherBar), findsNothing);
        expect(
          find.textContaining('Promo dan diskon belum tersedia'),
          findsOneWidget,
        );

        // 3. ShoppingFormView with 1 location (Temuan 4A)
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ShoppingFormView(
              locations: [
                FlexSendLocation(
                  name: 'Pasar Inpres',
                  address: 'Jl. Pasar Inpres',
                  items: [
                    FlexSendItem(name: 'Gula 1 kg', qty: 1, price: 15000),
                  ],
                ),
              ],
              onAddLocation: () {},
              onDeleteLocation: (_) {},
              onAddItem: (_) {},
              onStartSearching: () {},
              baseOngkir: 10000,
              extraStopFee: 0,
              itemQuotaFee: 0,
              totalOngkir: 10000,
              totalTalangan: 15000,
              totalBayar: 25000,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PromoVoucherBar), findsNothing);
        expect(
          find.textContaining('QRIS, promo dan diskon belum tersedia'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Guest Favorites saves Makanan and Cemilan locally and renders both in FavoritScreen chips',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/menus') {
              return http.Response(
                jsonEncode({
                  'menus': [
                    {
                      'id': 'menu-mie-1',
                      'stock': 5,
                      'is_available': true,
                      'store_is_open': true,
                      'store_id': 'store-1',
                      'store_name': 'Bakso Pak De',
                      'name': 'Mie Ayam Mang Joni',
                      'category': 'Makanan',
                      'price': 14000,
                      'photo_url': '',
                    },
                    {
                      'id': 'menu-donat-1',
                      'stock': 5,
                      'is_available': true,
                      'store_is_open': true,
                      'store_id': 'store-2',
                      'store_name': 'Warkop Sanger',
                      'name': 'Donat Coklat Klasik',
                      'category': 'Cemilan',
                      'price': 8000,
                      'photo_url': '',
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/stores') {
              return http.Response(jsonEncode({'stores': []}), 200);
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PilihanTerlarisSection())),
        );
        await tester.pumpAndSettle();

        final favIcons = find.byIcon(Icons.favorite_border_rounded);
        expect(favIcons, findsNWidgets(2));
        await tester.tap(favIcons.first);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
        await tester.pumpAndSettle();

        await tester.pumpWidget(const MaterialApp(home: FavoritScreen()));
        await tester.pumpAndSettle();

        // Tab Makanan shows Mie Ayam Mang Joni
        expect(find.text('Mie Ayam Mang Joni'), findsOneWidget);

        // Chip ke-4 Cemilan shows Donat Coklat Klasik
        await tester.tap(find.text('Cemilan'));
        await tester.pumpAndSettle();
        expect(find.text('Donat Coklat Klasik'), findsOneWidget);
      },
    );

    testWidgets(
      'PlacePickerBottomSheet supports keyboard onSubmitted and btn_picker_use_map_pin',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService.enableLocalFallback = true;
        String? selectedName;
        String? selectedAddr;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: ctx,
                      isScrollControlled: true,
                      builder: (_) => PlacePickerBottomSheet(
                        locationIndex: 1,
                        showStoreSuggestions: false,
                        nominatimService: OsmNominatimService(
                          httpGetOverride: (_) async => jsonEncode({
                            'display_name': 'Jl. Merdeka No. 10, Lhokseumawe',
                            'address': {
                              'road': 'Jl. Merdeka No. 10',
                              'city': 'Lhokseumawe',
                            },
                          }),
                        ),
                        onPlaceSelected: (name, addr) {
                          selectedName = name;
                          selectedAddr = addr;
                        },
                      ),
                    );
                  },
                  child: const Text('Open Picker'),
                ),
              ),
            ),
          ),
        );

        // 1. Test onSubmitted via keyboard
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Jl. Sudirman No. 5');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(selectedName, 'Jl. Sudirman No. 5');
        expect(selectedAddr, 'Jl. Sudirman No. 5');

        // 2. Test btn_picker_use_map_pin
        selectedName = null;
        selectedAddr = null;
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_picker_use_map_pin')));
        await tester.pumpAndSettle();
        expect(selectedName, isNotNull);
        expect(selectedAddr, contains('Jl. Merdeka'));
      },
    );

    test('CustomerApiService throws CustomerApiException(502) on HTML 502 Bad Gateway', () async {
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'token': 'customer-qa-token',
          'user': {'id': 'customer-qa', 'name': 'QA'},
        }),
      });
      CustomerApiService().resetForTest(
        client: MockClient((_) async {
          return http.Response(
            '<html><body>502 Bad Gateway</body></html>',
            502,
          );
        }),
      );

      await CustomerApiService().restoreSession();
      await expectLater(
        CustomerApiService().aiChat(sessionId: 'sess-1', message: 'halo'),
        throwsA(
          isA<CustomerApiException>().having(
            (e) => e.statusCode,
            'statusCode',
            502,
          ),
        ),
      );
    });
  });
}
