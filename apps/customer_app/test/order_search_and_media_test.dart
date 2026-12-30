import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:order_chat/order_chat.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final api = CustomerApiService();
  setUp(() async {
    CustomerApiService.enableLocalFallback = false;
    SharedPreferences.setMockInitialValues({
      'customer_jwt_token': 'test',
      'customer_user_id': 'c',
    });
    api.resetForTest();
    await api.restoreSession();
  });
  tearDown(() {
    api.resetForTest();
    CustomerApiService.enableLocalFallback = false;
  });

  testWidgets('History only shows delivered and completed orders', (
    tester,
  ) async {
    api.clientOverride = MockClient(
      (req) async => http.Response(
        jsonEncode({
          'orders': [
            for (final st in [
              'SEARCHING_DRIVER',
              'DRIVER_ASSIGNED',
              'CANCELLED',
              'IN_TRANSIT',
              'COMPLETED',
              'DELIVERED',
            ])
              {
                'id': st,
                'service_type': 'FLEX_FOOD',
                'status': st,
                'store_name': 'Store $st',
              },
          ],
        }),
        200,
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Store COMPLETED'), findsOneWidget);
    expect(find.text('Store DELIVERED'), findsOneWidget);
    expect(find.textContaining('Store '), findsNWidgets(2));
  });

  testWidgets('Back keeps searching until confirmed and accepted by server', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var cancelled = false;
    var attempts = 0;
    api.clientOverride = MockClient((req) async {
      if (req.method == 'PATCH') {
        attempts++;
        expect(req.url.path, '/v1/orders/order1/status');
        expect(jsonDecode(req.body)['only_if_unassigned'], true);
        return attempts == 1
            ? http.Response('{"error":"driver assigned"}', 409)
            : http.Response('{"status":"CANCELLED"}', 200);
      }
      return http.Response(
        '{"order":{"id":"order1","status":"SEARCHING_DRIVER"}}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: FoodTrackingView(
          orderId: 'order1',
          onFinish: () {},
          onBack: () => cancelled = true,
        ),
      ),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Batalkan pesanan?'), findsOneWidget);
    await tester.tap(find.text('Tetap menunggu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(attempts, 0);
    for (var i = 1; i <= 2; i++) {
      await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Batalkan pesanan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(attempts, i);
      expect(cancelled, i == 2);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Chat actions open the picker and keep the draft', (
    tester,
  ) async {
    CustomerApiService.enableLocalFallback = true;
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: ChatScreen(orderId: 'order1')),
    );
    await tester.enterText(find.byType(TextField), 'Halo');
    expect(find.byTooltip('Rekam pesan suara'), findsOneWidget);
    await tester.tap(find.byTooltip('Tambah lampiran'));
    await tester.pumpAndSettle();
    for (final label in ['Foto', 'Video', 'Dokumen PDF']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Halo'), findsOneWidget);
  });

  test(
    'Voice note uses authenticated multipart on the order conversation',
    () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/v1/orders/abc/messages');
        expect(req.headers['Authorization'], 'Bearer token');
        expect(req.body, contains('voice_seconds'));
        expect(req.body, contains('voice.m4a'));
        return http.Response(
          '{"message":{"id":"m","message":"Pesan suara: 00:08"}}',
          201,
        );
      });
      final chat = OrderChat(
        'abc',
        (path) => 'https://example.test$path',
        () async => 'token',
        client: client,
      );
      final result = await chat.send(
        Stream.value([1, 2, 3]),
        3,
        'voice.m4a',
        seconds: 8,
      );
      expect(result['message'], 'Pesan suara: 00:08');
      await expectLater(
        chat.send(const Stream.empty(), 13 * 1024 * 1024, 'large.mp4'),
        throwsFormatException,
      );
    },
  );
}
