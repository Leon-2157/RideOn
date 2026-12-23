import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:rideon/core/services/customer_environment.dart';

const _origin = CustomerEnvironment.local;
const _id = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _parkingId =
    'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
const _receiptPath = '/v1/media/private/$_id';
const _parkingPath = '/v1/media/private/$_parkingId';
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aJ1sAAAAASUVORK5CYII=';

http.Response _image() => http.Response.bytes(
  base64Decode(_png),
  200,
  headers: {'content-type': 'image/png'},
);

Future<void> _mock(MockClient client, {bool signedIn = true}) async {
  SharedPreferences.setMockInitialValues(
    signedIn
        ? {
            CustomerApiService.sessionKey: jsonEncode({
              'token': 'private-media-token',
              'user': {'id': 'customer-a'},
            }),
          }
        : {},
  );
  final api = CustomerApiService()..resetForTest(client: client);
  await api.restoreSession();
}

void main() {
  final api = CustomerApiService();
  tearDown(() => api.resetForTest());

  test(
    'private reads authenticate only exact relative and same-origin URLs',
    () async {
      final requests = <Uri>[];
      await _mock(
        MockClient((request) async {
          requests.add(request.url);
          expect(request.method, 'GET');
          expect(
            request.headers['authorization'],
            'Bearer private-media-token',
          );
          expect(request.followRedirects, isFalse);
          expect(request.maxRedirects, 0);
          return _image();
        }),
      );

      for (final reject in [
        'https://elsewhere.invalid$_receiptPath',
        if (CustomerEnvironment.qa) 'http://127.0.0.1:8088$_receiptPath',
        'http://localhost:8088$_receiptPath',
        'http://127.0.0.1:9999$_receiptPath',
        'https://127.0.0.1:8088$_receiptPath',
        'http://user@127.0.0.1:8088$_receiptPath',
        '//127.0.0.1:8088$_receiptPath',
        '/uploads/$_id',
        '$_origin/v1/media/private/other/../$_id',
        '/v1/media/private/%30${_id.substring(1)}',
        '/v1/media/private/${_id.substring(1)}',
        '$_receiptPath/extra',
        '$_receiptPath?download=1',
        '$_receiptPath#',
        '$_receiptPath\n',
      ]) {
        await expectLater(
          api.readPrivateMedia(reject),
          throwsA(isA<CustomerApiException>()),
          reason: reject,
        );
      }
      expect(requests, isEmpty);
      expect(await api.readPrivateMedia(_receiptPath), base64Decode(_png));
      expect(
        await api.readPrivateMedia('$_origin$_receiptPath'),
        base64Decode(_png),
      );
      expect(requests, [
        Uri.parse('$_origin$_receiptPath'),
        Uri.parse('$_origin$_receiptPath'),
      ]);
    },
  );

  test(
    'redirect and authorization failures do not fall back or log out',
    () async {
      var calls = 0;
      await _mock(
        MockClient((request) async {
          calls++;
          expect(request.followRedirects, isFalse);
          return calls == 1
              ? http.Response(
                  '',
                  302,
                  headers: {'location': 'https://elsewhere.invalid/'},
                )
              : http.Response('', 401);
        }),
      );
      for (final status in [302, 401]) {
        await expectLater(
          api.readPrivateMedia(_receiptPath),
          throwsA(
            isA<CustomerApiException>().having(
              (e) => e.statusCode,
              'statusCode',
              status,
            ),
          ),
        );
      }
      expect(calls, 2);
      expect(api.hasSession, isTrue);
    },
  );

  test(
    'signed-out reads send no request and a pending read cannot survive logout',
    () async {
      final arrived = Completer<void>();
      final received = Completer<http.Response>();
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        arrived.complete();
        return received.future;
      });
      await _mock(client, signedIn: false);
      await expectLater(
        api.readPrivateMedia(_receiptPath),
        throwsA(isA<CustomerApiException>()),
      );
      expect(calls, 0);

      await _mock(client);
      final result = expectLater(
        api.readPrivateMedia(_receiptPath),
        throwsA(isA<CustomerApiException>()),
      );
      await arrived.future;
      await api.logout();
      received.complete(_image());
      await result;
    },
  );

  test(
    'profil upload retains the persisted private reference without a PATCH',
    () async {
      final methods = <String>[];
      await _mock(
        MockClient((request) async {
          methods.add('${request.method} ${request.url.path}');
          expect(
            request.headers['authorization'],
            'Bearer private-media-token',
          );
          expect(
            latin1.decode(request.bodyBytes),
            contains('name="category"\r\n\r\nprofil'),
          );
          return http.Response(
            jsonEncode({'url': _receiptPath, 'category': 'avatar'}),
            201,
          );
        }),
      );
      expect(await api.uploadFile(AppAssets.wisataRinjani), _receiptPath);
      expect(api.cachedAvatarUrl, _receiptPath);
      expect(
        jsonDecode(
          (await SharedPreferences.getInstance()).getString(
            CustomerApiService.sessionKey,
          )!,
        )['user']['avatar_url'],
        _receiptPath,
      );
      expect(methods, ['POST /v1/upload']);
    },
  );

  test('order response retains receipt and parking references', () async {
    await _mock(
      MockClient((request) async {
        expect(request.url.path, '/v1/orders/order-1');
        return http.Response(
          jsonEncode({
            'order': {
              'id': 'order-1',
              'service_type': 'FLEX_SEND',
              'receipt_photo_url': _receiptPath,
              'parking_photo_url': _parkingPath,
            },
          }),
          200,
        );
      }),
    );
    final order = await api.getOrder('order-1');
    expect(order.receiptPhotoUrl, _receiptPath);
    expect(order.parkingPhotoUrl, _parkingPath);
    expect(
      CustomerOrder.fromJson(order.toJson()).parkingPhotoUrl,
      _parkingPath,
    );
    expect(CustomerOrder.fromJson({}).receiptPhotoUrl, isEmpty);
  });

  testWidgets(
    'UserAvatar displays authorized bytes and clears them on logout',
    (tester) async {
      var calls = 0;
      await _mock(
        MockClient((request) async {
          calls++;
          expect(request.url.path, _receiptPath);
          expect(
            request.headers['authorization'],
            'Bearer private-media-token',
          );
          return _image();
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: UserAvatar(photoUrl: _receiptPath, name: 'Cut Merah'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('CM'), findsNothing);
      expect(calls, 1);
      await api.logout();
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.text('CM'), findsOneWidget);
    },
  );

  testWidgets(
    'FlexSend opens receipt and parking proof in-app, with failure fallback',
    (tester) async {
      final paths = <String>[];
      await _mock(
        MockClient((request) async {
          paths.add(request.url.path);
          expect(
            request.headers['authorization'],
            'Bearer private-media-token',
          );
          return request.url.path == _receiptPath
              ? _image()
              : http.Response('', 404);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ShoppingReceiptView(
            receiptPhotoUrl: _receiptPath,
            parkingPhotoUrl: _parkingPath,
            onFinish: () {},
          ),
        ),
      );
      expect(paths, isEmpty);
      expect(find.textContaining('Driver telah melampirkan'), findsOneWidget);
      await tester.tap(find.text('Lihat nota belanja'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.byType(Image)),
        findsOneWidget,
      );
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lihat bukti parkir'));
      await tester.pumpAndSettle();
      expect(find.text('Bukti tidak dapat dimuat.'), findsOneWidget);
      expect(paths, [_receiptPath, _parkingPath]);
    },
  );

  testWidgets(
    'FlexSend does not claim proof is attached for missing or unsafe URLs',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ShoppingReceiptView(
            parkingFeeOverride: 2000,
            parkingPhotoUrl: 'https://elsewhere.invalid$_parkingPath',
            onFinish: () {},
          ),
        ),
      );
      expect(find.textContaining('Driver telah melampirkan'), findsNothing);
      expect(find.text('Lihat nota belanja'), findsNothing);
      expect(find.text('Lihat bukti parkir'), findsNothing);
    },
  );
}
