import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/catalog_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/favorit/presentation/pages/favorit_screen.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:rideon/features/home/presentation/pages/global_search_screen.dart';
import 'package:rideon/features/home/presentation/pages/promo_detail_screen.dart';
import 'package:rideon/features/home/presentation/pages/wisata_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _menu = {
  'id': 'menu-1',
  'store_id': 'store-1',
  'store_name': 'Warung QA',
  'name': 'Roti Kopi',
  'category': 'Makanan Utama',
  'price': 20000,
  'stock': 5,
  'is_available': true,
  'store_is_open': true,
  'rating_avg': 4.99,
};
const _promo = {
  'id': 'promo-1',
  'title': 'Promo QA',
  'code': 'HEMATQA',
  'is_active': true,
  'service_type': 'ALL',
  'discount_type': 'FIXED',
  'discount_value': 500,
};

http.Response _json(Object data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);

Future<void> _open(WidgetTester t, Widget screen, {double scale = 1}) async {
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: screen,
    ),
  );
  await t.pump();
}

void main() {
  final api = CustomerApiService();
  setUp(() {
    CustomerApiService.enableLocalFallback = false;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(api.resetForTest);

  test(
    'C11 a partial catalog does not prove price, stock, rating or open status',
    () {
      final store = PublicStore.fromJson({'rating_avg': 5});
      expect(store.statusLabel, 'Status belum tersedia');
      expect(store.openTime, isEmpty);
      expect(store.ratingLabel, 'Belum ada ulasan');
      final menu = PublicMenuItem.fromJson({..._menu}..remove('stock'));
      expect(menu.category, 'Makanan');
      expect(menu.availabilityKnown, isFalse);
      expect(menu.canOrder, isFalse);
      expect(menu.ratingAvg, 0);
      expect(catalogMenuCategory(' Camilan '), 'Cemilan');
      expect(catalogRatingLabel(3.5, 2), '3.5 (2 ulasan)');
    },
  );

  test(
    'Missing detail or favorites records are not successful empty results',
    () async {
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'token': 'fixture',
          'user': {'id': 'customer-1'},
        }),
      });
      var complete = false;
      api.resetForTest(
        client: MockClient(
          (request) async => switch (request.url.path) {
            '/v1/stores/store-1' => _json({
              'store': {
                'id': 'store-1',
                'store_name': 'Warung QA',
                'is_open': true,
                if (complete) 'menus': [],
              },
            }),
            '/v1/favorites' => _json({if (complete) 'favorites': []}),
            _ => _json({}, 404),
          },
        ),
      );
      await api.restoreSession();
      await expectLater(
        api.getStoreDetail('store-1'),
        throwsA(isA<CustomerApiException>()),
      );
      await expectLater(
        api.getFavorites(),
        throwsA(isA<CustomerApiException>()),
      );
      complete = true;
      expect((await api.getStoreDetail('store-1')).menus, isEmpty);
      expect(await api.getFavorites(), isEmpty);
    },
  );

  testWidgets(
    'Favorite aliases use the official category; retry keeps a saved menu',
    (t) async {
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'token': 'fixture',
          'user': {'id': 'customer-1'},
        }),
      });
      var offline = false;
      api.resetForTest(
        client: MockClient(
          (request) async => switch (request.url.path) {
            '/v1/favorites' => _json({
              'favorites': [
                {
                  'id': 'fav-1',
                  'target_type': 'MENU',
                  'store_id': 'store-1',
                  'menu_id': 'menu-1',
                },
              ],
            }),
            '/v1/auth/addresses' => _json({'addresses': []}),
            '/v1/menus' =>
              offline
                  ? _json({}, 503)
                  : _json({
                      'menus': [_menu],
                    }),
            '/v1/stores' => _json({'stores': []}),
            '/v1/promotions' => _json({'promotions': []}),
            _ => _json({}, 404),
          },
        ),
      );
      await api.restoreSession();
      await _open(t, const FavoritScreen());
      await t.pumpAndSettle();
      expect(find.text('Roti Kopi'), findsOneWidget);
      offline = true;
      CustomerApiService.favoriteChangeNotifier.value++;
      await t.pumpAndSettle();
      expect(find.text('Favorit gagal dimuat.'), findsOneWidget);
      expect(find.text('Roti Kopi'), findsOneWidget);
      offline = false;
      await t.tap(find.text('Coba lagi'));
      await t.pumpAndSettle();
      expect(find.text('Favorit gagal dimuat.'), findsNothing);
      await t.tap(find.text('Minuman'));
      await t.pumpAndSettle();
      expect(find.text('Roti Kopi'), findsNothing);
      await t.tap(find.text('Cari Minuman'));
      await t.pumpAndSettle();
      final food = t.widget<FlexFoodScreen>(find.byType(FlexFoodScreen));
      expect(food.initialCatalogTab, 1);
      expect(food.initialMenuCategory, 'Minuman');
    },
  );

  testWidgets('Home reloads a published banner and only ranks positive sales', (
    t,
  ) async {
    var revision = 0;
    api.resetForTest(
      client: MockClient(
        (request) async => switch (request.url.path) {
          '/v1/media/platform/beranda' => _json({
            'image_url': revision == 0
                ? AppAssets.wisataRanuKumbolo
                : AppAssets.foodRendang,
          }),
          '/v1/menus' => _json({
            'menus': [
              {..._menu, 'sold_count': revision == 0 ? 0 : 4},
              {
                ..._menu,
                'id': 'menu-2',
                'name': 'Menu Tanpa Penjualan',
                'sold_count': 0,
              },
            ],
          }),
          '/v1/promotions' => _json({'promotions': []}),
          '/v1/tourism' => _json({'destinations': []}),
          _ => _json({}, 404),
        },
      ),
    );
    await _open(t, const BerandaScreen());
    await t.pumpAndSettle();
    Finder banner(String asset) => find.descendant(
      of: find.byType(HeaderBannerView),
      matching: find.byWidgetPredicate(
        (w) => w is RideOnNetworkImage && w.imageUrl == asset,
      ),
    );
    expect(banner(AppAssets.wisataRanuKumbolo), findsOneWidget);
    expect(find.text('Pilihan menu'), findsOneWidget);
    expect(find.text('Menu Tanpa Penjualan'), findsOneWidget);
    expect(find.textContaining('4.99'), findsNothing);
    revision++;
    await t.drag(find.byType(CustomScrollView), const Offset(0, 330));
    await t.pumpAndSettle();
    expect(banner(AppAssets.foodRendang), findsOneWidget);
    expect(find.text('Terlaris minggu ini (WIB)'), findsOneWidget);
    expect(find.text('Menu Tanpa Penjualan'), findsNothing);
  });

  testWidgets('Search keeps other results on 503 and ignores a delayed query', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.view.viewInsets = const FakeViewPadding(bottom: 180);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetViewInsets);
    final old = Completer<http.Response>();
    final requests = <Uri>[];
    var promoOffline = true;
    api.resetForTest(
      client: MockClient((request) async {
        requests.add(request.url);
        switch (request.url.path) {
          case '/v1/menus':
            if (request.url.queryParameters['q'] == 'lama') return old.future;
            return _json({
              'menus': [_menu],
            });
          case '/v1/stores':
            return _json({'stores': []});
          case '/v1/tourism':
            return _json({'destinations': []});
          case '/v1/promotions':
            return promoOffline ? _json({}, 503) : _json({'promotions': []});
          default:
            return _json({}, 404);
        }
      }),
    );
    await _open(
      t,
      const GlobalSearchScreen(autofocus: false, initialQuery: 'lama'),
      scale: 1.35,
    );
    await t.pump(const Duration(milliseconds: 300));
    final input = find.byKey(const Key('input_global_search'));
    await t.enterText(input, 'kopi');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    old.complete(
      _json({
        'menus': [
          {..._menu, 'name': 'Hasil Lama'},
        ],
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('Roti Kopi'), findsOneWidget);
    expect(find.text('Hasil Lama'), findsNothing);
    expect(find.text('Gagal memuat promo.'), findsOneWidget);
    promoOffline = false;
    await t.tap(find.text('Coba lagi'));
    await t.pumpAndSettle();
    expect(find.text('Gagal memuat promo.'), findsNothing);
    final chip = find.byKey(const ValueKey('global_filter_minuman'));
    await t.ensureVisible(chip);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(requests.last.queryParameters, {'q': 'kopi', 'category': 'Minuman'});
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'A general promo offers services and expired promo does not navigate',
    (t) async {
      var active = false;
      api.resetForTest(
        client: MockClient(
          (request) async => _json({
            'promotions': [if (active) _promo],
          }),
        ),
      );
      final promo = PromoItemModel.fromPromotion(
        PromotionItem.fromJson(_promo),
      );
      await _open(t, PromoDetailScreen(promo: promo));
      final use = find.byKey(const Key('btn_use_promo_now'));
      await t.tap(use);
      await t.pumpAndSettle();
      expect(find.text('Kode promo ini sudah tidak tersedia.'), findsOneWidget);
      expect(find.byType(FlexRideScreen), findsNothing);
      active = true;
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.tap(use);
      await t.pumpAndSettle();
      expect(find.text('Pilih layanan tanpa promo'), findsOneWidget);
      expect(find.text('FlexRide'), findsOneWidget);
      expect(find.text('FlexFood'), findsOneWidget);
      await t.tap(find.text('FlexSend'));
      await t.pumpAndSettle();
      expect(
        t.widget<FlexSendScreen>(find.byType(FlexSendScreen)).initialPromoCode,
        isNull,
      );
    },
  );

  testWidgets(
    'Saved address in FlexSend carries the second address without a delete action',
    (t) async {
      final writes = <String>[];
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'token': 'fixture',
          'user': {'id': 'customer-1'},
        }),
      });
      api.resetForTest(
        client: MockClient((request) async {
          if (request.method != 'GET') writes.add(request.method);
          return switch (request.url.path) {
            '/v1/favorites' => _json({'favorites': []}),
            '/v1/addresses' || '/v1/auth/addresses' => _json({
              'addresses': [
                {
                  'id': 'address-1',
                  'label': 'Alamat Satu',
                  'address': 'Gang Pertama',
                  'lat': 5.1,
                  'lng': 97.1,
                  'is_default': true,
                },
                {
                  'id': 'address-2',
                  'label': 'Alamat Dua',
                  'address': 'Gang Kedua',
                  'lat': 5.2,
                  'lng': 97.2,
                },
              ],
            }),
            _ => _json({}, 404),
          };
        }),
      );
      await api.restoreSession();
      await _open(t, const FavoritScreen());
      await t.pumpAndSettle();
      await t.tap(find.text('FlexSend').first);
      await t.pumpAndSettle();
      expect(find.text('Alamat Dua'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
      final second = find.text('Gunakan alamat').last;
      await t.ensureVisible(second);
      await t.tap(second);
      await t.pumpAndSettle();
      final page = t.widget<FlexSendScreen>(find.byType(FlexSendScreen));
      expect(page.initialDropoffAddress, 'Gang Kedua');
      expect(page.initialDropoffLat, 5.2);
      expect(writes, isEmpty);
    },
  );

  testWidgets('Wisata sends the admin pin, not a default pickup', (t) async {
    api.resetForTest(client: MockClient((_) async => _json({}, 404)));
    final wisata = WisataItemModel.fromDestination(
      const TourismDestination(
        id: 'qa-wisata',
        title: 'Wisata QA',
        description: 'Lokasi dari admin',
        lat: 5.2,
        lng: 97.2,
      ),
    );
    await _open(t, WisataDetailScreen(wisata: wisata));
    await t.pumpAndSettle();
    final action = find.textContaining('FlexRide').last;
    await t.ensureVisible(action);
    await t.tap(action);
    await t.pumpAndSettle();
    final page = t.widget<FlexRideScreen>(find.byType(FlexRideScreen));
    expect(page.initialDropoffLat, 5.2);
    expect(page.initialDropoffLng, 97.2);
    expect(page.initialPickup, isNull);
  });
}
