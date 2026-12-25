import 'payment_qa_fixture.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/favorit/presentation/pages/favorit_screen.dart';
import 'package:rideon/features/home/presentation/pages/global_search_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';
import 'package:rideon/features/flexfood/data/food_cart.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_payment_method_card.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_summary_cards.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/food_grid/food_grid_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/restaurant/restaurant_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const options = {
  'variant_group': {
    'title': 'Ukuran',
    'required': true,
    'options': [
      {'label': 'Biasa', 'price': 0},
      {'label': 'Ekstra XL', 'price': 2000},
    ],
  },
  'addons': [
    {'label': 'Sambal Hijau', 'price': 500},
  ],
};
const a = {
  'id': 'a',
  'store_id': 's',
  'name': 'Nasi',
  'price': 10000,
  'stock': 3,
  'is_available': true,
  'store_is_open': true,
  'customization_json': options,
};
const b = {
  'id': 'b',
  'store_id': 's',
  'name': 'Teh',
  'price': 5000,
  'stock': 1,
  'is_available': true,
  'store_is_open': true,
};
const store = {
  'id': 's',
  'store_name': 'Warung',
  'address': 'Jalan Toko',
  'lat': 5,
  'lng': 97,
  'is_open': true,
  'menus': [a, b],
};
const entry = {
  'storeId': 's',
  'menuId': 'a',
  'title': 'Nasi',
  'priceInt': 10000,
  'stock': 3,
  'resto': 'Warung',
  'storeLat': 5,
  'storeLng': 97,
  'customizationJson': options,
};
const restaurant = FlexFoodScreen(
  initialState: FlexFoodState.restaurant,
  initialStoreId: 's',
  initialPromoCode: 'COBA',
);
const qr = {
  'order_id': 'o',
  'reference_id': 'r',
  'status': 'PENDING',
  'payable_amount': 18000,
  'qr_svg': '<svg viewBox="0 0 21 21"><path d="M4 4h1v1H4z"/></svg>',
};

http.Response reply(Object body, [int code = 200]) =>
    http.Response(jsonEncode(body), code);

