import 'payment_qa_fixture.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/chat/presentation/modules/inbox/inbox_view.dart';
import 'package:rideon/features/flexfood/presentation/modules/checkout/checkout_view.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/home/presentation/pages/beranda_screen.dart';
import 'package:rideon/features/home/presentation/pages/wisata_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  tearDown(() {
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  group('CustomerModels JSON serialization', () {
    test('deserializes and serializes CustomerModels accurately', () {
      final user = CustomerUser.fromJson({
        'id': 'u-1',
        'name': 'Cut Meutia',
        'email': 'cut.meutia@mhs.unimal.ac.id',
        'phone': '6285260000401',
        'role': 'CUSTOMER',
        'status': 'ACTIVE',
        'avatar_url': '/uploads/avatar.png',
      });
      expect(user.toJson()['email'], 'cut.meutia@mhs.unimal.ac.id');

      final menu = PublicMenuItem.fromJson({
        'id': 'm-1',
        'store_id': 's-1',
        'name': 'Mie Aceh Goreng Daging',
        'price': 22000,
        'store_name': 'Mie Aceh Bukit Indah',
        'rating_avg': 4.9,
        'sold_count': 42,
      });
      expect(menu.toJson()['store_id'], 's-1');
      expect(menu.price, 22000);

      final store = PublicStore.fromJson({
        'id': 's-1',
        'store_name': 'Mie Aceh Bukit Indah',
        'is_open': true,
        'menus': [
          {'id': 'm-1', 'store_id': 's-1', 'name': 'Mie Aceh', 'price': 18000},
        ],
      });
      expect(store.menus.length, 1);

      final promo = PromotionItem.fromJson({
        'id': 'p-1',
        'code': 'HEMAT10',
        'title': 'Diskon Mahasiswa',
        'discount_type': 'PERCENT',
        'discount_value': 10,
      });
      expect(promo.toJson()['code'], 'HEMAT10');

      final est = OrderEstimate.fromJson({
        'service_type': 'RIDE_MOTOR',
        'vehicle_type': 'MOTOR',
        'distance_km': 2.5,
        'delivery_fee': 10000,
        'total_customer_pay': 10000,
      });
      expect(est.totalCustomerPay, 10000);

      final order = CustomerOrder.fromJson({
        'id': 'o-1',
        'order_code': 'ORD-01',
        'service_type': 'FLEX_FOOD',
        'status': 'CREATED',
        'payment_method': 'QRIS',
        'total_customer_pay': 35000,
        'items': [
          {
            'menu_id': 'm-1',
            'item_name': 'Mie Aceh',
            'unit_price': 18000,
            'qty': 1,
          },
        ],
      });
      expect(order.toJson()['order_code'], 'ORD-01');
      expect(order.items.single.itemName, 'Mie Aceh');

      final qris = QrisPaymentResult.fromJson({
        'id': 'q-1',
        'reference_id': 'PAYG-123',
        'base_amount': 35000,
        'unique_code': 217,
        'payable_amount': 35217,
        'status': 'PAID',
      });
      expect(qris.isPaid, isTrue);

      final fav = UserFavorite.fromJson({
        'id': 'f-1',
        'user_id': 'u-1',
        'target_type': 'MENU',
        'menu_id': 'm-1',
      });
      expect(fav.menuId, 'm-1');
    });
  });

  group('CustomerApiService MockClient contracts', () {
    test('order estimate describes unavailable QRIS without internal terms', () async {
      final api = CustomerApiService();
      api.resetForTest(
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/v1/health':
              return http.Response(jsonEncode(qaFinanceHealth), 200);
            case '/v1/auth/login':
              return http.Response(
                '{"token":"test-session","user":{"id":"test-customer","role":"CUSTOMER","status":"ACTIVE"}}',
                200,
              );
            case '/v1/orders/estimate':
              return http.Response(
                '{"error":"Simulator QRIS belum siap. Pesanan baru ditahan."}',
                503,
              );
            default:
              fail('Unexpected request: ${request.url.path}');
          }
        }),
      );
      await api.login('mock-account', 'mock-password');
      await expectLater(
        api.estimateOrder(serviceType: 'RIDE_MOTOR', paymentMethod: 'QRIS'),
        throwsA(
          isA<CustomerApiException>()
              .having((error) => error.statusCode, 'status code', 503)
              .having(
                (error) => error.message,
                'message',
                'QRIS belum tersedia untuk pesanan baru.',
              ),
        ),
      );
    }, skip: !CustomerEnvironment.qa);

    test(
      'version is public; account settings require the REST session',
      () async {
        final api = CustomerApiService();
        final visited = <String>[];
        const testSession = 'mock-session';
        var expired = false;
        api.resetForTest(
          client: MockClient((request) async {
            final path = request.url.path;
            visited.add(path);
            if (path == '/v1/auth/login') {
              expect(request.headers['authorization'], isNull);
              return http.Response(
                jsonEncode({
                  'token': testSession,
                  'user': {
                    'id': 'customer-mock',
                    'role': 'CUSTOMER',
                    'status': 'ACTIVE',
                  },
                }),
                200,
              );
            }
            if (path == '/v1/app-version') {
              expect(request.headers['authorization'], isNull);
              expect(request.url.queryParameters, {'app': 'customer'});
              return http.Response('{"latest_build":2}', 200);
            }
            expect(request.headers['authorization'], 'Bearer $testSession');
            if (path == '/v1/auth/addresses' && request.method == 'POST') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['is_primary'], isTrue);
              expect(body['is_default'], isTrue);
              return http.Response(
                '{"address":{"id":"addr","is_primary":true}}',
                201,
              );
            }
            if (path == '/v1/auth/addresses') {
              return http.Response(
                '{"addresses":[{"id":"addr","is_primary":true}]}',
                200,
              );
            }
            if (path == '/v1/auth/password' ||
                path == '/v1/auth/verify-password') {
              return http.Response(
                jsonEncode({
                  'error': expired
                      ? 'Sesi tidak valid'
                      : 'Kata sandi saat ini tidak sesuai',
                }),
                401,
              );
            }
            fail('Unexpected request: $path');
          }),
        );

        await expectLater(
          api.getAddresses(),
          throwsA(isA<CustomerApiException>()),
        );
        expect(visited, isEmpty);
        await api.login('mock-account', 'mock-password');
        expect((await api.getAppVersion())['latest_build'], 2);
        expect(
          (await api.saveAddress(
            label: 'Home',
            address: 'Example',
            isDefault: true,
          )).isDefault,
          isTrue,
        );
        expect((await api.getAddresses()).single.isDefault, isTrue);
        await expectLater(
          api.changePassword(
            currentPassword: 'wrong',
            newPassword: 'new-mock-password',
          ),
          throwsA(isA<CustomerApiException>()),
        );
        expect(await api.verifyPassword('wrong'), isFalse);
        expect(api.cachedUserId, 'customer-mock');

        expired = true;
        await expectLater(
          api.verifyPassword('wrong'),
          throwsA(isA<CustomerApiException>()),
        );
        expect(api.hasSession, isFalse);
      },
    );

    test('covers auth, catalog, favorites, estimate, order, qris, rating, ai & tickets', () async {
      final calls = <String>[];
      final bill = <String, dynamic>{
        'id': 'ord-99',
        'order_code': 'RDN-99',
        'customer_id': 'u-100',
        'service_type': 'FLEX_FOOD',
        'status': 'CREATED',
        'payment_status': 'PENDING',
        'payment_method': 'QRIS',
        'order_version': 1,
        'total_customer_pay': 28000,
      };
      var prepared = false;
      var completed = false;
      final mockClient = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        switch ('${req.method} ${req.url.path}') {
          case 'GET /v1/health':
            return http.Response(jsonEncode(qaFinanceHealth), 200);
          case 'POST /v1/auth/login':
            return http.Response(
              jsonEncode({
                'token': 'jwt-customer-test',
                'user': {
                  'id': 'u-100',
                  'name': 'Cut Meutia',
                  'email': 'cut@rideons.app',
                  'phone': '628520001',
                  'role': 'CUSTOMER',
                  'status': 'ACTIVE',
                },
              }),
              200,
            );
          case 'PATCH /v1/auth/me':
            return http.Response(
              jsonEncode({
                'user': {
                  'id': 'u-100',
                  'name': 'Cut Meutia Updated',
                  'email': 'cut@rideons.app',
                  'phone': '628520001',
                },
              }),
              200,
            );
          case 'GET /v1/menus':
            return http.Response(
              jsonEncode({
                'menus': [
                  {
                    'id': 'menu-1',
                    'store_id': 'store-1',
                    'name': 'Mie Aceh',
                    'price': 20000,
                  },
                ],
              }),
              200,
            );
          case 'GET /v1/promotions':
            return http.Response(
              jsonEncode({
                'promotions': [
                  {'id': 'pr-1', 'code': 'UNIMAL', 'title': 'Promo Kampus'},
                ],
              }),
              200,
            );
          case 'POST /v1/favorites':
            return http.Response(jsonEncode({'id': 'fav-1'}), 201);
          case 'DELETE /v1/favorites/fav-1':
            return http.Response(jsonEncode({'deleted': true}), 200);
          case 'POST /v1/orders/estimate':
            return http.Response(
              jsonEncode({
                'service_type': 'RIDE_MOTOR',
                'vehicle_type': 'MOTOR',
                'total_customer_pay': 12000,
              }),
              200,
            );
          case 'POST /v1/orders':
            return http.Response(jsonEncode({'order': bill}), 201);
          case 'GET /v1/orders/ord-99':
            return http.Response(
              jsonEncode({
                'order': {
                  ...bill,
                  if (completed) ...{
                    'status': 'COMPLETED',
                    'order_version': 5,
                    'payment_status': 'PAID',
                    'driver_id': 'd-test',
                    'store_id': 'store-1',
                    'can_rate': true,
                    'can_rate_driver': true,
                    'can_rate_store': true,
                  },
                },
              }),
              200,
            );
          case 'POST /v1/orders/ord-99/payment':
            prepared = true;
            return http.Response(
              jsonEncode(qaPayment(bill, uniqueCode: 145)),
              200,
            );
          case 'GET /v1/orders/ord-99/payment':
            return http.Response(
              jsonEncode(
                prepared
                    ? qaPayment(bill, uniqueCode: 145, status: 'PAID')
                    : qaPaymentSummary('NOT_AVAILABLE'),
              ),
              200,
            );
          case 'POST /v1/orders/ord-99/rating':
            final scores = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'saved': true,
                'order_id': 'ord-99',
                'rating_driver_score': scores['driver_score'],
                'rating_store_score': scores['store_score'],
              }),
              201,
            );
          case 'POST /ai/chat':
            return http.Response(
              jsonEncode({
                'reply': 'Coba Mie Aceh Daging Spesial kak!',
                'origin': 'PROVIDER',
                'simulated': false,
              }),
              200,
            );
          case 'POST /v1/support-tickets':
            return http.Response(jsonEncode({'id': 't-1'}), 201);
          default:
            return http.Response('{"error":"not found"}', 404);
        }
      });

      final api = CustomerApiService();
      api.resetForTest(client: mockClient);

      final auth = await api.login('cut@rideons.app', 'secret');
      expect(auth.token, 'jwt-customer-test');
      expect(api.hasSession, isTrue);

      final updated = await api.updateProfile(name: 'Cut Meutia Updated');
      expect(updated.name, 'Cut Meutia Updated');

      final menus = await api.getPublicMenus(query: 'Mie');
      expect(menus.single.name, 'Mie Aceh');

      final promos = await api.getPromotions();
      expect(promos.single.code, 'UNIMAL');

      final fav = await api.addFavorite(targetType: 'MENU', menuId: 'menu-1');
      expect(fav['id'], 'fav-1');
      await api.deleteFavorite('fav-1');

      Future<OrderEstimate> estimate() =>
          api.estimateOrder(serviceType: 'RIDE_MOTOR', paymentMethod: 'CASH');

      Future<CustomerOrder> create() => api.createOrder(
        serviceType: 'FLEX_FOOD',
        paymentMethod: 'QRIS',
        storeId: 'store-1',
        pickupAddress: 'Bukit Indah',
        dropoffAddress: 'Kampus Unimal',
        pickupLat: 5,
        pickupLng: 97,
        dropoffLat: 5.01,
        dropoffLng: 97,
        expectedTotal: 28000,
        itemsSubtotal: 22000,
        items: const [
          CustomerOrderItem(
            menuId: 'menu-1',
            itemName: 'Mie Aceh',
            unitPrice: 22000,
            qty: 1,
          ),
        ],
      );
      final orderId = bill['id'] as String;
      if (CustomerEnvironment.qa) {
        expect((await estimate()).totalCustomerPay, 12000);
        final order = await create();
        expect(order.id, orderId);
        final payment = await api.checkOrderPayment(
          order.id,
          order.serviceType,
          prepareFor: order,
          current: () => true,
        );
        expect(payment.payable, 28145);
        final status = await api.checkOrderPayment(
          order.id,
          order.serviceType,
          current: () => true,
        );
        expect(status.status, 'REVIEW');
        expect(status.forwarded, isFalse);
        expect(calls, contains('POST /v1/orders/ord-99/payment'));
      } else {
        final beforeFinance = calls.length;
        final qaOnly = throwsA(
          isA<CustomerApiException>().having(
            (e) => e.message,
            'message',
            'Pesanan baru belum tersedia. Buka Aktivitas untuk melihat pesanan sebelumnya.',
          ),
        );
        await expectLater(estimate(), qaOnly);
        await expectLater(create(), qaOnly);
        expect(calls, hasLength(beforeFinance));
      }
      expect(calls, isNot(contains('POST /pay/qris/generate')));

      // Rating and support also work for an existing order outside QA.
      completed = true;
      await api.submitRating(orderId, driverScore: 5, storeScore: 5);
      final aiReply = await api.aiChat(sessionId: 's1', message: 'rekomendasi');
      expect(aiReply, contains('Mie Aceh'));

      final ticket = await api.createSupportTicket(
        orderId: orderId,
        subject: 'Tes',
        bodyText: 'Bantuan order',
      );
      expect(ticket['id'], 't-1');
      expect(calls, containsAll(['POST /v1/auth/login', 'POST /ai/chat']));
    });
  });

  group('Stage 6 Widget Integrations', () {
    testWidgets('CheckoutView QRIS displays unique code & checks status', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var statusPaid = false;
      var prepared = false;
      final bill = <String, dynamic>{
        'id': 'ord-qris-1',
        'order_code': 'QA-1',
        'customer_id': 'u1',
        'service_type': 'FLEX_FOOD',
        'status': 'CREATED',
        'payment_status': 'PENDING',
        'payment_method': 'QRIS',
        'order_version': 1,
        'total_customer_pay': 35000,
      };
      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/health') {
          return http.Response(jsonEncode(qaFinanceHealth), 200);
        }
        if (req.url.path == '/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'tok-qris',
              'user': {
                'id': 'u1',
                'name': 'Cut',
                'email': 'c@r.app',
                'phone': '6281234567890',
                'phone_verified': true,
              },
            }),
            200,
          );
        }
        if (req.url.path == '/v1/orders' ||
            req.url.path == '/v1/orders/ord-qris-1') {
          return http.Response(
            jsonEncode({
              'order': statusPaid
                  ? {
                      ...bill,
                      'status': 'WAITING_STORE_CONFIRM',
                      'payment_status': 'PAID',
                      'order_version': 2,
                    }
                  : bill,
            }),
            req.method == 'POST' ? 201 : 200,
          );
        }
        if (req.url.path == '/v1/orders/ord-qris-1/payment') {
          if (req.method == 'POST') prepared = true;
          return http.Response(
            jsonEncode(
              statusPaid
                  ? qaPaymentSummary('PAID')
                  : prepared
                  ? qaPayment(bill)
                  : qaPaymentSummary('NOT_AVAILABLE'),
            ),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      final api = CustomerApiService();
      api.resetForTest(client: mockClient);
      await api.login('c@r.app', 'pass');

      String? createdOrderId;
      await tester.pumpWidget(
        MaterialApp(
          home: CheckoutView(
            storeId: 'store-1',
            menuId: 'menu-1',
            foodTitle: 'Mie Aceh',
            restaurantName: 'Warung',
            deliveryAddress: 'Rumah',
            pickupLat: 5,
            pickupLng: 97,
            dropoffLat: 5.01,
            dropoffLng: 97,
            onOrderCreated: (id) => createdOrderId = id,
            onBack: () {},
            onAddMoreItems: () {},
            onPlaceOrder: () {},
            cartQuantity: 1,
            subtotalPrice: 28000,
            estimate: const OrderEstimate(
              serviceType: 'FLEX_FOOD',
              vehicleType: 'MOTOR',
              routeSource: 'route',
              itemsSubtotal: 28000,
              totalCustomerPay: 35000,
            ),
            spicyLevel: 2,
            extraEgg: false,
            kitchenNotes: '',
            deliveryFee: 5000,
            serviceFee: 2000,
            totalPrice: 35000,
          ),
        ),
      );

      await tester.ensureVisible(find.text('QRIS (Non-Tunai)'));
      await tester.tap(find.text('QRIS (Non-Tunai)'));
      await tester.pump();
      expect(createdOrderId, isNull);
      final buy = find.textContaining('Pesan Makanan Sekarang');
      await tester.ensureVisible(buy);
      await tester.tap(buy);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(createdOrderId, 'ord-qris-1');
      expect(
        find.text('Nominal dasar: Rp 35000 • Kode unik: 123'),
        findsOneWidget,
      );
      expect(find.text('Total tagihan: Rp 35123'), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_download_qris')), findsNothing);
      expect(
        find.byKey(const ValueKey('btn_check_qris_status')),
        findsOneWidget,
      );

      statusPaid = true;
      await tester.ensureVisible(
        find.byKey(const ValueKey('btn_check_qris_status')),
      );
      await tester.tap(find.byKey(const ValueKey('btn_check_qris_status')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Pembayaran tercatat.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, skip: !CustomerEnvironment.qa);

    testWidgets('ChatInboxView renders CS AI card and handles tap', (
      tester,
    ) async {
      var openedCs = false;
      await tester.pumpWidget(
        MaterialApp(
          home: ChatInboxView(
            onOpenConversation: () {},
            onOpenCustomerService: () => openedCs = true,
          ),
        ),
      );

      expect(find.byKey(const ValueKey('card_cs_ai_inbox')), findsOneWidget);
      expect(find.text('CS AI RideOn 24/7'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('card_cs_ai_inbox')));
      await tester.pumpAndSettle();
      expect(openedCs, isTrue);
    });

    testWidgets(
      'BerandaScreen wisata tap opens WisataDetailScreen and routes to FlexRideScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CustomerApiService().resetForTest(
          client: MockClient((req) async {
            if (req.url.path == '/v1/tourism') {
              return http.Response(
                jsonEncode({
                  'destinations': [
                    {
                      'id': 'tour-1',
                      'title': 'Gunung Rinjani',
                      'subtitle': 'Destinasi Pendakian Populer',
                      'location_label': 'Lombok, Nusa Tenggara Barat',
                      'description':
                          'Gunung berapi dengan panorama Danau Segara Anak.',
                      'lat': -8.4113,
                      'lng': 116.4574,
                      'image_url': 'assets/images/wisata/gunung_rinjani.png',
                      'is_bestseller': true,
                      'sort_order': 1,
                      'is_active': true,
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/v1/menus') {
              return http.Response(jsonEncode({'menus': []}), 200);
            }
            if (req.url.path == '/v1/promotions') {
              return http.Response(jsonEncode({'promotions': []}), 200);
            }
            return http.Response('{}', 200);
          }),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: BerandaScreen())),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Gunung Rinjani'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Gunung Rinjani'));
        await tester.pumpAndSettle();

        expect(find.byType(WisataDetailScreen), findsOneWidget);
        await tester.tap(find.byKey(const Key('btn_order_flexride_wisata')));
        await tester.pumpAndSettle();

        expect(find.byType(FlexRideScreen), findsOneWidget);
      },
    );
  });
}
