import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rideon/features/auth/presentation/pages/forgot_password_screen.dart';
import 'package:rideon/features/auth/presentation/pages/login_screen.dart';
import 'package:rideon/features/auth/presentation/pages/register_screen.dart';
import 'package:rideon/features/pengaturan/presentation/pages/keamanan_akun_screen.dart';

void main() {
  group('LoginScreen Tests', () {
    testWidgets('Offline login does not report an incorrect password', (
      tester,
    ) async {
      final api = CustomerApiService()
        ..resetForTest(
          client: MockClient(
            (_) async => throw http.ClientException('offline'),
          ),
        );
      addTearDown(() => api.resetForTest());
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await tester.enterText(
        find.byKey(const Key('input_login_identifier')),
        'qa@example.invalid',
      );
      await tester.enterText(
        find.byKey(const Key('input_login_password')),
        'synthetic',
      );
      await tester.tap(find.byKey(const Key('btn_masuk_login')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Tidak dapat terhubung. Periksa koneksi internet Anda dan coba lagi.',
        ),
        findsOneWidget,
      );
      expect(api.hasSession, isFalse);
    });
    testWidgets('LoginScreen renders card, inputs, and buttons', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

      // Verify key elements from Figma node 44:1917
      expect(find.text('No. WhatsApp / Email'), findsOneWidget);
      expect(find.text('Kata Sandi'), findsOneWidget);
      expect(find.text('Lupa kata sandi?'), findsOneWidget);
      expect(find.text('MASUK'), findsOneWidget);
      expect(find.text('ATAU'), findsNothing);
      expect(find.byKey(const Key('btn_google_login')), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().contains('Belum punya akun?'),
        ),
        findsOneWidget,
      );

      // Test validation error banner (figma: Login kata sandi salah.png)
      await tester.tap(find.byKey(const Key('btn_masuk_login')));
      await tester.pumpAndSettle();
      expect(
        find.text('Email/WhatsApp atau kata sandi yang Anda masukkan salah.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'LoginScreen navigates to RegisterScreen on tapping Daftar Sekarang',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

        await tester.tap(find.byKey(const Key('link_daftar_sekarang')));
        await tester.pumpAndSettle();

        expect(find.text('Daftar Akun'), findsOneWidget);
        expect(
          find.text('Lengkapi data diri Anda untuk memulai'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'LoginScreen navigates to ForgotPasswordScreen on tapping Lupa kata sandi',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

        await tester.tap(find.byKey(const Key('link_lupa_kata_sandi')));
        await tester.pumpAndSettle();

        expect(find.text('Lupa Kata Sandi?'), findsOneWidget);
        expect(find.text('KIRIM KODE OTP'), findsOneWidget);
      },
    );
  });

  group('RegisterScreen Tests', () {
    testWidgets(
      'RegisterScreen tests 5-field layout, country picker, password match validation, and terms modal',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));

        // Verify the 5 fields from updated design
        expect(find.text('Daftar Akun'), findsOneWidget);
        expect(find.text('Nama Lengkap *'), findsOneWidget);
        expect(find.text('Alamat Email (Opsional)'), findsOneWidget);
        expect(find.byKey(const Key('btn_country_picker')), findsOneWidget);
        expect(find.text('+62'), findsOneWidget);
        expect(find.text('Kata sandi (Min. 8 karakter) *'), findsOneWidget);
        expect(find.text('Ulangi Kata Sandi *'), findsOneWidget);

        // 1. Submit button is disabled (greyed out) from the start
        final btnBefore = tester.widget<ElevatedButton>(
          find.byKey(const Key('btn_buat_akun')),
        );
        expect(btnBefore.onPressed, isNull);

        // 2. Open Syarat & Ketentuan modal (figma: syarat dan ketentuan.png)
        await tester.ensureVisible(
          find.byKey(const Key('link_syarat_ketentuan')),
        );
        await tester.tap(find.byKey(const Key('link_syarat_ketentuan')));
        await tester.pumpAndSettle();

        expect(find.text('Syarat & Privasi RideOn'), findsOneWidget);
        expect(find.text('SAYA MENGERTI & SETUJU'), findsOneWidget);

        if (!CustomerEnvironment.qa) {
          expect(
            tester
                .widget<ElevatedButton>(
                  find.byKey(const Key('btn_agree_terms')),
                )
                .onPressed,
            isNull,
          );
          return;
        }
        expect(find.text('Ketentuan akses terbatas'), findsOneWidget);
        expect(find.textContaining('qa-1'), findsNothing);
        // Agree to terms -> closes modal and checks checkbox (figma: ceklis.png)
        await tester.tap(find.byKey(const Key('btn_agree_terms')));
        await tester.pumpAndSettle();

        final checkbox = tester.widget<Checkbox>(
          find.byKey(const Key('checkbox_terms')),
        );
        expect(checkbox.value, isTrue);

        // 3. Still disabled because fields are not filled yet
        final btnAfterTerms = tester.widget<ElevatedButton>(
          find.byKey(const Key('btn_buat_akun')),
        );
        expect(btnAfterTerms.onPressed, isNull);

        // 4. Fill valid name, phone, but mismatched passwords
        await tester.enterText(
          find.byKey(const Key('input_register_name')),
          'Ahmad Budi',
        );
        await tester.enterText(
          find.byKey(const Key('input_register_email')),
          'ahmad.budi@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('input_register_phone')),
          '81234567890',
        );
        await tester.enterText(
          find.byKey(const Key('input_register_password')),
          'password123',
        );
        await tester.enterText(
          find.byKey(const Key('input_register_confirm_password')),
          'differentPassword',
        );
        await tester.pumpAndSettle();

        // Still disabled because confirm password does not match
        final btnMismatch = tester.widget<ElevatedButton>(
          find.byKey(const Key('btn_buat_akun')),
        );
        expect(btnMismatch.onPressed, isNull);

        // 5. Fix confirm password to match
        await tester.enterText(
          find.byKey(const Key('input_register_confirm_password')),
          'password123',
        );
        await tester.pumpAndSettle();

        // Now all 5 fields and terms are valid -> button becomes active!
        final btnActive = tester.widget<ElevatedButton>(
          find.byKey(const Key('btn_buat_akun')),
        );
        expect(btnActive.onPressed, isNotNull);

        expect(find.text('Ahmad Budi'), findsOneWidget);
        expect(find.text('ahmad.budi@example.com'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is EditableText && w.controller.text == '812 3456 7890',
          ),
          findsOneWidget,
        );
      },
    );
  });

  for (final signup in [false, true]) {
    testWidgets('Google is hidden when unavailable: signup=$signup', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: signup ? const RegisterScreen() : const LoginScreen(),
        ),
      );
      final button = find.byKey(
        Key(signup ? 'btn_google_signup' : 'btn_google_login'),
      );
      expect(button, findsNothing);
      expect(find.text('ATAU'), findsNothing);
      expect(CustomerApiService().hasSession, isFalse);
    });
  }

  for (final email in [true, false]) {
    testWidgets('REST recovery: email=$email', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <http.Request>[];
      final scope = {
        'success': true,
        'target': email ? 'user+qa@example.technology' : '6281234567890',
        'channel': email ? 'EMAIL' : 'WHATSAPP',
        'purpose': 'RESET_PASSWORD',
      };
      CustomerApiService().resetForTest(
        client: MockClient((request) async {
          calls.add(request);
          if (request.url.path.endsWith('/send')) {
            return http.Response(
              jsonEncode({
                ...scope,
                'provider_used': 'simulated_local',
                'simulated': true,
                'simulated_code': '111111',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/verify')) {
            return http.Response(
              jsonEncode({
                ...scope,
                'verified': true,
                'verification_token': 'qa-proof',
              }),
              200,
            );
          }
          return http.Response('{"success":true,"updated":true}', 200);
        }),
      );
      addTearDown(() => CustomerApiService().resetForTest());
      await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
      final target = email ? 'user+qa@example.technology' : '+6281234567890';
      await tester.enterText(
        find.byKey(const Key('input_forgot_identifier')),
        email ? ' User+QA@example.technology ' : '081234567890',
      );
      await tester.pump();
      expect(
        find.text(email ? 'KIRIM KODE OTP KE EMAIL' : 'KIRIM KODE OTP'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('btn_kirim_kode_otp')));
      await tester.pumpAndSettle();
      if (!CustomerEnvironment.qa) {
        expect(calls, isEmpty);
        expect(
          find.textContaining('Kode verifikasi tidak dapat diminta'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('otp_box_0')), findsNothing);
        return;
      }
      expect(find.textContaining('111111'), findsNothing);
      expect(
        find.text(email ? 'Verifikasi Email' : 'Verifikasi WhatsApp'),
        findsOneWidget,
      );
      const resendKey = Key('btn_kirim_ulang_kode_pemulihan');
      expect(find.byKey(resendKey), findsNothing);
      expect(find.textContaining('Kirim ulang dalam'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      expect(
        find.widgetWithText(
          TextButton,
          email ? 'KIRIM ULANG KE EMAIL' : 'KIRIM ULANG KE WHATSAPP',
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(resendKey));
      await tester.tap(find.byKey(resendKey));
      await tester.pumpAndSettle();
      for (int i = 0; i < 6; i++) {
        await tester.enterText(find.byKey(Key('otp_box_$i')), '1');
      }
      await tester.pumpAndSettle();
      expect(find.text('Buat Kata Sandi Baru'), findsOneWidget);
      for (final key in ['input_new_password', 'input_confirm_new_password']) {
        await tester.enterText(find.byKey(Key(key)), 'passwordBaru123');
      }
      await tester.tap(find.byKey(const Key('btn_simpan_sandi_baru')));
      await tester.pumpAndSettle();
      expect(find.text('Berhasil Diubah!'), findsOneWidget);
      expect(calls.map((request) => request.url.path), [
        '/v1/auth/otp/send',
        '/v1/auth/otp/send',
        '/v1/auth/otp/verify',
        '/v1/auth/reset-password',
      ]);
      for (final request in calls) {
        final body = jsonDecode(request.body);
        expect(body['target'], target);
        expect(body['channel'], email ? 'EMAIL' : 'WHATSAPP');
        if (request != calls.last) expect(body['purpose'], 'RESET_PASSWORD');
      }
      expect(calls.last.url.path, '/v1/auth/reset-password');
      expect(jsonDecode(calls.last.body)['new_password'], 'passwordBaru123');
      expect(jsonDecode(calls.last.body)['verification_token'], 'qa-proof');
    });
  }

  for (final resetStatus in [400, 200]) {
    testWidgets('Unconfirmed reset ($resetStatus) requires a new code', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final requests = <(String, Map<String, dynamic>)>[];
      var generation = 0;
      final api = CustomerApiService()
        ..resetForTest(
          client: MockClient((request) async {
            final path = request.url.path;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            requests.add((path, body));
            final scope = {
              'target': body['target'],
              'channel': body['channel'],
              'purpose': 'RESET_PASSWORD',
              'success': true,
            };
            if (path == '/v1/auth/otp/send') {
              generation++;
              return http.Response(
                jsonEncode({
                  ...scope,
                  'provider_used': 'simulated_local',
                  'simulated': true,
                  'simulated_code': '738296',
                }),
                200,
              );
            }
            if (path == '/v1/auth/otp/verify') {
              return http.Response(
                jsonEncode({
                  ...scope,
                  'verified': true,
                  'verification_token': 'fixture-proof-$generation',
                }),
                200,
              );
            }
            if (generation == 2) {
              return resetStatus == 400
                  ? http.Response(
                      '{"error":"Bukti verifikasi kedaluwarsa"}',
                      400,
                    )
                  : http.Response('{"success":true,"updated":false}', 200);
            }
            return http.Response('{"success":true,"updated":true}', 200);
          }),
        );
      addTearDown(() => api.resetForTest());
      await tester.pumpWidget(
        MaterialApp(
          home: resetStatus == 400
              ? const KeamananAkunScreen(hasPasswordOverride: true)
              : const LoginScreen(),
        ),
      );

      Future<void> press(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      Future<void> verify() async {
        const code = '738296';
        for (var i = 0; i < code.length; i++) {
          await tester.enterText(find.byKey(Key('otp_box_$i')), code[i]);
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(requests.last.$1, '/v1/auth/otp/verify');
        expect(requests.last.$2['code'], code);
        expect(find.text('Buat Kata Sandi Baru'), findsOneWidget);
      }

      Future<void> password(String value) async {
        for (final key in [
          'input_new_password',
          'input_confirm_new_password',
        ]) {
          await tester.enterText(find.byKey(Key(key)), value);
        }
        await press('btn_simpan_sandi_baru');
      }

      const email = 'recovery@example.test';
      final identifier = find.byKey(const Key('input_forgot_identifier'));
      await press('link_lupa_kata_sandi');
      await tester.enterText(identifier, 'old@example.test');
      await press('btn_kirim_kode_otp');
      await press('btn_ganti_kontak_pemulihan');
      expect(
        tester.widget<TextField>(identifier).controller!.text,
        'old@example.test',
      );
      await tester.enterText(identifier, email);
      await press('btn_kirim_kode_otp');
      await verify();

      await password('é' * 37);
      expect(find.textContaining('Kata sandi terlalu panjang'), findsOneWidget);
      expect(requests.map((r) => r.$1), [
        '/v1/auth/otp/send',
        '/v1/auth/otp/send',
        '/v1/auth/otp/verify',
      ]);
      final sessionBeforeReset = api.sessionGeneration;
      await password('passwordBaru123');
      expect(find.text('Berhasil Diubah!'), findsNothing);
      expect(find.byKey(const Key('btn_simpan_sandi_baru')), findsNothing);
      expect(find.textContaining('Minta kode baru'), findsOneWidget);
      expect(tester.widget<TextField>(identifier).controller!.text, email);
      expect(api.sessionGeneration, sessionBeforeReset);

      await press('btn_kirim_kode_otp');
      await verify();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('input_new_password')))
            .controller!
            .text,
        isEmpty,
      );
      await password('passwordBaru123');
      expect(find.text('Berhasil Diubah!'), findsOneWidget);
      await press('btn_masuk_sekarang_reset_success');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(ForgotPasswordScreen), findsNothing);
      expect(
        Navigator.of(tester.element(find.byType(LoginScreen))).canPop(),
        isFalse,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('input_login_identifier')))
            .controller!
            .text,
        email,
      );
      expect(requests.map((r) => r.$1), [
        '/v1/auth/otp/send',
        '/v1/auth/otp/send',
        '/v1/auth/otp/verify',
        '/v1/auth/reset-password',
        '/v1/auth/otp/send',
        '/v1/auth/otp/verify',
        '/v1/auth/reset-password',
      ]);
      expect(requests.skip(1).map((r) => r.$2['target']), everyElement(email));
      expect(
        requests
            .where((r) => r.$1 == '/v1/auth/reset-password')
            .map((r) => r.$2['verification_token']),
        ['fixture-proof-2', 'fixture-proof-3'],
      );
    }, skip: !CustomerEnvironment.qa);
  }
}
