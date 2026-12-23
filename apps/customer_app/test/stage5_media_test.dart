import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexfood/presentation/modules/customization/food_customization_sheet.dart';
import 'package:rideon/features/flexfood/presentation/modules/restaurant/restaurant_menu_card.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:rideon/features/main/presentation/pages/main_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gallery = ValueKey('menu_photo_gallery');
const _preview = ValueKey('menu_photo_preview');
const _cover = AppAssets.foodNasiGoreng;
const _second = AppAssets.foodRendang;
const _missingImage = 'assets/images/nonexistent_stage5_image.png';
const _bannerPath = '/v1/media/platform/beranda';
const _obsoletePromo = '/uploads/promo-RideOn/flexride_hemat.jpg';
const _currentPromo = '/uploads/platform/promo/flexride-hemat-v2.webp';
const _tourismImage = '/uploads/wisata/wisata_rinjani.png';

const _menu = <String, dynamic>{
  'id': 'menu-1',
  'store_id': 'store-1',
  'name': 'Nasi Goreng Galeri',
  'store_name': 'Resto Galeri',
  'price': 18000,
  'stock': 3,
  'store_is_open': true,
  'is_available': true,
  'photo_url': _cover,
  'image_count': 2,
  'images': [
    {'id': 'back', 'image_url': _second, 'sort_order': 1, 'is_primary': false},
    {'id': 'cover', 'image_url': _cover, 'sort_order': 0, 'is_primary': true},
  ],
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

void _mockCatalog() {
  const store = {
    'id': 'store-1',
    'store_name': 'Resto Galeri',
    'is_open': true,
  };
  CustomerApiService().resetForTest(
    client: MockClient(
      (request) async => switch (request.url.path) {
        '/v1/menus' => _json({
          'menus': [_menu],
        }),
        '/v1/stores' => _json({
          'stores': [store],
        }),
        '/v1/stores/store-1' => _json({
          'store': {
            ...store,
            'menus': [_menu],
          },
        }),
        _ => _json({}),
      },
    ),
  );
}

Finder _media(String url) => find.byWidgetPredicate(
  (widget) => widget is RideOnNetworkImage && widget.imageUrl == url,
);

Finder _asset(String name) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is AssetImage &&
      (widget.image as AssetImage).assetName == name,
);

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(432, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openSheet(
  WidgetTester tester, {
  String cover = '',
  List<String> images = const [],
}) async {
  final notes = TextEditingController();
  addTearDown(notes.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFoodCustomizationSheet(
              context: context,
              initialCartQuantity: 1,
              kitchenNotesController: notes,
              foodImage: cover,
              galleryImageUrls: images,
            ),
            child: const Text('Open menu'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open menu'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  tearDown(() => CustomerApiService().resetForTest());

  test(
    'catalog GET parses ordered gallery metadata for menus and stores',
    () async {
      _mockCatalog();
      final api = CustomerApiService();
      final items = [
        (await api.getPublicMenus()).single,
        (await api.getStoreDetail('store-1')).menus.single,
      ];
      for (final item in items) {
        expect(item.coverImageUrl, _cover);
        expect(item.imageCount, 2);
        expect(item.galleryImageUrls, [_cover, _second]);
        expect(item.images.first.id, 'cover');
        expect(item.images.first.sortOrder, 0);
        expect(item.images.first.isPrimary, isTrue);
        expect(item.images.last.isPrimary, isFalse);
        expect(PublicMenuItem.fromJson(item.toJson()).galleryImageUrls, [
          _cover,
          _second,
        ]);
      }
    },
  );

  test('catalog cards use the thumbnail without changing the full cover', () {
    final item = PublicMenuItem.fromJson({
      'photo_url': _cover,
      'thumbnail_url': '/uploads/cover.thumb-v1.png',
    });
    expect(item.coverImageUrl, _cover);
    expect(item.cardImageUrl, '/uploads/cover.thumb-v1.png');
    expect(
      PublicMenuItem.fromJson(item.toJson()).cardImageUrl,
      item.cardImageUrl,
    );
  });

  test('menu model supports legacy, empty, and oversized responses', () {
    final legacy = PublicMenuItem.fromJson({'photo_url': _cover});
    expect(legacy.coverImageUrl, _cover);
    expect(legacy.cardImageUrl, _cover);
    expect(legacy.imageCount, 1);
    expect(legacy.images, isEmpty);

    final empty = PublicMenuItem.fromJson({'images': [], 'image_count': 0});
    expect(empty.imageCount, 0);
    expect(empty.coverImageUrl, isEmpty);

    final larger = PublicMenuItem.fromJson({
      'image_count': 7,
      'images': [
        null,
        {'image_url': ' '},
        {'image_url': false},
        for (var i = 7; i > 0; i--)
          {
            'image_url': '/uploads/$i.jpg',
            'sort_order': i,
            'is_primary': i == 1,
          },
      ],
    });
    expect(larger.coverImageUrl, '/uploads/1.jpg');
    expect(larger.imageCount, 7);
    expect(larger.galleryImageUrls, [
      for (var i = 1; i <= 5; i++) '/uploads/$i.jpg',
    ]);
  });

  testWidgets('no photo uses the placeholder without paging', (tester) async {
    await _openSheet(tester);
    expect(find.byIcon(Icons.fastfood_rounded), findsOneWidget);
    expect(find.byKey(_gallery), findsNothing);
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets('single legacy cover stays put and can open full-screen', (
    tester,
  ) async {
    await _openSheet(tester, cover: _cover);
    expect(find.byKey(_gallery), findsNothing);
    await tester.drag(_media(_cover), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(_media(_cover), findsOneWidget);
    await tester.tap(_media(_cover));
    await tester.pumpAndSettle();
    expect(find.byKey(_preview), findsOneWidget);
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets(
    'gallery swipes, survives a failed image and previews with zoom',
    (tester) async {
      await _openSheet(tester, images: [_cover, _missingImage, _second]);
      expect(find.text('1/3'), findsOneWidget);
      await tester.drag(find.byKey(_gallery), const Offset(-450, 0));
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      expect(find.byIcon(Icons.fastfood_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(_media(_missingImage));
      await tester.pumpAndSettle();
      expect(find.byKey(_preview), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
      await tester.drag(find.byKey(_preview), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);

      final viewer = find.byType(InteractiveViewer).hitTestable();
      final center = tester.getCenter(viewer);
      final left = await tester.startGesture(center - const Offset(35, 0));
      final right = await tester.startGesture(center + const Offset(35, 0));
      await tester.pump();
      await left.moveBy(const Offset(-30, 0));
      await right.moveBy(const Offset(30, 0));
      await tester.pump();
      await left.moveBy(const Offset(-40, 0));
      await right.moveBy(const Offset(40, 0));
      await tester.pump();
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InteractiveViewer>(viewer)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        greaterThan(1),
      );
      await tester.drag(viewer, const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
    },
  );

  testWidgets('Home lists just the cover and carries gallery into the sheet', (
    tester,
  ) async {
    _phoneSize(tester);
    _mockCatalog();
    await tester.pumpWidget(
      const MaterialApp(home: MainScreen(isLoggedIn: false)),
    );
    await tester.pumpAndSettle();
    expect(_media(_cover), findsOneWidget);
    expect(_media(_second), findsNothing);
    await tester.tap(find.text('Nasi Goreng Galeri'));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('FlexFood grid carries the gallery into the sheet', (
    tester,
  ) async {
    _phoneSize(tester);
    _mockCatalog();
    await tester.pumpWidget(const MaterialApp(home: FlexFoodScreen()));
    await tester.pumpAndSettle();
    expect(_media(_cover), findsWidgets);
    expect(_media(_second), findsNothing);
    await tester.tap(find.text('Nasi Goreng Galeri').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets(
    'restaurant lists just the cover and carries gallery into the sheet',
    (tester) async {
      _phoneSize(tester);
      _mockCatalog();
      await tester.pumpWidget(
        const MaterialApp(
          home: FlexFoodScreen(
            initialState: FlexFoodState.restaurant,
            initialStoreId: 'store-1',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byType(RestaurantLiveMenuItemCard);
      expect(
        find.descendant(of: row, matching: _media(_cover)),
        findsOneWidget,
      );
      expect(_media(_second), findsNothing);
      await tester.ensureVisible(find.text('+Tambah'));
      await tester.tap(find.text('+Tambah'));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
    },
  );

  testWidgets('Home banner requests public media and falls back if it fails', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    var requests = 0;
    SharedPreferences.setMockInitialValues({
      CustomerApiService.sessionKey: jsonEncode({
        'token': 'test-token',
        'user': {'id': 'customer-a'},
      }),
    });
    CustomerApiService().resetForTest(
      client: MockClient((request) async {
        if (request.url.path == _bannerPath) {
          requests++;
          expect(request.method, 'GET');
          expect(request.headers.containsKey('authorization'), isFalse);
          return response.future;
        }
        return _json({});
      }),
    );
    await CustomerApiService().restoreSession();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HeaderBannerView())),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    response.complete(_json({'error': 'not found'}, 404));
    await tester.pumpAndSettle();
    expect(find.text('Banner gagal dimuat.'), findsOneWidget);
    expect(_asset(AppAssets.bannerHeader), findsNothing);
    expect(requests, 1);
  });

  testWidgets(
    'Home uses the API banner and exact live promo and wisata media',
    (tester) async {
      _phoneSize(tester);
      CustomerApiService().resetForTest(
        client: MockClient((request) async {
          return switch (request.url.path) {
            _bannerPath => _json({'image_url': AppAssets.wisataRanuKumbolo}),
            '/v1/promotions' => _json({
              'promotions': [
                {
                  'code': 'FLEXRIDEHEMAT',
                  'title': 'Diskon FlexRide',
                  'is_active': true,
                  'banner_url': _obsoletePromo,
                },
                {'code': 'TANPABANNER', 'title': 'Tanpa Banner', 'is_active': true},
                {
                  'code': 'BARU',
                  'title': 'Promo Baru',
                  'is_active': true,
                  'banner_url': _currentPromo,
                },
              ],
            }),
            '/v1/tourism' => _json({
              'destinations': [
                {'title': 'Gunung Rinjani', 'image_url': _tourismImage, 'is_active': true},
              ],
            }),
            _ => _json({}),
          };
        }),
      );
      await tester.pumpWidget(const MaterialApp(home: BerandaScreen()));
      await tester.pumpAndSettle();
      expect(_asset(AppAssets.wisataRanuKumbolo), findsOneWidget);
      expect(_asset(AppAssets.bannerHeader), findsNothing);
      final legacyCard = find.ancestor(
        of: find.text('FLEXRIDEHEMAT'),
        matching: find.byType(PromoCardItem),
      );
      expect(
        find.descendant(of: legacyCard, matching: _media('')),
        findsOneWidget,
      );
      expect(_media(_obsoletePromo), findsNothing);
      final promoList = find.descendant(
        of: find.byType(CekPromoSection),
        matching: find.byType(ListView),
      );
      await tester.drag(promoList, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(_media(_currentPromo), findsOneWidget);
      expect(_media(_tourismImage), findsOneWidget);
    },
  );

  testWidgets('Home falls back when a published banner image cannot load', (
    tester,
  ) async {
    CustomerApiService().resetForTest(
      client: MockClient((request) async {
        expect(request.url.path, _bannerPath);
        return _json({'image_url': _missingImage});
      }),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HeaderBannerView())),
    );
    await tester.pumpAndSettle();
    expect(_media(_missingImage), findsOneWidget);
    expect(find.text('Gambar banner tidak tersedia.'), findsOneWidget);
    expect(_asset(AppAssets.bannerHeader), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
