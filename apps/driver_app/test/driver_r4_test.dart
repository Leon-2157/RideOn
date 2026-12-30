import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:driver_app/screens/activity/activity_ride_detail_screen.dart';
import 'package:driver_app/screens/chat/chat_detail_screen.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:driver_app/services/driver_call_manager.dart';
import 'package:driver_app/services/driver_push_service.dart';
import 'package:driver_app/services/driver_service.dart';
import 'package:driver_app/services/webrtc_call_service.dart';
import 'package:driver_app/widgets/incoming_call_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DriverApiService.enableLocalFallback = false;
    await DriverApiService().logout();
  });

  tearDown(() {
    DriverApiService().clientOverride = null;
  });

  test('DriverService.buildLocationPayload uses snake_case RTDB schema', () {
    final payload = DriverService.buildLocationPayload(
      driverId: 'drv-uuid-1',
      lat: 3.5952,
      lng: 98.6722,
      heading: 45.0,
      isOnline: true,
      serviceType: 'MOTOR',
      updatedAt: 1700000000,
    );

    expect(payload['driver_id'], 'drv-uuid-1');
    expect(payload['lat'], 3.5952);
    expect(payload['lng'], 98.6722);
    expect(payload['heading'], 45.0);
    expect(payload['is_online'], isTrue);
    expect(payload['service_type'], 'MOTOR');
    expect(payload['updated_at'], 1700000000);
    expect(payload.containsKey('latitude'), isFalse);
    expect(payload.containsKey('isOnline'), isFalse);
  });

  test('DriverApiService syncs fcm_token and order chat messages via REST', () async {
    final api = DriverApiService();
    SharedPreferences.setMockInitialValues({
      'driver_jwt_token': 'jwt-drv-1',
      'driver_user_id': 'u-drv-1',
      'driver_profile_id': 'd-drv-1',
      'driver_user_name': 'Budi Driver',
    });
    await api.restoreSession();

    final calls = <({String method, String path, Map<String, dynamic>? body})>[];
    api.clientOverride = MockClient((req) async {
      final body = req.body.isNotEmpty
          ? jsonDecode(req.body) as Map<String, dynamic>
          : null;
      calls.add((method: req.method, path: req.url.path, body: body));
      if (req.method == 'GET' && req.url.path.endsWith('/messages')) {
        return http.Response(
          jsonEncode({
            'messages': [
              {
                'id': 'm1',
                'sender_role': 'CUSTOMER',
                'sender_name': 'Siti',
                'message': 'Saya di lobi depan',
                'created_at': '2026-11-19T08:00:00Z',
              }
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    expect(await api.updateFcmToken('fcm-drv-99'), isTrue);
    final msgs = await api.getOrderMessages('ord-101');
    expect(msgs.length, 1);
    expect(msgs.first['message'], 'Saya di lobi depan');

    await api.sendOrderMessage('ord-101', 'Otw titik jemput');
    expect(calls[0].method, 'PATCH');
    expect(calls[0].path, '/v1/auth/me');
    expect(calls[0].body?['fcm_token'], 'fcm-drv-99');
    expect(calls[2].method, 'POST');
    expect(calls[2].path, '/v1/orders/ord-101/messages');
    expect(calls[2].body?['sender_role'], 'DRIVER');
  });

  test('WebRtcCallService.isIncomingCallValid accepts RINGING from counterparty only', () {
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'RINGING',
          'caller_role': 'CUSTOMER',
          'offer': {'sdp': 'v=0...', 'type': 'offer'},
        },
        localRole: 'DRIVER',
      ),
      isTrue,
    );
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'RINGING',
          'caller_role': 'STORE',
          'offer': {'sdp': 'v=0...', 'type': 'offer'},
        },
        localRole: 'DRIVER',
      ),
      isTrue,
    );
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'RINGING',
          'caller_role': 'DRIVER',
          'offer': {'sdp': 'v=0...', 'type': 'offer'},
        },
        localRole: 'DRIVER',
      ),
      isFalse,
    );
    expect(
      WebRtcCallService.isIncomingCallValid(
        {
          'status': 'ENDED',
          'caller_role': 'CUSTOMER',
          'offer': {'sdp': 'v=0...', 'type': 'offer'},
        },
        localRole: 'DRIVER',
      ),
      isFalse,
    );
  });

  test('DriverCallManager resolves STORE caller names and initials', () {
    expect(
      DriverCallManager.resolveCallerName(
        callerRole: 'STORE',
        rawCallerName: '',
        storeName: 'Warung Taufiq',
      ),
      'Warung Taufiq',
    );
    expect(
      DriverCallManager.resolveCallerName(
        callerRole: 'STORE',
        rawCallerName: 'Bakso Pak De',
      ),
      'Bakso Pak De',
    );
    expect(
      DriverCallManager.computeInitials('Warung Taufiq', callerRole: 'STORE'),
      'WT',
    );
  });

  testWidgets('showDriverIncomingCallDialog renders store incoming call context',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDriverIncomingCallDialog(
                ctx,
                orderId: 'ord-store-1',
                callerName: 'Warung Taufiq',
                callerRole: 'STORE',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Panggilan dari Toko'), findsOneWidget);
    expect(find.text('Warung Taufiq'), findsOneWidget);
    expect(
      find.text('Mitra Toko sedang menghubungi Anda terkait pesanan aktif.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tolak'));
    await tester.pumpAndSettle();
  });

  test('DriverPushService & ChatMessage map handle payloads gracefully without Firebase init', () async {
    final msg = ChatMessage.fromMap({
      'sender_role': 'DRIVER',
      'message': 'Sudah dekat',
      'timestamp': 1700000000000,
    });
    expect(msg.isFromDriver, isTrue);
    expect(msg.text, 'Sudah dekat');

    final token = await DriverPushService.instance.initAndSync(api: DriverApiService());
    expect(token, isNull);
  });

  testWidgets('ActivityRideDetailScreen renders neutral universal fallback labels', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ActivityRideDetailScreen()),
    );
    expect(find.textContaining('Titik Jemput Pelanggan'), findsOneWidget);
    expect(find.textContaining('Tujuan Pelanggan'), findsOneWidget);
    expect(find.textContaining('Lhokseumawe'), findsNothing);
    expect(find.textContaining('Suzuya'), findsNothing);
  });
}
