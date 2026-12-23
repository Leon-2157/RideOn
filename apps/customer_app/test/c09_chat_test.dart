import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/chat/presentation/modules/conversation/conversation_header.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

const _serverTime = '2026-12-18T09:00:00Z';

Map<String, dynamic> _row(
  String text, {
  String id = 'saved-message',
  String order = 'order-1',
  String driver = 'driver-1',
  String key = 'synthetic-client-key',
  bool fromCustomer = false,
}) => {
  'id': id,
  'order_id': order,
  'driver_id': driver,
  'client_message_id': key,
  'sender_id': fromCustomer ? 'A' : 'user-$driver',
  'sender_role': fromCustomer ? 'CUSTOMER' : 'DRIVER',
  'message': text,
  'created_at': _serverTime,
};

http.Response _history(
  List<Map<String, dynamic>> messages, {
  String order = 'order-1',
  String driver = 'driver-1',
  int version = 1,
}) => _json({
  'order_id': order,
  'customer_id': 'A',
  'driver_id': driver,
  'order_version': version,
  'status': 'DRIVER_ASSIGNED',
  'can_send': true,
  'messages': messages,
});

http.Response _tracking({
  String driver = 'driver-1',
  int version = 1,
  String presence = 'UNKNOWN',
  String? expires,
  String time = _serverTime,
}) => _json({
  'order_id': 'order-1',
  'customer_id': 'A',
  'driver_id': driver,
  'order_version': version,
  'status': 'DRIVER_ASSIGNED',
  'server_time': time,
  'presence': presence,
  'presence_expires_at': expires,
  'location': {
    'lat': 5.1,
    'lng': 97.1,
    'observed_at': time,
    'expires_at': '2026-12-18T09:05:00Z',
  },
});

Widget _screen({String order = 'order-1'}) => MaterialApp(
  home: ChatScreen(
    orderId: order,
    driverId: 'driver-1',
    driverName: 'Driver sebelumnya',
  ),
);

Future<void> _submit(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byIcon(Icons.send_rounded));
  await tester.pumpAndSettle();
}

