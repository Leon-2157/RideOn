import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/customer_policy.dart';
import 'package:rideon/features/auth/presentation/pages/register_screen.dart';
import 'package:rideon/features/pengaturan/presentation/pages/kebijakan_privasi_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Privacy screen shows the same QA policy as registration', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: KebijakanPrivasiScreen()));
    expect(find.text(CustomerPolicy.description), findsOneWidget);
    for (final heading in CustomerPolicy.sections.keys) {
      expect(
        find.text(heading),
        CustomerEnvironment.qa ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets(
    'Registration requires phone proof; resend clears input and duplicate stays signed out',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = CustomerApiService();
      final calls = <http.Request>[];
      api.resetForTest(
        client: MockClient((request) async {
          calls.add(request);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          switch (request.url.path) {
            case '/v1/auth/otp/send':
              return http.Response(
                jsonEncode({
                  'target': '6281234567890',
                  'channel': 'WHATSAPP',
                  'purpose': 'REGISTER',
                  'success': true,
                  'provider_used': 'simulated_local',
                  'simulated': true,
                  'simulated_code': '654321',
                }),
                200,
              );
            case '/v1/auth/otp/verify':
              if (body['code'] != '654321') return http.Response('{}', 400);
              return http.Response(
                jsonEncode({
                  'target': '6281234567890',
                  'channel': 'WHATSAPP',
                  'purpose': 'REGISTER',
                  'success': true,
                  'verified': true,
                  'verification_token': 'qa-proof',
                }),
                200,
              );
            case '/v1/auth/register':
              return http.Response('{}', 409);
            default:
              return http.Response('{}', 404);
          }
        }),
      );
      addTearDown(() => api.resetForTest());
      await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
      Future<void> tap(String key) async {
        final finder = find.byKey(Key(key));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> verify(String code) async {
        for (var i = 0; i < 6; i++) {
          await tester.enterText(find.byKey(Key('otp_box_$i')), code[i]);
        }
        await tester.pumpAndSettle();
      }

      for (final field in {
        'name': 'QA Customer',
        'phone': '81234567890',
        'password': 'passwordQA',
        'confirm_password': 'passwordQA',
      }.entries) {
        await tester.enterText(
          find.byKey(Key('input_register_${field.key}')),
          field.value,
        );
      }
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('btn_buat_akun')))
            .onPressed,
        isNull,
      );
      await tap('checkbox_terms');
      await tap('btn_buat_akun');
      expect(calls.single.url.path, '/v1/auth/otp/send');
      expect(find.textContaining('654321'), findsNothing);
      await verify('111111');
      expect(find.textContaining('Kode OTP tidak valid'), findsOneWidget);
      expect(calls, hasLength(2));
      await tester.pump(const Duration(seconds: 61));
      await tap('btn_resend_otp');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('otp_box_0')))
            .controller!
            .text,
        isEmpty,
      );
      await verify('654321');
      expect(find.textContaining('sudah terdaftar'), findsOneWidget);
      expect(calls, hasLength(5));
      for (final request in calls.take(4)) {
        final body = jsonDecode(request.body);
        expect(body['purpose'], 'REGISTER');
        expect(body['channel'], 'WHATSAPP');
        expect(body['target'], '+6281234567890');
      }
      final registration = jsonDecode(calls.last.body);
      expect(registration['terms_version'], 'qa-1');
      expect(registration['privacy_version'], 'qa-1');
      expect(registration['verification_token'], 'qa-proof');
      expect(registration['email'], isNull);
      expect(api.hasSession, isFalse);
    },
    skip: !CustomerEnvironment.qa,
  );
}
