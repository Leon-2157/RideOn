import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:order_chat/order_chat.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/aktivitas/presentation/pages/aktivitas_screen.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Camera extends Fake implements ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    expect(source, ImageSource.camera);
    return XFile.fromData(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
      path: 'kamera.png',
      name: 'kamera.png',
    );
  }
}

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

  testWidgets('Failed detail lookup cannot unlock a second rating', (
    tester,
  ) async {
    final order = {
      'id': 'food-2',
      'service_type': 'FLEX_FOOD',
      'status': 'DELIVERED',
      'store_name': 'Warung',
    };
    var retry = false;
    api.clientOverride = MockClient((req) async {
      if (req.url.path.endsWith('/food-2') && !retry) {
        return http.Response('{"error":"Unavailable"}', 503);
      }
      return http.Response(
        jsonEncode({
          'orders': [order],
          'order': {
            ...order,
            'rating_store_score': 4,
            'rating_driver_score': 3,
          },
        }),
        200,
      );
    });
    await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warung'));
    await tester.pumpAndSettle();
    expect(find.text('Kirim Rating'), findsNothing);
    retry = true;
    await tester.tap(find.text('Muat ulang rating'));
    await tester.pumpAndSettle();
    expect(find.text('Rating Driver Diberikan'), findsOneWidget);
    expect(find.text('Kirim Rating'), findsNothing);
  });

  for (final conflict in [false, true]) {
    testWidgets(
      'Rating stays locked on reopening history (conflict $conflict)',
      (tester) async {
        var posts = 0;
        final order = {
          'id': 'food-1',
          'service_type': 'FLEX_FOOD',
          'status': 'COMPLETED',
          'store_name': 'Tanyoe Corner',
        };
        api.clientOverride = MockClient((req) async {
          if (req.method == 'POST') {
            expect(req.url.path, '/v1/orders/food-1/rating');
            posts++;
            return conflict
                ? http.Response('{"error":"Sudah dinilai"}', 409)
                : http.Response('{"saved":true}', 201);
          }
          return http.Response(
            jsonEncode({
              'orders': [order],
              'order': {
                ...order,
                if (posts > 0) 'rating_driver_score': conflict ? 3 : 5,
                if (posts > 0) 'rating_store_score': conflict ? 4 : 5,
              },
            }),
            200,
          );
        });
        await tester.pumpWidget(const MaterialApp(home: AktivitasScreen()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tanyoe Corner'));
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('btn_submit_activity_rating'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(posts, 1);
        expect(button, findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tanyoe Corner'));
        await tester.pumpAndSettle();
        expect(button, findsNothing);
        expect(find.text('Rating Driver Diberikan'), findsOneWidget);
        expect(find.text('Rating Makanan Diberikan'), findsOneWidget);
        expect(
          find.byIcon(Icons.star_rounded),
          findsNWidgets(conflict ? 7 : 10),
        );
      },
    );
  }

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
    for (final label in ['Kamera', 'Foto', 'Video', 'Dokumen PDF']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Halo'), findsOneWidget);
  });

  testWidgets('Camera previews before sending and respects cancellation', (
    tester,
  ) async {
    var uploads = 0;
    final sent = <Map<String, dynamic>>[];
    final chat = OrderChat(
      'abc',
      (path) => 'https://example.test$path',
      () async => 'token',
      client: MockClient((req) async {
        uploads++;
        expect(req.url.path, '/v1/orders/abc/messages');
        expect(req.bodyBytes, containsAllInOrder(utf8.encode('kamera.png')));
        return http.Response(
          '{"message":{"id":"photo","message":"Lampiran: kamera.png"}}',
          201,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatTools(chat: chat, camera: _Camera(), onSent: sent.add),
        ),
      ),
    );
    for (final action in ['Batal', 'Kirim']) {
      await tester.tap(find.byTooltip('Tambah lampiran'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kamera'));
      await tester.pumpAndSettle();
      expect(find.text('Kirim foto?'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(uploads, 0);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(uploads, 1);
    expect(sent.single['id'], 'photo');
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
