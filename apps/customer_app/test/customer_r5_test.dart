import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_push_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/features/flexsend/presentation/modules/form/place_picker_bottom_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    CustomerApiService().resetForTest();
  });

  test('CustomerOrder parses top-level qris and app_service_fee accurately', () {
    final order = CustomerOrder.fromJson({
      'id': 'ord-qris-1',
      'service_type': 'RIDE_MOTOR',
      'status': 'CREATED',
      'payment_method': 'QRIS',
      'payment_status': 'PENDING',
      'delivery_fee': 8000,
      'app_service_fee': 2000,
      'total_customer_pay': 10000,
      'qris': {
        'tx_id': 'tx-111',
        'reference_id': 'ref-111',
        'qris_string': '000201010212...',
        'base_amount': 10000,
        'unique_code': 42,
        'payable_amount': 10042,
        'status': 'PENDING',
      },
    });

    expect(order.status, 'CREATED');
    expect(order.appServiceFee, 2000);
    expect(order.qris, isNotNull);
    expect(order.qris?.referenceId, 'ref-111');
    expect(order.qris?.qrisPayload, '000201010212...');
    expect(order.qris?.payableAmount, 10042);
    expect(order.qris?.isPaid, isFalse);
  });

  test('SavedAddress and OrderChatMessage round-trip JSON cleanly', () {
    final addr = SavedAddress.fromJson({
      'id': 'addr-1',
      'label': 'Kantor',
      'address': 'Jl. Jenderal Sudirman No. 1',
      'note': 'Lobi Barat',
      'lat': -6.2088,
      'lng': 106.8456,
      'is_default': true,
    });
    expect(addr.toJson()['lat'], -6.2088);
    expect(addr.isDefault, isTrue);

    final msg = OrderChatMessage.fromMap({
      'id': 'msg-1',
      'order_id': 'ord-1',
      'sender_role': 'CUSTOMER',
      'sender_name': 'Siti',
      'message': 'Saya menunggu di depan',
      'timestamp': 1700000000000,
    });
    expect(msg.isFromCustomer, isTrue);
    expect(msg.message, 'Saya menunggu di depan');
    expect(msg.createdAt.isNotEmpty, isTrue);
  });

  test('CustomerApiService supports R5 endpoints and single-call QRIS createOrder', () async {
    SharedPreferences.setMockInitialValues({
      'customer_jwt_token': 'jwt-cust-1',
      'customer_user_id': 'u-cust-1',
      'customer_user_name': 'Siti Customer',
    });
    final api = CustomerApiService();
    await api.restoreSession();

    final requests = <({String method, String path, Map<String, dynamic>? body})>[];
    api.clientOverride = MockClient((req) async {
      final body = req.body.isNotEmpty
          ? jsonDecode(req.body) as Map<String, dynamic>
          : null;
      requests.add((method: req.method, path: req.url.path, body: body));
      if (req.url.path == '/v1/auth/addresses' && req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'addresses': [
              {
                'id': 'addr-1',
                'label': 'Rumah',
                'address': 'Jl. Pemuda No. 9',
                'lat': -6.2,
                'lng': 106.8,
              }
            ],
          }),
          200,
        );
      }
      if (req.url.path == '/v1/orders' && req.method == 'POST') {
        return http.Response(
          jsonEncode({
            'order': {
              'id': 'ord-flex-1',
              'service_type': 'FLEX_SEND',
              'status': 'CREATED',
              'payment_method': 'QRIS',
              'payment_status': 'PENDING',
              'app_service_fee': 2000,
              'total_customer_pay': 13000,
            },
            'qris': {
              'reference_id': 'ref-flex-1',
              'qris_payload': '000201QRIS',
              'payable_amount': 13021,
              'unique_code': 21,
              'status': 'PENDING',
            },
          }),
          201,
        );
      }
      if (req.url.path.endsWith('/messages') && req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'messages': [
              {'id': 'm1', 'sender_role': 'DRIVER', 'message': 'Otw jemput'}
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    expect(await api.updateFcmToken('fcm-cust-77'), isTrue);
    await api.updatePassword(currentPassword: 'old', newPassword: 'newpassword1');
    final addrs = await api.getSavedAddresses();
    expect(addrs.single.address, 'Jl. Pemuda No. 9');

    final order = await api.createOrder(
      serviceType: 'FLEX_SEND',
      paymentMethod: 'QRIS',
      pickupAddress: 'Toko A',
      dropoffAddress: 'Rumah B',
      pickupLat: -6.19,
      pickupLng: 106.82,
      dropoffLat: -6.21,
      dropoffLng: 106.84,
      extraStops: 1,
    );
    expect(order.qris?.referenceId, 'ref-flex-1');
    expect(order.appServiceFee, 2000);

    final msgs = await api.getOrderMessages('ord-flex-1');
    expect(msgs.single.isFromCustomer, isFalse);

    await api.sendOrderMessage(orderId: 'ord-flex-1', message: 'Siap kak');
    expect(requests.any((r) => r.path == '/v1/auth/me' && r.body?['fcm_token'] == 'fcm-cust-77'), isTrue);
    expect(requests.any((r) => r.path == '/v1/auth/password'), isTrue);
    expect(requests.any((r) => r.path == '/v1/orders' && r.body?['extra_stops'] == 1), isTrue);
    expect(requests.any((r) => r.path == '/v1/orders/ord-flex-1/messages' && r.method == 'POST'), isTrue);
  });

  test('WebRtcCallService incoming validation & CustomerPushService safe without Firebase', () async {
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'RINGING',
          'caller_role': 'DRIVER',
          'offer': {'sdp': 'v=0', 'type': 'offer'},
        },
        localRole: 'CUSTOMER',
      ),
      isTrue,
    );
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'RINGING',
          'caller_role': 'CUSTOMER',
          'offer': {'sdp': 'v=0', 'type': 'offer'},
        },
        localRole: 'CUSTOMER',
      ),
      isFalse,
    );
    expect(await CustomerPushService.instance.initAndSync(api: CustomerApiService()), isNull);
  });

  testWidgets('PlacePickerBottomSheet renders region-neutral suggestions', (tester) async {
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
    expect(find.text('Pasar Tradisional Terdekat'), findsOneWidget);
    expect(find.textContaining('Lhokseumawe'), findsNothing);
    expect(find.textContaining('Suzuya'), findsNothing);
  });
}

