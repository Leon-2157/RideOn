import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:page_toko/models/store_model.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:page_toko/services/toko_push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TokoApiService.enableLocalFallback = false;
    await TokoApiService().logout();
  });

  tearDown(() {
    TokoApiService().clientOverride = null;
  });

  test('TokoPushService initAndRegister degrades gracefully without Firebase', () async {
    final token = await TokoPushService().initAndRegister();
    expect(token, isNull);
  });

  test('TokoApiService.updateFcmToken sends PATCH /v1/auth/me with fcm_token', () async {
    String? capturedMethod;
    String? capturedPath;
    Map<String, dynamic>? capturedBody;

    final api = TokoApiService();
    api.clientOverride = MockClient((req) async {
      capturedMethod = req.method;
      capturedPath = req.url.path;
      if (req.body.isNotEmpty) {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
      }
      return http.Response(jsonEncode({'user': {'id': 'u1', 'name': 'Toko', 'role': 'STORE'}}), 200);
    });

    await api.saveSession(
      'jwt-toko',
      StoreUser(
        id: 'u1',
        name: 'Toko',
        email: 'toko@rideon.my.id',
        phone: '62852',
        role: 'STORE',
        status: 'ACTIVE',
        avatarUrl: '',
      ),
    );

    await api.updateFcmToken('fcm-toko-xyz');
    expect(capturedMethod, 'PATCH');
    expect(capturedPath, '/v1/auth/me');
    expect(capturedBody?['fcm_token'], 'fcm-toko-xyz');
  });
}
