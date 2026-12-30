import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:page_toko/data/toko_state.dart';
import 'package:page_toko/models/store_order_model.dart';
import 'package:page_toko/screens/orders/toko_orders_screen.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:page_toko/services/webrtc_call_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokoCallService extends WebRtcCallService {
  String? startedOrderId;
  String? startedCallerRole;
  String? startedTargetDriverId;
  bool ended = false;
  bool? lastSpeaker;
  bool? lastMute;

  _FakeTokoCallService({super.onStatusChanged});

  @override
  Future<void> startCall({
    required String orderId,
    String callerRole = 'STORE',
    String? callerName,
    String? targetDriverId,
    String? targetUserId,
  }) async {
    startedOrderId = orderId;
    startedCallerRole = callerRole;
    startedTargetDriverId = targetDriverId;
    onStatusChanged?.call('CALLING');
    onStatusChanged?.call('RINGING');
  }

  void emitStatus(String status) {
    onStatusChanged?.call(status);
  }

  @override
  Future<bool> toggleSpeaker([bool? forceValue]) async {
    lastSpeaker = forceValue ?? !(lastSpeaker ?? false);
    return lastSpeaker!;
  }

  @override
  Future<bool> toggleMute([bool? forceValue]) async {
    lastMute = forceValue ?? !(lastMute ?? false);
    return lastMute!;
  }

  @override
  Future<void> endCall() async {
    ended = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TokoApiService.enableLocalFallback = false;
    await TokoApiService().logout();
    TokoState.resetForTest();
  });

  tearDown(() {
    TokoApiService().clientOverride = null;
  });

  test('StoreOrderModel parses driver_id, driver_user_id, and driver_vehicle_plate', () {
    final model = StoreOrderModel.fromJson({
      'id': 'ord-uuid-123',
      'order_code': 'FD-9001',
      'status': 'DRIVER_ASSIGNED',
      'driver_id': 'drv-1',
      'driver_user_id': 'usr-drv-1',
      'driver_name': 'Joni Utama',
      'driver_vehicle_plate': 'BL 4892 ABC',
    });

    expect(model.driverId, 'drv-1');
    expect(model.driverUserId, 'usr-drv-1');
    expect(model.driverVehiclePlate, 'BL 4892 ABC');

    final screenMap = model.toScreenMap();
    expect(screenMap['apiId'], 'ord-uuid-123');
    expect(screenMap['driverId'], 'drv-1');
    expect(screenMap['driverUserId'], 'usr-drv-1');
    expect(screenMap['driverPlat'], 'BL 4892 ABC');
  });

  test('TokoApiService.sendCallRing posts STORE -> DRIVER signaling payload', () async {
    SharedPreferences.setMockInitialValues({
      'toko_jwt_token': 'jwt-store-1',
      'toko_user_id': 'u-store-1',
      'toko_store_id': 'str-1',
    });
    final api = TokoApiService();
    await api.restoreSession();

    Map<String, dynamic>? capturedBody;
    String? capturedPath;
    api.clientOverride = MockClient((req) async {
      capturedPath = req.url.path;
      capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({'ok': true, 'target_user_id': 'u-drv-1', 'caller_role': 'STORE'}),
        200,
      );
    });

    final resp = await api.sendCallRing('ord-uuid-123');
    expect(capturedPath, '/v1/orders/ord-uuid-123/call-ring');
    expect(capturedBody?['action'], 'RING');
    expect(capturedBody?['target_role'], 'DRIVER');
    expect(capturedBody?['caller_role'], 'STORE');
    expect(capturedBody?['room_id'], 'ord-uuid-123');
    expect(capturedBody?['caller_id'], 'u-store-1');
    expect(resp['target_user_id'], 'u-drv-1');
  });

  test('WebRtcCallService.buildCallSignalingPayload builds RTDB store payload', () {
    final payload = WebRtcCallService.buildCallSignalingPayload(
      orderId: 'ord-99',
      callerId: 'u-store-1',
      callerName: 'Warung Taufiq',
      targetDriverId: 'drv-1',
      targetUserId: 'u-drv-1',
    );
    expect(payload['order_id'], 'ord-99');
    expect(payload['room_id'], 'ord-99');
    expect(payload['caller_id'], 'u-store-1');
    expect(payload['caller_role'], 'STORE');
    expect(payload['caller_name'], 'Warung Taufiq');
    expect(payload['target_driver_id'], 'drv-1');
    expect(payload['target_user_id'], 'u-drv-1');
    expect(payload['status'], 'RINGING');
  });

  testWidgets('OrderDetailScreen call modal shows real signaling states instead of static Speaker aktif',
      (WidgetTester tester) async {
    _FakeTokoCallService? fakeService;

    final orderMap = <String, dynamic>{
      'id': 'FD-9001',
      'apiId': 'ord-uuid-9001',
      'tab': 'diproses',
      'status': 'Kurir Menuju Toko',
      'items': '1× Ayam Bakar',
      'price': 'Rp 30.000',
      'driverStatus': 'Kurir: Joni Utama',
      'customerName': 'Siti',
      'payment': 'Tunai / COD',
      'driverName': 'Joni Utama',
      'driverId': 'drv-1',
      'driverUserId': 'u-drv-1',
      'driverPlat': 'BL 4892 ABC',
    };

    await tester.pumpWidget(
      MaterialApp(
        home: OrderDetailScreen(
          order: orderMap,
          createCallService: ({onStatusChanged}) {
            fakeService = _FakeTokoCallService(onStatusChanged: onStatusChanged);
            return fakeService!;
          },
        ),
      ),
    );

    final callBtn = find.text('Telepon');
    await tester.ensureVisible(callBtn);
    await tester.tap(callBtn);
    await tester.pump();

    expect(fakeService, isNotNull);
    expect(fakeService!.startedOrderId, 'ord-uuid-9001');
    expect(fakeService!.startedCallerRole, 'STORE');
    expect(fakeService!.startedTargetDriverId, 'drv-1');

    // Initial state transitions from CALLING -> RINGING ("Berdering...")
    expect(find.text('Berdering...'), findsOneWidget);

    // Tapping speaker toggles audio routing without overwriting primary connection status
    await tester.tap(find.byKey(const Key('btn_toko_call_speaker')));
    await tester.pump();
    expect(fakeService!.lastSpeaker, isTrue);
    expect(find.text('Berdering...'), findsOneWidget);

    // Transition to CONNECTING then CONNECTED with duration timer
    fakeService!.emitStatus('CONNECTING');
    await tester.pump();
    expect(find.text('Menyambungkan audio...'), findsOneWidget);

    fakeService!.emitStatus('CONNECTED');
    await tester.pump();
    expect(find.text('Terhubung 00:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Terhubung 00:02'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_toko_call_hangup')));
    await tester.pumpAndSettle();
    expect(fakeService!.ended, isTrue);
  });
}
