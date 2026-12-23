import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/customer_push_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/features/flexride/presentation/modules/vehicle_selection/vehicle_selection_sheet.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_item_model.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_section_logic.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'payment_qa_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('R5 Customer App Remediation', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CustomerApiService.enableLocalFallback = false;
    });

    test('CustomerOrder parses merged qris payload from POST /v1/orders', () {
      final order = CustomerOrder.fromJson({
        'id': 'ord-r5-1',
        'service_type': 'RIDE_MOTOR',
        'status': 'CREATED',
        'payment_method': 'QRIS',
        'payment_status': 'PENDING',
        'total_customer_pay': 14000,
        'qris': {
          'id': 'q-1',
          'reference_id': 'PAYG-R5-1',
          'base_amount': 14000,
          'unique_code': 211,
          'payable_amount': 14211,
          'qris_payload': '000201QRIS_R5',
          'status': 'PENDING',
        },
      });
      expect(order.status, 'CREATED');
      expect(order.qris, isNotNull);
      expect(order.qris!.referenceId, 'PAYG-R5-1');
      expect(order.qris!.payableAmount, 14211);
    });

    test(
      'CustomerApiService supports R1-R5 endpoints and extraStops',
      () async {
        final calls = <String>[];
        Map<String, dynamic>? lastOrderBody;
        const orderId = 'ord-send-1';
        const driverId = 'driver-r5';
        const messageId = 'client-r5-message-01';
        const message = {
          'id': 'm1',
          'order_id': orderId,
          'driver_id': driverId,
          'sender_id': 'cust-r5',
          'client_message_id': messageId,
          'sender_role': 'CUSTOMER',
          'message': 'Halo pak',
          'created_at': '2026-12-18T09:00:00Z',
        };
        final mockClient = MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          if (req.url.path == '/v1/health') {
            return http.Response(jsonEncode(qaFinanceHealth), 200);
          }
          if (req.url.path == '/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'token': 'tok-r5',
                'user': {'id': 'cust-r5', 'name': 'Putri', 'role': 'CUSTOMER'},
              }),
              200,
            );
          }
          if (req.url.path == '/v1/auth/me' && req.method == 'PATCH') {
            return http.Response(
              jsonEncode({
                'user': {'id': 'cust-r5', 'name': 'Putri', 'role': 'CUSTOMER'},
              }),
              200,
            );
          }
          if (req.url.path == '/v1/auth/password') {
            return http.Response(jsonEncode({'success': true}), 200);
          }
          if (req.url.path == '/v1/auth/addresses' && req.method == 'POST') {
            return http.Response(
              jsonEncode({
                'address': {
                  'id': 'addr-1',
                  'label': 'Rumah',
                  'address': 'Jl. Merdeka',
                  'lat': 5.2,
                  'lng': 97.0,
                },
              }),
              201,
            );
          }
          if (req.url.path == '/v1/auth/addresses' && req.method == 'GET') {
            return http.Response(
              jsonEncode({
                'addresses': [
                  {'id': 'addr-1', 'label': 'Rumah', 'address': 'Jl. Merdeka'},
                ],
              }),
              200,
            );
          }
          if (req.url.path == '/v1/auth/addresses/addr-1' &&
              req.method == 'DELETE') {
            return http.Response(jsonEncode({'deleted': true}), 200);
          }
          if (req.url.path == '/v1/orders' && req.method == 'POST') {
            lastOrderBody = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'order': {
                  'id': orderId,
                  'order_version': 1,
                  'customer_id': 'cust-r5',
                  'idempotency_key': lastOrderBody!['idempotency_key'],
                  'service_type': 'FLEX_SEND',
                  'payment_method': 'CASH',
                  'payment_status': 'UNPAID',
                  'status': 'SEARCHING_DRIVER',
                  'total_customer_pay': 16000,
                },
              }),
              201,
            );
          }
          if (req.url.path == '/v1/orders/ord-send-1/messages' &&
              req.method == 'POST') {
            return http.Response(jsonEncode({'message': message}), 201);
          }
          if (req.url.path == '/v1/orders/ord-send-1/messages' &&
              req.method == 'GET') {
            return http.Response(
              jsonEncode({
                'order_id': orderId,
                'customer_id': 'cust-r5',
                'driver_id': driverId,
                'order_version': 2,
                'status': 'DRIVER_ASSIGNED',
                'can_send': true,
                'messages': [message],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final api = CustomerApiService();
        api.resetForTest(client: mockClient);
        addTearDown(api.resetForTest);
        await api.login('cust@r.app', 'secret123');
        expect(await api.updateFcmToken('fcm-cust-token'), isFalse);
        await api.changePassword(
          currentPassword: 'old',
          newPassword: 'newpassword1',
        );
        final saved = await api.saveAddress(
          label: 'Rumah',
          address: 'Jl. Merdeka',
          lat: 5.2,
          lng: 97.0,
        );
        expect(saved.id, 'addr-1');
        final addrs = await api.getAddresses();
        expect(addrs.length, 1);
        final localSaved = await OsmNominatimService.loadSavedAddresses();
        expect(localSaved.length, 1);
        await api.deleteAddress('addr-1');

        Future<CustomerOrder> create(String method) => api.createOrder(
          serviceType: 'FLEX_SEND',
          paymentMethod: method,
          pickupAddress: 'Pasar',
          dropoffAddress: 'Kampus',
          pickupLat: 5.2,
          pickupLng: 97,
          dropoffLat: 5.24,
          dropoffLng: 97,
          expectedTotal: 16000,
          extraStops: 2,
          shoppingLocations: const [
            ShoppingLocation(name: 'Pasar', lat: 5.2, lng: 97),
            ShoppingLocation(name: 'Toko A', lat: 5.21, lng: 97),
            ShoppingLocation(name: 'Toko B', lat: 5.22, lng: 97),
          ],
          items: [
            for (var i = 0; i < 3; i++)
              CustomerOrderItem(
                itemName: 'Bahan $i',
                unit: 'pcs',
                qty: 1,
                unitPrice: 0,
                locationIndex: i,
              ),
          ],
        );
        await expectLater(create('QRIS'), throwsA(isA<CustomerApiException>()));
        expect(lastOrderBody, isNull);
        if (CustomerEnvironment.qa) {
          final order = await create('CASH');
          expect(order.id, orderId);
          expect(lastOrderBody?['extra_stops'], 2);
          expect(order.qris, isNull);
        } else {
          await expectLater(
            create('CASH'),
            throwsA(isA<CustomerApiException>()),
          );
          expect(lastOrderBody, isNull);
        }

        await api.sendOrderMessage(
          orderId: orderId,
          driverId: driverId,
          clientMessageId: messageId,
          message: 'Halo pak',
        );
        final msgs = await api.getOrderMessages(orderId);
        expect(msgs.single.clientMessageId, messageId);

        expect(calls, isNot(contains('PATCH /v1/auth/me')));
        expect(calls, contains('PATCH /v1/auth/password'));
        expect(calls, contains('DELETE /v1/auth/addresses/addr-1'));
        expect(calls, contains('POST /v1/orders/ord-send-1/messages'));
      },
    );

    test(
      'CustomerPushService and WebRtcCallService fallback cleanly offline',
      () async {
        final token = await CustomerPushService().initAndRegister();
        expect(token, isNull);

        String? status;
        final rtc = WebRtcCallService(onStatusChanged: (s) => status = s);
        await rtc.answerCall(orderId: 'ord-offline');
        expect(status, 'UNAVAILABLE');
        expect(rtc.ended, isTrue);
        await rtc.endCall();
      },
    );

    test('WisataItemModel includes valid coordinates', () {
      const item = WisataItemModel(
        title: 'Test',
        description: 'Desc',
        imageAsset: 'assets/a.png',
        lat: 5.2,
        lng: 97.1,
      );
      expect(item.lat, 5.2);
      expect(WisataSectionLogic.defaultWisata.first.lat, isNotNull);
      expect(WisataSectionLogic.defaultWisata.first.lng, isNotNull);
    });

    testWidgets(
      'VehicleSelectionSheet lets QRIS selection proceed without 5s fake timer',
      (tester) async {
        var ordered = false;
        String? method;
        final noteCtrl = TextEditingController();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  VehicleSelectionSheet(
                    pickupText: 'Kampus',
                    destinationText: 'Pasar',
                    selectedVehicle: 'Flex Motor',
                    selectedVehiclePrice: 14000,
                    pickupNoteController: noteCtrl,
                    onSelectVehicle: (_, _) {},
                    onSelectPaymentMethod: (m) => method = m,
                    onOrder: () => ordered = true,
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.ensureVisible(find.text('QRIS (Non-Tunai)'));
        await tester.tap(find.text('QRIS (Non-Tunai)'));
        await tester.pump();
        expect(method, 'qris');
        expect(find.text('Pesan Flex Motor Sekarang'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('btn_pesan_flexride_order')),
        );
        await tester.tap(find.byKey(const Key('btn_pesan_flexride_order')));
        await tester.pump();
        expect(ordered, isTrue);
        noteCtrl.dispose();
      },
    );
  });
}