Future<void> open(WidgetTester t, Widget screen) async {
  t.view.physicalSize = const Size(432, 960);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> confirm(WidgetTester t) =>
    tap(t, find.textContaining('Konfirmasi Pesanan Rp'));
CheckoutView checkout(WidgetTester t) => t.widget(find.byType(CheckoutView));
CheckoutPaymentMethodCard payment(WidgetTester t) =>
    t.widget(find.byType(CheckoutPaymentMethodCard));
ElevatedButton purchase(WidgetTester t) => t.widget(
  find.ancestor(
    of: find.textContaining('Pesan Makanan Sekarang'),
    matching: find.byType(ElevatedButton),
  ),
);

void main() {
  final api = CustomerApiService();
  final posts = <Map<String, dynamic>>[];
  late Map<String, dynamic> catalog;
  late Map<String, dynamic> order;
  late int detailStatus;
  late int cancels;
  late bool reject;
  late bool finance;
  late Map<String, Object> quoteOverride;
  late bool expired;
  int replacements = 0;
  Completer<http.Response>? pending;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    catalog = {...store};
    order = {
      'id': 'o',
      'customer_id': 'me',
      'order_code': 'QA-FLEXFOOD',
      'payment_method': 'QRIS',
      'payment_status': 'PENDING',
      'order_version': 1,
      'status': 'CREATED',
      'service_type': 'FLEX_FOOD',
      'dropoff_address': 'Alamat A',
      'total_customer_pay': 18000,
    };
    posts.clear();
    detailStatus = 200;
    cancels = 0;
    reject = false;
    finance = true;
    quoteOverride = {};
    expired = false;
    replacements = 0;
    pending = null;
    api.resetForTest(
      client: MockClient((req) async {
        switch (req.url.path) {
          case '/v1/health':
            return reply({...qaFinanceHealth, 'finance_qa': finance});
          case '/v1/auth/login':
            return reply({
              'token': 'mock',
              'user': {
                'id': 'me',
                'phone': '6281234567890',
                'phone_verified': true,
                'has_password': true,
              },
            });
          case '/v1/auth/addresses':
            return reply({
              'addresses': [
                {
                  'id': 'home',
                  'address': 'Alamat A',
                  'label': 'Rumah',
                  'lat': 5.01,
                  'lng': 97,
                  'note': 'Pagar biru',
                  'is_default': true,
                },
              ],
            });
          case '/v1/stores/s':
            return detailStatus == 200
                ? reply({'store': catalog})
                : reply({'error': 'Katalog offline'}, detailStatus);
          case '/v1/stores':
            return reply({
              'stores': [catalog],
            });
          case '/v1/favorites':
            return reply({
              'favorites': [
                {'id': 'f', 'target_type': 'MENU', 'menu_id': 'a'},
              ],
            });
          case '/v1/menus':
            return reply({
              'menus': [
                {
                  ...a,
                  'store_name': 'Warung',
                  'store_lat': 5,
                  'store_lng': 97,
                  'images': [
                    {'image_url': AppAssets.foodNasiGoreng, 'sort_order': 0},
                    {'image_url': AppAssets.foodRendang, 'sort_order': 1},
                  ],
                },
              ],
            });
          case '/v1/orders/estimate':
            final data = jsonDecode(req.body);
            expect(data['payment_method'], 'QRIS');
            expect(data.containsKey('promo_code'), isFalse);
            return reply({
              ...data,
              'route_source': 'route',
              'delivery_fee': 2000,
              'app_service_fee': 1000,
              'total_customer_pay': data['items_subtotal'] + 3000,
              ...quoteOverride,
            });
          case '/v1/orders':
            if (req.method == 'GET') {
              return reject
                  ? reply({'error': 'Lookup offline'}, 503)
                  : reply({'orders': []});
            }
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            posts.add(body);
            if (reject) return reply({'error': 'Harga atau stok berubah'}, 409);
            if (pending != null) return pending!.future;
            order['total_customer_pay'] = body['expected_total'];
            return reply({'order': order});
          case '/v1/orders/o':
            return reply({'order': order});
          case '/v1/orders/o/payment-replacement':
            replacements++;
            expired = false;
            order['order_version'] = 2;
            return reply({}, 503);
          case '/v1/orders/o/payment':
            if (expired) return reply(qaPayment(order, status: 'EXPIRED'));
            if (replacements > 0) {
              return reply(
                qaPayment(order, attemptId: 'next', reference: 'QA-next'),
              );
            }
            return reply(
              order['payment_status'] == 'PAID'
                  ? qaPaymentSummary('PAID')
                  : qaPayment(order, reference: 'r'),
            );
          case '/v1/orders/o/status':
            cancels++;
            if (order['payment_status'] == 'PAID') {
              return reply({'error': 'Lunas'}, 409);
            }
            order.addAll({'status': 'CANCELLED', 'order_version': 2});
            return reply({'order': order});
          default:
            return reply({});
        }
      }),
    );
    await api.login('me', 'mock');
  });
  tearDown(() => api.resetForTest());

  test('missing identity, stock, effective flags and malformed prices cannot produce an order', () async {
    for (final invalid in [
      {...a, 'stock': null},
      {...a, 'price': 'Rp 10.000'},
      {...a, 'price': 0},
      {...a, 'store_is_open': false},
      {...a, 'is_available': false},
      {...a, 'name': ' '},
      {...a, 'id': ''},
      {...a, 'store_id': ''},
    ]) {
      expect(PublicMenuItem.fromJson(invalid).canOrder, isFalse);
    }
    for (final item in const [
      CustomerOrderItem(itemName: 'Nasi', unitPrice: 10000, qty: 1),
      CustomerOrderItem(menuId: 'a', itemName: ' ', unitPrice: 10000, qty: 1),
      CustomerOrderItem(
        menuId: 'a',
        itemName: 'Nasi',
        unitPrice: 10000,
        qty: 2,
      ),
    ]) {
      await expectLater(
        api.createOrder(
          serviceType: 'FLEX_FOOD',
          paymentMethod: 'QRIS',
          expectedTotal: 10000,
          storeId: 's',
          pickupAddress: 'Jalan Toko',
          dropoffAddress: 'Alamat A',
          items: [item],
          itemsSubtotal: 10000,
        ),
        throwsA(
          isA<CustomerApiException>().having(
            (e) => e.message,
            'message',
            CustomerEnvironment.qa
                ? 'Periksa restoran, menu, jumlah dan harga pesanan.'
                : 'Pesanan baru belum tersedia. Buka Aktivitas untuk melihat pesanan sebelumnya.',
          ),
        ),
      );
    }
    expect(posts, isEmpty);
  });

  for (final screen in const <Widget>[
    MainScreen(),
    GlobalSearchScreen(initialQuery: 'Nas', autofocus: false),
    FavoritScreen(),
  ]) {
    testWidgets(
      'NAV-02 ${screen.runtimeType}: gallery, required variant, dismiss without cart',
      (t) async {
        await open(t, screen);
        await tap(t, find.text('Nasi').first);
        expect(find.text('Pilih Ukuran'), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        await t.drag(
          find.byKey(const ValueKey('menu_photo_gallery')),
          const Offset(-450, 0),
        );
        await t.pumpAndSettle();
        expect(find.text('2/2'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        t.widget<FoodGridView>(find.byType(FoodGridView)).onSelectRestaurant!(
          's',
          'Warung',
        );
        await t.pumpAndSettle();
        expect(find.text('Lihat Keranjang'), findsNothing);
        expect(posts, isEmpty);
      },
    );
  }

  test(
    'labels, add-ons and kitchen text identify rows; stock spans all variants',
    () {
      final menu = PublicStore.fromJson(catalog);
      CustomerOrderItem row(
        String variant, {
        String notes = '',
        bool extra = false,
      }) => CustomerOrderItem(
        menuId: 'a',
        itemName: 'Nasi',
        qty: 1,
        unitPrice: 10000 + (variant == 'Biasa' ? 0 : 2000) + (extra ? 500 : 0),
        variant: variant,
        addons: extra ? ['Sambal Hijau'] : [],
        notes: notes,
      );
      final first = row('Biasa');
      final cart = FoodCart(menu)
          .add(first)
          .add(first)
          .add(row('Ekstra XL', extra: true));
      expect(cart.items.length, 2);
      expect(cart.quantity, 3);
      expect(cart.problem, isNull);
      expect(cart.subtotal, 32500);
      final edited = cart
          .add(row('Biasa', notes: 'Pisah'))
          .add(row('Biasa', extra: true));
      expect(edited.items.length, 4);
      expect(edited.problem, contains('tersisa 3'));
      expect(cart.quantity, 3);
      expect(FoodCart(menu).add(row('ekstra xl')).problem, isNotNull);
      expect(FoodCart(menu).add(row('')).problem, isNotNull);
      expect(
        cart
            .refreshed(
              PublicStore.fromJson({
                ...catalog,
                'menus': [b],
              }),
            )
            .problem,
        isNotNull,
      );
      final json = cart.items.last.toJson();
      expect(json['name'], 'Nasi');
      expect(CustomerOrderItem.fromJson(json).addons, ['Sambal Hijau']);
      expect(CustomerOrderItem.fromJson(json).variant, 'Ekstra XL');
    },
  );

  testWidgets(
    'NAV-02 entry dismissal and rejected restaurant replacement leave the cart intact',
    (t) async {
      await open(t, const FlexFoodScreen(initialFood: entry));
      expect(find.text('Pilih Ukuran'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final grid = t.widget<FoodGridView>(find.byType(FoodGridView));
      expect(grid.onOpenCart, isNull);
      grid.onSelectRestaurant!('s', 'Warung');
      await t.pumpAndSettle();
      expect(find.text('Lihat Keranjang'), findsNothing);
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      checkout(t).onBack();
      await t.pumpAndSettle();
      await tap(t, find.text('+Tambah').first);
      await tap(t, find.text('Ekstra XL'));
      await t.enterText(find.byType(TextField).last, 'Buang ini');
      await t.drag(find.byType(BottomSheet), const Offset(0, 850));
      await t.pumpAndSettle();
      expect(find.text('1 Pesanan Rp 5.000'), findsOneWidget);
      t.widget<RestaurantView>(find.byType(RestaurantView)).onBack();
      await t.pumpAndSettle();
      for (final accept in [false, true]) {
        t.widget<FoodGridView>(find.byType(FoodGridView)).onSelectFood({
          ...entry,
          'storeId': 'other',
          'resto': 'Resto B',
        });
        await t.pumpAndSettle();
        expect(find.text('Buang ini'), findsNothing);
        await tap(t, find.text('Biasa'));
        await confirm(t);
        expect(find.text('Ganti restoran?'), findsOneWidget);
        await tap(t, find.text(accept ? 'Ganti restoran' : 'Batal'));
        if (!accept) {
          await tap(t, find.text('Lihat Keranjang'));
          expect(checkout(t).items.single.menuId, 'b');
          checkout(t).onBack();
          await t.pumpAndSettle();
        }
      }
      expect(checkout(t).storeId, 'other');
      expect(checkout(t).items.single.menuId, 'a');
      expect(posts, isEmpty);
    },
  );

  testWidgets(
    'A x2 + B x1: reopen, edit, remove and submit exact prices, labels and separate notes',
    (t) async {
      await open(t, restaurant);
      await tap(t, find.text('+Tambah').first);
      await tap(t, find.text('Ekstra XL'));
      await tap(t, find.text('Sambal Hijau'));
      await t.enterText(find.byType(TextField).last, 'Tanpa garam');
      await tap(t, find.byIcon(Icons.add));
      await confirm(t);
      await tap(t, find.text('Tambah menu lain dari restoran ini'));
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      expect(checkout(t).subtotalPrice, 30000);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.text('Lihat Keranjang'));
      await tap(t, find.byTooltip('Kurangi Nasi'));
      expect(checkout(t).subtotalPrice, 17500);
      await tap(t, find.byTooltip('Tambah Nasi'));
      await tap(t, find.byTooltip('Tambah Teh'));
      expect(checkout(t).subtotalPrice, 30000);
      await tap(t, find.byTooltip('Hapus Teh'));
      expect(checkout(t).subtotalPrice, 25000);
      await tap(t, find.text('Tambah menu lain dari restoran ini'));
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      expect(find.text('Catatan dapur: Tanpa garam'), findsOneWidget);
      if (!CustomerEnvironment.qa) {
        expect(purchase(t).onPressed, isNull);
        expect(checkout(t).estimate, isNull);
        expect(posts, isEmpty);
        expect(find.byType(FoodTrackingView), findsNothing);
        return;
      }
      purchase(t).onPressed!();
      await t.pump();
      await t.pump();
      final body = posts.single;
      expect(body['store_id'], 's');
      expect(body['payment_method'], 'QRIS');
      expect(body.containsKey('promo_code'), isFalse);
      expect(body['pickup_address'], 'Jalan Toko');
      expect(body['pickup_lat'], 5);
      expect(body['dropoff_lat'], 5.01);
      expect(body['items_subtotal'], 30000);
      expect(body['expected_total'], 33000);
      expect(body['notes'], 'Pagar biru');
      final items = body['items'] as List;
      expect(items.length, 2);
      expect(items.first['menu_id'], 'a');
      expect(items.first['name'], 'Nasi');
      expect(items.first['qty'], 2);
      expect(items.first['unit_price'], 12500);
      expect(items.first['variant'], 'Ekstra XL');
      expect(items.first['addons'], ['Sambal Hijau']);
      expect(items.first['notes'], 'Tanpa garam');
      expect(items.last['menu_id'], 'b');
      expect(items.last['unit_price'], 5000);
      expect(items.last['qty'], 1);
      expect(items.last['notes'], '');
      expect(find.byType(FoodTrackingView), findsNothing);
      order.addAll({
        'order_version': 2,
        'payment_status': 'PAID',
        'status': 'WAITING_STORE_CONFIRM',
      });
      await tap(t, find.text('Cek status pembayaran'));
      await tap(t, find.text('Lanjutkan pesanan'));
      expect(
        t.widget<FoodTrackingView>(find.byType(FoodTrackingView)).items.length,
        2,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'U05: 503 is not open, empty or promo-ready; retry distinguishes closed and sold out',
    (t) async {
      detailStatus = 503;
      await open(t, restaurant);
      expect(find.textContaining('Katalog offline'), findsOneWidget);
      expect(find.text('Buka'), findsNothing);
      expect(find.textContaining('COBA'), findsNothing);
      expect(find.text('Belum ada menu tersedia'), findsNothing);
      detailStatus = 200;
      catalog['is_open'] = false;
      await tap(t, find.text('Coba lagi'));
      expect(find.text('Tutup'), findsWidgets);
      expect(find.text('+Tambah'), findsNothing);
      expect(find.textContaining('COBA'), findsNothing);
      catalog['is_open'] = true;
      catalog['menus'] = [
        {...a, 'stock': 0},
        {...b, 'store_is_open': false},
        {...b, 'is_available': false},
      ];
      await t.pumpWidget(const SizedBox());
      await open(t, restaurant);
      expect(find.text('Buka'), findsOneWidget);
      expect(find.text('+Tambah'), findsNothing);
      expect(find.textContaining('COBA'), findsNothing);
      catalog['menus'] = [];
      await t.pumpWidget(const SizedBox());
      await open(t, restaurant);
      expect(find.text('Belum ada menu tersedia'), findsOneWidget);
    },
  );

  testWidgets(
    'F4 Food blocks unavailable finance and invalid quotes, including a flag change before create',
    (t) async {
      finance = false;
      await open(t, restaurant);
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      expect(purchase(t).onPressed, isNull);
      expect(find.textContaining('Pembayaran belum tersedia'), findsOneWidget);
      finance = true;
      for (final invalid in [
        {'discount_amount': 500},
        {'total_customer_pay': 0},
      ]) {
        quoteOverride = invalid;
        await tap(t, find.text('Muat ulang menu dan tarif'));
        expect(purchase(t).onPressed, isNull);
        expect(find.textContaining('Tarif harus positif'), findsOneWidget);
      }
      quoteOverride = {};
      await tap(t, find.text('Muat ulang menu dan tarif'));
      final buy = purchase(t).onPressed!;
      finance = false;
      buy();
      await t.pumpAndSettle();
      expect(purchase(t).onPressed, isNull);
      expect(find.textContaining('Periksa pesanan di Aktivitas'), findsWidgets);
      expect(posts, isEmpty);
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'F4 Food reconciles replacement on the existing checkout after 503',
    (t) async {
      expired = true;
      await open(t, restaurant);
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      purchase(t).onPressed!();
      await t.pumpAndSettle();
      expect(find.text('Ganti ke tunai'), findsNothing);
      await tap(t, find.text('Ganti QRIS kedaluwarsa'));
      expect(find.text('Referensi tagihan: QA-next'), findsOneWidget);
      expect(find.byType(FoodTrackingView), findsNothing);
      expect(api.activeOrder.value?.id, 'o');
      expect(api.activeOrder.value?.orderVersion, 2);
      expect(replacements, 1);
      expect(posts, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    '409 blocks retries until refreshed; zero stock stays blocked and price requires new consent',
    (t) async {
      reject = true;
      await open(t, restaurant);
      await tap(t, find.text('+Tambah').last);
      await confirm(t);
      final buy = purchase(t).onPressed!;
      buy();
      await t.pumpAndSettle();
      expect(find.textContaining('Harga atau stok berubah'), findsWidgets);
      buy();
      payment(t).onSelectMethod('qris');
      await t.pumpAndSettle();
      expect(posts.length, 1);
      catalog['menus'] = [
        {...b, 'stock': 0},
      ];
      await tap(t, find.text('Muat ulang menu dan tarif'));
      expect(purchase(t).onPressed, isNull);
      expect(find.text('Teh tidak tersedia.'), findsOneWidget);
      catalog['menus'] = [
        {...b, 'price': 6500},
      ];
      await tap(t, find.text('Muat ulang menu dan tarif'));
      expect(checkout(t).totalPrice, 9500);
      expect(posts.length, 1);
      reject = false;
      purchase(t).onPressed!();
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(
        find.textContaining('Total sebelumnya Rp 8000. Total terbaru Rp 9500.'),
        findsOneWidget,
      );
      await t.tap(find.text('Periksa lagi'));
      await t.pumpAndSettle();
      expect(posts.length, 1);
      purchase(t).onPressed!();
      await t.pumpAndSettle();
      expect(posts.length, 1);
      await t.tap(find.text('Setujui pesanan'));
      await t.pump();
      expect(posts.length, 2);
      expect(posts.last['expected_total'], 9500);
      expect(posts.last['items'].single['unit_price'], 6500);
      await t.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'Checkout QRIS → restart → Aktivitas: recover the same bill after lost response',
    (t) async {
      const ordersPath = '/v1/orders';
      const detailPath = '$ordersPath/o';
      const paymentPath = '$detailPath/payment';
      final requests = <String>[];
      var created = false;
      var prepared = false;
      var settleOnRead = false;
      final server = MockClient((req) async {
        final path = req.url.path;
        requests.add('${req.method} $path');
        switch (path) {
          case '/v1/health':
            return reply(qaFinanceHealth);
          case '/v1/auth/me':
            return reply({
              'user': {'id': 'me', 'role': 'CUSTOMER', 'status': 'ACTIVE'},
            });
          case ordersPath:
            if (req.method == 'POST') {
              final data = jsonDecode(req.body) as Map<String, dynamic>;
              if (created) return reply({'error': 'Duplicate order'}, 409);
              created = true;
              order['idempotency_key'] = data['idempotency_key'];
              order['total_customer_pay'] = data['expected_total'];
              return reply({'order': order}, 201);
            }
            return reply({
              'orders': [if (created) order],
              'next_cursor': null,
            });
          case detailPath:
            return reply({'order': order});
          case paymentPath:
            if (req.method == 'POST') {
              if (prepared) return reply({'error': 'Duplicate attempt'}, 409);
              prepared = true;
              throw http.ClientException('Response lost after commit');
            }
            if (settleOnRead) {
              order.addAll({
                'status': 'WAITING_STORE_CONFIRM',
                'payment_status': 'PAID',
                'order_version': 2,
              });
            }
            if (order['payment_status'] == 'PAID') {
              return reply(qaPaymentSummary('PAID'));
            }
            return reply(
              prepared
                  ? qaPayment(order, reference: 'REF-EXISTING')
                  : qaPaymentSummary('NOT_AVAILABLE'),
            );
          default:
            return reply({});
        }
      });
      api.resetForTest(client: server);
      await api.restoreSession();
      await open(
        t,
        CheckoutView(
          storeId: 's',
          menuId: 'a',
          foodTitle: 'Nasi',
          restaurantName: 'Warung',
          pickupLat: 5,
          pickupLng: 97,
          dropoffLat: 5.01,
          dropoffLng: 97,
          deliveryAddress: 'Alamat A',
          deliveryNotes: '-',
          cartQuantity: 1,
          subtotalPrice: 15000,
          estimate: OrderEstimate(
            serviceType: 'FLEX_FOOD',
            vehicleType: 'MOTOR',
            routeSource: 'route',
            itemsSubtotal: 15000,
            totalCustomerPay: 18000,
          ),
          deliveryFee: 2000,
          serviceFee: 1000,
          totalPrice: 18000,
          onBack: () {},
          onAddMoreItems: () {},
          onPlaceOrder: () => fail('Do not start tracking before confirmation'),
        ),
      );
      await tap(t, find.textContaining('Pesan Makanan Sekarang'));
      expect(created, isTrue);
      expect(prepared, isTrue);
      expect(
        find.textContaining('Gagal memverifikasi pembayaran'),
        findsOneWidget,
      );
      final writes = requests.where((r) => r.startsWith('POST')).toList();
      expect(writes, ['POST $ordersPath', 'POST $paymentPath']);

      await t.pumpWidget(const SizedBox());
      api.resetForTest(client: server);
      expect(api.activeOrder.value, isNull);
      await api.restoreSession();
      await open(t, const AktivitasScreen());
      expect(api.activeOrder.value?.id, 'o');
      await tap(t, find.text('Cek pembayaran'));
      expect(find.text('Transaksi QA-FLEXFOOD'), findsOneWidget);
      expect(
        find.text('Referensi tagihan: REF-EXISTING'),
        findsOneWidget,
        reason:
            'Requests: $requests. Payment error: ${find.textContaining('Gagal memverifikasi pembayaran').evaluate().isNotEmpty}',
      );
      expect(find.text('Siapkan tagihan'), findsNothing);
      expect(find.text('Lanjutkan pelacakan'), findsNothing);

      // The detail GET still sees PENDING; the payment GET sees the commit.
      final since = requests.length;
      settleOnRead = true;
      await tap(t, find.byKey(const ValueKey('btn_check_qris_status')));
      expect(
        requests.skip(since).where((r) => r.startsWith('GET $detailPath')),
        ['GET $detailPath', 'GET $paymentPath', 'GET $detailPath'],
      );
      expect(api.activeOrder.value?.id, 'o');
      expect(api.activeOrder.value?.paymentStatus, 'PAID');
      expect(find.text('Referensi tagihan: REF-EXISTING'), findsNothing);
      expect(find.text('Lanjutkan pelacakan'), findsOneWidget);
      expect(requests.where((r) => !r.startsWith('GET ')), writes);
      await t.pumpWidget(const SizedBox());
    },
    skip: !CustomerEnvironment.qa,
  );

  for (final paid in [false, true]) {
    testWidgets(
      'U09: submitted address survives rebuild and cancel race (paid: $paid)',
      (t) async {
        pending = Completer<http.Response>();
        var cancelled = 0;
        CheckoutView view(String address) => CheckoutView(
          storeId: 's',
          menuId: 'a',
          foodTitle: 'Nasi',
          restaurantName: 'Warung',
          pickupLat: 5,
          pickupLng: 97,
          dropoffLat: address == 'Alamat A' ? 5.01 : 5.02,
          dropoffLng: 97,
          deliveryAddress: address,
          deliveryNotes: address,
          cartQuantity: 1,
          subtotalPrice: 15000,
          estimate: OrderEstimate(
            serviceType: 'FLEX_FOOD',
            vehicleType: 'MOTOR',
            routeSource: 'route',
            itemsSubtotal: 15000,
            totalCustomerPay: address == 'Alamat A' || paid ? 18000 : 20000,
          ),
          deliveryFee: address == 'Alamat A' || paid ? 2000 : 4000,
          serviceFee: 1000,
          totalPrice: address == 'Alamat A' || paid ? 18000 : 20000,
          onBack: () {},
          onAddMoreItems: () => fail('cart must stay frozen'),
          onPlaceOrder: () {},
          onOrderCancelled: () => cancelled++,
        );
        await open(t, view('Alamat A'));
        purchase(t).onPressed!();
        await t.pump();
        await t.pumpWidget(MaterialApp(home: view('Alamat B')));
        expect(
          t
              .widget<CheckoutAddressCard>(find.byType(CheckoutAddressCard))
              .deliveryAddress,
          'Alamat A',
        );
        pending!.complete(
          reply({
            'order': {...order, 'qris': qr},
          }),
        );
        // The pending QR card animates continuously.
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        expect(posts.single['dropoff_address'], 'Alamat A');
        expect(payment(t).totalPrice, 18000);
        expect(payment(t).panel, isNotNull);
        expect(find.textContaining('Alamat B'), findsNothing);
        expect(find.text('Tambah menu lain dari restoran ini'), findsNothing);
        await t.tap(find.text('Ubah'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        if (paid) {
          order.addAll({
            'payment_status': 'PAID',
            'order_version': 2,
            'dropoff_address': 'Alamat server',
          });
        }
        await t.tap(find.text('Batalkan pesanan'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        expect(cancels, 1);
        expect(cancelled, paid ? 0 : 1);
        expect(payment(t).isQrScannedAndPaid, paid);
        expect(find.text('Referensi tagihan: r'), findsNothing);
        expect(
          t
              .widget<CheckoutAddressCard>(find.byType(CheckoutAddressCard))
              .deliveryAddress,
          paid ? 'Alamat server' : 'Alamat B',
        );
        expect(posts.length, 1);
        await t.pumpWidget(const SizedBox());
      },
      skip: !CustomerEnvironment.qa,
    );
  }
}
