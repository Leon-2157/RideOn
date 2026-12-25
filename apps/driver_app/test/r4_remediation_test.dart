import 'dart:convert';
import 'package:driver_app/models/driver_model.dart';
import 'package:driver_app/screens/chat/chat_detail_screen.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:driver_app/services/driver_push_service.dart';
import 'package:driver_app/services/driver_service.dart';
import 'package:driver_app/services/webrtc_call_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DriverApiService().resetForTest();
  });

  test('DriverPushService initAndRegister degrades gracefully without Firebase', () async {
    final token = await DriverPushService().initAndRegister();
    expect(token, isNull);
  });

  test('DriverService updateDriverLocation & setDriverPresence degrade gracefully without Firebase', () async {
    final svc = DriverService();
    await svc.setDriverPresence(true, driverId: 'drv-1');
    await svc.updateDriverLocation(
      latitude: 5.2041,
      longitude: 97.0638,
      heading: 90.0,
      isOnline: true,
      serviceType: 'FLEXRIDE',
      driverId: 'drv-1',
    );
  });

  test('DriverApiService updateFcmToken & order chat endpoints follow contract', () async {
    final requests = <Map<String, dynamic>>[];
    final api = DriverApiService();
    api.resetForTest(
      client: MockClient((req) async {
        requests.add({
          'method': req.method,
          'path': req.url.path,
          'body': req.body.isNotEmpty ? jsonDecode(req.body) : null,
        });
        if (req.url.path == '/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'drv-jwt',
              'user': {
                'id': 'u-drv-1',
                'name': 'Zulkifli',
                'email': 'z@rideon.my.id',
                'phone': '62852',
                'role': 'DRIVER',
                'status': 'ACTIVE',
                'driver': {
                  'id': 'drv-1',
                  'vehicle_type': 'MOTOR',
                  'vehicle_brand': 'Beat',
                  'vehicle_plate': 'BL 4512 N',
                },
              },
            }),
            200,
          );
        }
        if (req.url.path == '/v1/orders/ord-1/messages' && req.method == 'GET') {
          return http.Response(
            jsonEncode({
              'messages': [
                {'id': 'm1', 'sender_role': 'CUSTOMER', 'message': 'Halo bang'},
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/orders/ord-1/messages' && req.method == 'POST') {
          return http.Response(
            jsonEncode({
              'message': {'id': 'm2', 'sender_role': 'DRIVER', 'message': 'OTW kak'},
            }),
            201,
          );
        }
        return http.Response(jsonEncode({'user': DriverModel(id: 'u-drv-1', name: 'Zulkifli', email: 'z@rideon.my.id', phone: '62852', role: 'DRIVER', status: 'ACTIVE').toJson()}), 200);
      }),
    );

    await api.login('z@rideon.my.id', 'secret123');
    await api.updateFcmToken('fcm-drv-999');
    final msgs = await api.getOrderMessages('ord-1');
    final sent = await api.sendOrderMessage('ord-1', 'OTW kak');

    expect(msgs.length, 1);
    expect(sent['id'], 'm2');
    expect(
      requests.any((r) => r['method'] == 'PATCH' && r['path'] == '/v1/auth/me' && r['body']['fcm_token'] == 'fcm-drv-999'),
      isTrue,
    );
  });

  test('WebRtcCallService answerCall & rejectCall degrade gracefully without Firebase', () async {
    String? lastStatus;
    final rtc = WebRtcCallService(onStatusChanged: (s) => lastStatus = s);
    await rtc.answerCall(orderId: 'ord-1');
    expect(lastStatus, 'LOCAL_ONLY');
    await rtc.rejectCall(orderId: 'ord-1');
    await rtc.endCall();
  });

  testWidgets('ChatDetailScreen works with orderId without Firebase', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ChatDetailScreen(
          customerName: 'Cut Meutia',
          avatarInitials: 'CM',
          orderId: 'ord-test-1',
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Cut Meutia'), findsOneWidget);
  });
}
