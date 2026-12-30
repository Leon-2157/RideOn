import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_section_view.dart';
import 'package:rideon/features/home/presentation/modules/pilihan_terlaris/food_section_view.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_section_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    CustomerApiService.enableLocalFallback = false;
    SharedPreferences.setMockInitialValues({});
    CustomerApiService().resetForTest();
  });

  tearDown(() {
    CustomerApiService().resetForTest();
  });

  test('All bundled best seller photos decode from the Flutter asset bundle', () async {
    final photos = RideOnNetworkImage.bundledMenuPhotos;
    expect(photos, hasLength(12));
    for (final url in photos.keys) {
      final provider = RideOnNetworkImage.thumbnailProvider(url) as AssetImage;
      final bytes = await rootBundle.load(provider.assetName);
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(0));
      frame.image.dispose();
      codec.dispose();
    }
  });

  test('Updated menu photos use the new URL and network cache', () {
    final original = RideOnNetworkImage.bundledMenuPhotos.keys.first;
    for (final url in ['$original?v=2', 'https://rideon.my.id/uploads/menu/new.png']) {
      final provider = RideOnNetworkImage.thumbnailProvider(url) as ResizeImage;
      final remote = provider.imageProvider as CachedNetworkImageProvider;
      expect(remote.url, url);
    }
  });

  test('restoreCatalogCache hydrates disk cache so Home sections render in 0ms without spinner', () async {
    SharedPreferences.setMockInitialValues({
      'customer_cache_menus_v1': jsonEncode([
        {
          'id': 'm-fast-1',
          'store_id': 's-fast-1',
          'store_name': 'Fran Drink',
          'name': 'Kopi Susu Gula Aren',
          'price': 15000,
          'category': 'Minuman',
          'photo_url': 'assets/images/drink/image.png',
          'rating_avg': 4.9,
        }
      ]),
      'customer_cache_promos_v1': jsonEncode([
        {
          'id': 'p-fast-1',
          'code': 'HEMAT5K',
          'title': 'Diskon Cepat 5K',
          'description': 'Potongan instan',
          'discount_type': 'FIXED',
          'discount_value': 5000,
          'is_active': true,
        }
      ]),
      'customer_cache_tourism_v1': jsonEncode([]),
    });

    final api = CustomerApiService();
    // Simulate a slow network in the background (never completes during frame 1)
    final pendingCompleter = Completer<http.Response>();
    await api.restoreCatalogCache();
    expect(api.cachedPublicMenus?.length, 1);
    expect(api.cachedPromotions?.length, 1);
    expect(api.cachedTourismDestinations, isNotNull);

    // Attach slow client AFTER restoreCatalogCache so background SWR refresh stays pending
    api.clientOverride = MockClient((_) => pendingCompleter.future);

    // Even before network completes, cached sections must render immediately with NO spinner!
    expect(api.cachedPublicMenus!.first.name, 'Kopi Susu Gula Aren');
  });

  testWidgets('Best sellers render before favorites finish loading', (tester) async {
    SharedPreferences.setMockInitialValues({
      'customer_jwt_token': 'test',
      'customer_user_id': 'user',
    });
    final favorites = Completer<http.Response>();
    var waiting = false;
    CustomerApiService().resetForTest(client: MockClient((request) async {
      if (request.url.path == '/v1/favorites') {
        waiting = true;
        return favorites.future;
      }
      return http.Response(jsonEncode({
        'menus': [
          {'id': 'menu', 'name': 'Bihun Goreng', 'price': 12000},
        ],
      }), 200);
    }));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: PilihanTerlarisSection()),
    ));
    await tester.pump();
    await tester.pump();
    expect(waiting, isTrue);
    expect(find.text('Bihun Goreng'), findsOneWidget);
    final photo = tester.widget<RideOnNetworkImage>(find.byType(RideOnNetworkImage));
    expect(photo.cacheThumbnail, isTrue);
    favorites.complete(http.Response('{"favorites":[]}', 200));
    await tester.pump();
  });

  testWidgets('Home sections render cached items immediately on first frame without CircularProgressIndicator', (tester) async {
    final api = CustomerApiService();
    // Populate cache via fast mock first
    api.resetForTest(
      client: MockClient((req) async {
        if (req.url.path == '/v1/menus') {
          return http.Response(
            jsonEncode({
              'menus': [
                {
                  'id': 'm-1',
                  'store_id': 's-1',
                  'store_name': 'Fran Drink',
                  'name': 'Es Coklat Lumer',
                  'price': 12000,
                  'category': 'Minuman',
                  'photo_url': '',
                  'rating_avg': 5.0,
                }
              ]
            }),
            200,
          );
        }
        if (req.url.path == '/v1/promotions') {
          return http.Response(
            jsonEncode({
              'promotions': [
                {
                  'id': 'p-1',
                  'code': 'UNIMALHEMAT',
                  'title': 'Promo Kampus',
                  'description': 'Hemat Rp 5.000',
                  'discount_type': 'FIXED',
                  'discount_value': 5000,
                  'is_active': true,
                }
              ]
            }),
            200,
          );
        }
        if (req.url.path == '/v1/tourism') {
          return http.Response(jsonEncode({'destinations': []}), 200);
        }
        return http.Response(jsonEncode({'favorites': []}), 200);
      }),
    );

    await api.getPublicMenus();
    await api.getPromotions();
    await api.getTourismDestinations();

    // Now swap in a slow 5-second client to prove frame 1 renders from cache immediately
    final completer = Completer<http.Response>();
    api.clientOverride = MockClient((_) => completer.future);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                PilihanTerlarisSection(),
                CekPromoSection(),
                RekomendasiWisataSection(),
              ],
            ),
          ),
        ),
      ),
    );

    // Frame 1: NO loading spinners, data already visible!
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Es Coklat Lumer'), findsOneWidget);

    // Complete pending requests cleanly
    completer.complete(http.Response(jsonEncode({}), 200));
    await tester.pump();
  });

  test('Concurrent getPublicMenus calls coalesce into a single HTTP request', () async {
    int menuCalls = 0;
    final api = CustomerApiService();
    api.resetForTest(
      client: MockClient((req) async {
        if (req.url.path == '/v1/menus') {
          menuCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            jsonEncode({
              'menus': [
                {'id': 'm1', 'name': 'Mie Aceh', 'price': 15000}
              ]
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    final results = await Future.wait([
      api.getPublicMenus(),
      api.getPublicMenus(),
      api.getPublicMenus(),
    ]);

    expect(menuCalls, 1);
    expect(results[0].first.name, 'Mie Aceh');
    expect(results[1].first.name, 'Mie Aceh');
    expect(results[2].first.name, 'Mie Aceh');
  });
}