void main() {
  final api = CustomerApiService();
  late Future<http.Response> Function(http.Request) route;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CustomerApiService.enableLocalFallback = false;
    api.resetForTest(
      client: MockClient((request) async {
        if (request.url.path == '/v1/auth/login') {
          final owner = jsonDecode(request.body)['identifier'];
          return _json({
            'token': 'jwt-$owner',
            'user': {
              'id': owner,
              'name': owner,
              'role': 'CUSTOMER',
              'status': 'ACTIVE',
            },
          });
        }
        return route(request);
      }),
    );
  });
  tearDown(() => api.resetForTest());

  testWidgets(
    'offline recipient: lost response, same ID retry, poll wins over ACK and reopen',
    (tester) async {
      final first = Completer<http.Response>();
      final retry = Completer<http.Response>();
      final requests = <Map<String, dynamic>>[];
      Map<String, dynamic>? saved;
      route = (request) async {
        expect(request.headers['Authorization'], 'Bearer jwt-A');
        if (request.url.path.endsWith('/tracking')) {
          return _tracking(
            presence: 'OFFLINE',
            expires: '2026-12-18T09:05:00Z',
          );
        }
        expect(request.url.path, '/v1/orders/order-1/messages');
        if (request.method == 'GET') return _history([?saved]);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        saved ??= _row(
          body['message'] as String,
          key: body['client_message_id'] as String,
          fromCustomer: true,
        );
        return requests.length == 1 ? first.future : retry.future;
      };
      await api.login('A', 'qa');
      await tester.pumpWidget(_screen());
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      await _submit(tester, 'Di pintu depan 🚗');
      expect(find.text('Menunggu…'), findsOneWidget);
      expect(find.text('Terkirim'), findsNothing);
      expect(requests.single, {
        'client_message_id': matches(RegExp(r'^[0-9a-f]{32}$')),
        'driver_id': 'driver-1',
        'message': 'Di pintu depan 🚗',
      });
      first.complete(_json({}, 503));
      await tester.pumpAndSettle();
      expect(find.text('Gagal dikirim'), findsOneWidget);
      await tester.tap(find.text('Coba kirim lagi'));
      await tester.pumpAndSettle();
      expect(requests, [requests.first, requests.first]);
      expect(find.text('Menunggu…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Di pintu depan 🚗'), findsOneWidget);
      expect(find.text('Terkirim'), findsOneWidget);
      expect(find.text('Menunggu…'), findsNothing);
      retry.complete(_json({'message': saved, 'replayed': true}));
      await tester.pumpAndSettle();
      expect(find.text('Di pintu depan 🚗'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_screen());
      await tester.pumpAndSettle();
      expect(find.text('Di pintu depan 🚗'), findsOneWidget);
      expect(find.text('Terkirim'), findsOneWidget);
      expect(requests, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a 201 without the matching persisted row is visibly failed', (
    tester,
  ) async {
    route = (r) async => r.url.path.endsWith('/tracking')
        ? _tracking()
        : r.method == 'GET'
        ? _history([])
        : _json({
            'message': {'id': 'not-a-receipt'},
          }, 201);
    await api.login('A', 'qa');
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();
    await _submit(tester, 'Belum tersimpan');
    expect(find.text('Gagal dikirim'), findsOneWidget);
    expect(find.text('Coba kirim lagi'), findsOneWidget);
    expect(find.text('Terkirim'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();
    expect(find.text('Belum tersimpan'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'new assignment invalidates old draft, history, and delayed send ACK',
    (tester) async {
      final oldHistory = Completer<http.Response>();
      final oldAck = Completer<http.Response>();
      Map<String, dynamic>? post;
      var reads = 0;
      var trackingReads = 0;
      route = (request) async {
        if (request.url.path.endsWith('/tracking')) {
          return ++trackingReads == 1
              ? _tracking(presence: 'ONLINE', expires: '2026-12-18T09:05:00Z')
              : _tracking(driver: 'driver-2', version: 2);
        }
        if (request.method == 'POST') {
          post = jsonDecode(request.body) as Map<String, dynamic>;
          return oldAck.future;
        }
        return switch (++reads) {
          1 => _history([_row('Pesan driver lama')]),
          2 => oldHistory.future,
          _ => _history(
            [_row('Pesan driver baru', driver: 'driver-2')],
            driver: 'driver-2',
            version: 2,
          ),
        };
      };
      await api.login('A', 'qa');
      await tester.pumpWidget(_screen());
      await tester.pumpAndSettle();
      expect(find.text('Pesan driver lama'), findsOneWidget);
      expect(
        tester
            .widget<ConversationHeader>(find.byType(ConversationHeader))
            .canCall,
        isTrue,
      );
      await _submit(tester, 'Untuk driver lama saja');
      await tester.enterText(find.byType(TextField), 'Draf untuk driver lama');
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Pesan driver lama'), findsNothing);
      expect(find.text('Untuk driver lama saja'), findsNothing);
      expect(find.text('Draf untuk driver lama'), findsNothing);
      expect(find.text('Driver sebelumnya (Driver)'), findsNothing);
      expect(
        tester
            .widget<ConversationHeader>(find.byType(ConversationHeader))
            .canCall,
        isFalse,
      );
      oldHistory.complete(_history([_row('Riwayat tertunda')]));
      oldAck.complete(
        _json({
          'message': _row(
            'Untuk driver lama saja',
            key: post!['client_message_id'] as String,
            fromCustomer: true,
          ),
        }, 201),
      );
      await tester.pumpAndSettle();
      expect(find.text('Riwayat tertunda'), findsNothing);
      expect(find.text('Untuk driver lama saja'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Pesan driver baru'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('old account responses never repopulate the conversation', (
    tester,
  ) async {
    final oldRead = Completer<http.Response>();
    final oldPresence = Completer<http.Response>();
    var oldRequests = 0;
    final newRequests = <String?>[];
    route = (request) async {
      final tracking = request.url.path.endsWith('/tracking');
      if (request.headers['Authorization'] == 'Bearer jwt-A') {
        oldRequests++;
        return tracking ? oldPresence.future : oldRead.future;
      }
      newRequests.add(request.headers['Authorization']);
      return _json({}, 403);
    };
    await api.login('A', 'qa');
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();
    expect(oldRequests, 2);
    await api.logout();
    await api.login('B', 'qa');
    await tester.pumpAndSettle();
    oldRead.complete(_history([_row('Isi privat A')]));
    oldPresence.complete(
      _tracking(presence: 'ONLINE', expires: '2026-12-18T09:05:00Z'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Isi privat A'), findsNothing);
    expect(find.text('Online'), findsNothing);
    expect(api.cachedUserId, 'B');
    expect(newRequests, ['Bearer jwt-B', 'Bearer jwt-B']);
    expect(
      find.text('Chat pesanan tidak dapat diakses.'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(', '),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'presence is authoritative, expires while idle, and identical samples cannot renew',
    (tester) async {
      var reads = 0;
      var offline = true;
      route = (request) async {
        if (request.url.path.endsWith('/messages')) return _history([]);
        reads++;
        return offline
            ? _tracking(presence: 'OFFLINE', expires: '2026-12-18T09:05:00Z')
            : _tracking(
                presence: 'ONLINE',
                time: '2026-12-18T09:00:05Z',
                expires: '2026-12-18T09:00:07Z',
              );
      };
      ConversationHeader header() =>
          tester.widget(find.byType(ConversationHeader));
      await api.login('A', 'qa');
      await tester.pumpWidget(_screen());
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      expect(header().canCall, isFalse);
      offline = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Online'), findsOneWidget);
      expect(header().canCall, isTrue);
      final beforeIdle = reads;
      await tester.pump(const Duration(seconds: 3));
      expect(reads, beforeIdle);
      expect(find.text('Status driver tidak diketahui'), findsOneWidget);
      expect(header().canCall, isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(reads, greaterThan(beforeIdle));
      expect(find.text('Status driver tidak diketahui'), findsOneWidget);
      expect(header().canCall, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('location never substitutes for missing presence timestamps', (
    tester,
  ) async {
    route = (request) async => request.url.path.endsWith('/tracking')
        ? _tracking(presence: 'ONLINE')
        : _history([]);
    await api.login('A', 'qa');
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();
    expect(find.text('Status driver tidak diketahui'), findsOneWidget);
    expect(
      tester
          .widget<ConversationHeader>(find.byType(ConversationHeader))
          .canCall,
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
