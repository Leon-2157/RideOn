import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:page_toko/data/toko_state.dart';
import 'package:page_toko/models/store_model.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:page_toko/services/toko_push_service.dart';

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

  test('TokoState default address and coordinates are region-neutral', () {
    expect(TokoState.storeAddress.value, 'Alamat toko belum diatur');
    expect(TokoState.storeLat.value, 0.0);
    expect(TokoState.storeLng.value, 0.0);
    expect(TokoState.storeAddress.value.toLowerCase(), isNot(contains('aceh')));
    expect(TokoState.storeAddress.value.toLowerCase(), isNot(contains('lhokseumawe')));
  });

  test('normalizeGeocodeQuery preserves address without appending region hardcode', () {
    final q = TokoApiService.normalizeGeocodeQuery('  Jl. Sudirman No. 10  ');
    expect(q, 'Jl. Sudirman No. 10');
    expect(q.toLowerCase(), isNot(contains('lhokseumawe')));
    expect(q.toLowerCase(), isNot(contains('aceh')));
  });

  test('geocodeAddress uses clean query and returns 0.0,0.0 when unavailable', () async {
    final api = TokoApiService();
    Uri? capturedUri;
    api.clientOverride = MockClient((req) async {
      capturedUri = req.url;
      return http.Response('[]', 200);
    });

    final coords = await api.geocodeAddress('Jl. Pemuda No. 5');
    expect(capturedUri?.queryParameters['q'], 'Jl. Pemuda No. 5');
    expect(coords['lat'], 0.0);
    expect(coords['lng'], 0.0);
  });

  test('updateFcmToken requires active session and sends PATCH /v1/auth/me', () async {
    final api = TokoApiService();
    expect(await api.updateFcmToken('fcm-toko-123'), isFalse);

    await api.saveSession(
      'jwt-toko-token',
      StoreUser(
        id: 'u-store-1',
        name: 'Owner Toko',
        email: 'toko@example.com',
        phone: '62811000011',
        role: 'STORE',
        status: 'ACTIVE',
        avatarUrl: '',
      ),
    );

    String? capturedMethod;
    String? capturedPath;
    Map<String, dynamic>? capturedBody;
    api.clientOverride = MockClient((req) async {
      capturedMethod = req.method;
      capturedPath = req.url.path;
      capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final ok = await api.updateFcmToken('fcm-toko-123');
    expect(ok, isTrue);
    expect(capturedMethod, 'PATCH');
    expect(capturedPath, '/v1/auth/me');
    expect(capturedBody?['fcm_token'], 'fcm-toko-123');
  });

  test('TokoPushService gracefully skips uninitialized Firebase and relays foreground events', () async {
    final received = <Map<String, dynamic>>[];
    final sub = TokoPushService.instance.events.listen(received.add);

    final token = await TokoPushService.instance.initAndSync(api: TokoApiService());
    expect(token, isNull);

    TokoPushService.instance.handleForegroundPayload({'type': 'NEW_ORDER', 'order_id': 'ord-99'});
    await Future<void>.delayed(Duration.zero);

    expect(received.length, 1);
    expect(received.first['order_id'], 'ord-99');
    await sub.cancel();
  });
}

