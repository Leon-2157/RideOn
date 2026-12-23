import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/pengaturan/presentation/modules/lokasi_anda/lokasi_anda_logic.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = CustomerApiService();
  late Completer<http.Response> pending;
  late Completer<void> started;
  late MockClient client;
  final calls = <String>[];
  http.Response reply(Object data) => http.Response(jsonEncode(data), 200);
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'customer_saved_addresses_json': '[{"address":"legacy"}]',
      'customer_primary_saved_address': '{"address":"legacy"}',
    });
    calls.clear();
    pending = Completer();
    started = Completer();
    client = MockClient((req) async {
      calls.add(req.url.path);
      switch (req.url.path) {
        case '/v1/auth/google':
          expect(jsonDecode(req.body), {
            'role': 'CUSTOMER',
            'id_token': 'synthetic',
          });
          return reply({
            'token': 'google-session',
            'user': {
              'id': 'G',
              'name': 'QA Google',
              'role': 'CUSTOMER',
              'status': 'ACTIVE',
              'phone': '6281234567890',
              'email': 'qa@example.invalid',
              'email_verified': true,
              'phone_verified': true,
              'terms_version': 'qa-1',
              'privacy_version': 'qa-1',
            },
          });
        case '/v1/auth/login':
          final id = jsonDecode(req.body)['identifier'];
          return reply({
            'token': 'session-$id',
            'user': {'id': id, 'name': id, 'avatar_url': 'avatar-$id'},
          });
        case '/v1/auth/me':
          started.complete();
          return pending.future;
        case '/v1/auth/addresses':
          if (req.headers['authorization'] != 'Bearer session-A') {
            return http.Response('{}', 503);
          }
          return reply({
            'addresses': [
              {'address': 'A', 'id': 'address-a'},
            ],
          });
        case '/v1/auth/otp/verify':
          return reply({
            'success': true,
            'target': '6281234567890',
            'channel': 'WHATSAPP',
            'purpose': 'REGISTER',
            'verified': true,
            'verification_token': 'proof',
          });
        case '/v1/auth/register':
          final body = jsonDecode(req.body);
          expect(body['verification_token'], 'proof');
          return reply({
            'token': 'session-R',
            'user': {
              'id': 'R',
              'phone': body['phone'],
              'phone_verified': true,
              'terms_version': 'qa-1',
              'privacy_version': 'qa-1',
            },
          });
        case '/v1/favorites':
          return reply({'favorites': []});
        default:
          return http.Response('{}', 404);
      }
    });
    api.resetForTest(client: client);
  });
  tearDown(() => api.resetForTest());
  for (final status in [200, 401]) {
    for (final next in ['guest', 'B']) {
      test(
        'U01/U02: late $status after A -> $next cannot alter session, including restart',
        () async {
          await api.login('A', 'test');
          final notifications =
              CustomerApiService.unauthorizedSessionNotifier.value;
          final stale = expectLater(
            api.getMe(),
            throwsA(isA<CustomerApiException>()),
          );
          await started.future;
          await api.logout();
          if (next == 'B') await api.login('B', 'test');
          pending.complete(
            http.Response('{"user":{"id":"A","name":"old"}}', status),
          );
          await stale;
          api.resetForTest(client: client);
          await api.restoreSession();
          expect(api.cachedUserName, next == 'B' ? 'B' : null);
          expect(api.cachedAvatarUrl, next == 'B' ? 'avatar-B' : null);
          expect(await api.getToken(), next == 'B' ? 'session-B' : null);
          expect(
            CustomerApiService.unauthorizedSessionNotifier.value,
            notifications,
          );
        },
      );
    }
  }
  test('QA-01: private addresses are never inherited, guest favorites stay separate', () async {
    await api.restoreSession();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('customer_saved_addresses_json'), isFalse);
    expect(prefs.containsKey('customer_primary_saved_address'), isFalse);
    await api.addFavorite(targetType: 'MENU', menuId: 'guest-menu');
    await api.login('A', 'test');
    expect((await LokasiAndaLogic().loadSavedLocation())?['address'], 'A');
    await api.logout();
    expect(await OsmNominatimService.loadSavedAddresses(), isEmpty);
    expect(await api.getFavorites(), hasLength(1));
    await api.login('B', 'test');
    expect(await LokasiAndaLogic().loadSavedLocation(), isNull);
    expect(await api.getFavorites(), isEmpty);
    expect(calls.where((p) => p == '/v1/favorites'), hasLength(1));
  });
  test('QA-01: active 401 clears persisted session', () async {
    await api.login('A', 'test');
    pending.complete(http.Response('{}', 401));
    await expectLater(api.getMe(), throwsA(isA<CustomerApiException>()));
    api.resetForTest(client: client);
    await api.restoreSession();
    expect(api.hasSession, isFalse);
  });
  test(
    'U03: verified registration persists session and consent after restart',
    () async {
      const phone = '6281234567890';
      await api.verifyOtp(target: phone, code: '123456');
      await api.registerCustomer(
        name: 'R',
        phone: phone,
        password: 'test-only',
      );
      api.resetForTest(client: client);
      await api.restoreSession();
      expect(api.cachedUserId, 'R');
      expect(api.cachedPhoneVerified, isTrue);
      expect(api.cachedEmailVerified, isFalse);
    },
    skip: !CustomerEnvironment.qa,
  );
  test(
    'QA-01: Google exchange uses only ID token and restores REST owner',
    () async {
      await api.loginWithGoogle(
        email: 'qa@example.invalid',
        idToken: 'synthetic',
      );
      api.resetForTest(client: client);
      await api.restoreSession();
      expect(api.cachedUserId, 'G');
      expect(api.cachedEmailVerified, isTrue);
    },
    skip: !CustomerEnvironment.qa,
  );
  test(
    'QA-01: expired JWT is discarded before displaying private data',
    () async {
      final payload = base64Url.encode(
        utf8.encode(
          jsonEncode({
            'user_id': 'A',
            'role': 'CUSTOMER',
            'status': 'ACTIVE',
            'exp': 1,
          }),
        ),
      );
      SharedPreferences.setMockInitialValues({
        CustomerApiService.sessionKey: jsonEncode({
          'token': 'a.$payload.b',
          'user': {'id': 'A'},
        }),
      });
      await api.restoreSession();
      expect(api.hasSession, isFalse);
      expect(api.cachedUserId, isNull);
    },
  );
}
