import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'call_test_fakes.dart';

http.Response _response(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200);

Map<String, dynamic> _snapshot({
  String id = testCallId,
  String driver = 'driver-qa',
}) => {
  'call_id': id,
  'order_id': 'qa',
  'customer_id': 'customer-qa',
  'driver_id': driver,
  'caller_role': 'DRIVER',
  'status': 'RINGING',
  'created_at_ms': 1000,
  'server_time_ms': 2000,
  'expires_at_ms': 32000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();

  test(
    'Ring validation rejects own, replaced, expired and mismatched snapshots',
    () {
      final identity = FakeCallSignaling().identity;
      OrderCallAttempt parse(
        Map<String, dynamic> data, {
        Duration time = Duration.zero,
      }) => OrderCallAttempt.fromJson(
        data,
        expected: identity,
        receivedAt: DateTime.now(),
        requestTime: time,
        callId: testCallId,
      );
      expect(parse(_snapshot()).incomingFor(identity), isTrue);
      expect(
        parse({..._snapshot(), 'caller_role': 'CUSTOMER'})
            .incomingFor(identity),
        isFalse,
      );
      expect(
        parse({..._snapshot(), 'status': 'ENDED'}).incomingFor(identity),
        isFalse,
      );
      expect(
        () => parse(_snapshot(id: replacementCallId)),
        throwsFormatException,
      );
      expect(
        () => parse(_snapshot(driver: 'previous-driver')),
        throwsFormatException,
      );
      expect(
        () => parse({..._snapshot(), 'customer_id': 'previous-customer'}),
        throwsFormatException,
      );
      expect(
        () => parse(_snapshot(), time: const Duration(seconds: 30)),
        throwsFormatException,
      );
      expect(
        () => parse({..._snapshot(), 'expires_at_ms': 2000}),
        throwsFormatException,
      );
    },
  );

  group('Customer QA call REST', () {
    late Future<http.Response> Function(http.Request) respond;
    var environment = 'qa';
    setUp(() async {
      environment = 'qa';
      SharedPreferences.setMockInitialValues({});
      api.resetForTest(
        client: MockClient((req) async {
          if (req.url.path == '/v1/auth/login') {
            return _response({
              'token': 'mock-customer',
              'user': {
                'id': 'customer-qa',
                'status': 'ACTIVE',
                'role': 'CUSTOMER',
              },
            });
          }
          if (req.url.path == '/v1/orders') {
            return _response({
              'orders': [
                {
                  'id': 'qa',
                  'customer_id': 'customer-qa',
                  'driver_id': 'driver-qa',
                  'status': 'DRIVER_ASSIGNED',
                  'service_type': 'FLEX_SEND',
                  'order_version': 2,
                },
              ],
            });
          }
          expect(req.followRedirects, isFalse);
          expect(req.url.origin, 'http://127.0.0.1:18088');
          if (req.url.path == '/v1/health') {
            expect(req.headers['authorization'], isNull);
            return _response({
              'service': 'rideon-api',
              'environment': environment,
              'customer_auth_contract': 1,
              'database': 'connected',
            });
          }
          expect(req.url.path, '/v1/orders/qa/call');
          expect(req.headers['authorization'], 'Bearer mock-customer');
          return respond(req);
        }),
      );
      await api.login('customer-qa', 'mock');
      expect((await api.recoverActiveOrder())?.id, 'qa');
    });
    tearDown(api.resetForTest);

    test(
      'Verifies QA before auth and rejects only the exact attempt ID',
      () async {
        final transport = CustomerCallApi.forOrder('qa')!;
        expect(CustomerCallApi.forOrder('unrelated'), isNull);
        var requests = 0;
        respond = (req) async {
          requests++;
          if (req.method == 'GET') return _response({'call': _snapshot()});
          expect(jsonDecode(req.body), {
            'action': 'reject',
            'call_id': testCallId,
          });
          return _response({
            'call': {..._snapshot(), 'status': 'REJECTED'},
          });
        };
        environment = 'development';
        await expectLater(transport.read(), throwsFormatException);
        expect(requests, 0);
        environment = 'qa';
        final ring = await transport.read();
        expect(ring?.incomingFor(transport.identity), isTrue);
        expect(
          (await transport.write('reject', callId: ring!.id)).phase,
          CallPhase.rejected,
        );
        expect(requests, 2);
      },
    );

    test('A late REST reply is discarded after the session changes', () async {
      final transport = CustomerCallApi.forOrder('qa')!;
      final requested = Completer<void>();
      final response = Completer<http.Response>();
      respond = (req) async {
        expect(req.url.queryParameters, {'call_id': testCallId});
        requested.complete();
        return response.future;
      };
      final pending = expectLater(
        transport.read(callId: testCallId),
        throwsStateError,
      );
      await requested.future;
      await api.logout();
      response.complete(_response({'call': _snapshot()}));
      await pending;
      expect(transport.isCurrent, isFalse);
    });
  }, skip: CustomerCallApi.configured ? false : 'Run with APP_ENV=qa');
}
