import 'dart:async';
import 'dart:convert';

import 'package:rideon/core/services/customer_environment.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/pengaturan/presentation/pages/pengaturan_akun_screen.dart';
import 'package:rideon/features/auth/presentation/pages/forgot_password_screen.dart';

const _account = {'id': 'customer-a', 'name': 'Ayu', 'has_password': true};

Future<void> mockSession(MockClient client) async {
  SharedPreferences.setMockInitialValues({
    CustomerApiService.sessionKey: jsonEncode({
      'token': 'test-a',
      'user': _account,
    }),
  });
  final api = CustomerApiService()..resetForTest(client: client);
  await api.restoreSession();
  expect(api.hasSession, isTrue);
}

Future<List<http.Request>> _passwordSession({bool reject = false}) async {
  final requests = <http.Request>[];
  await mockSession(
    MockClient((request) async {
      requests.add(request);
      if (reject) {
        return http.Response(
          '{"error":"Kata sandi saat ini yang Anda masukkan salah."}',
          400,
        );
      }
      return http.Response('{"success":true}', 200);
    }),
  );
  return requests;
}

const _user = {
  'id': 'customer-a',
  'name': 'Ayu Baru',
  'email': 'ayu+uji@example.technology',
  'phone': '6281234567890',
  'email_verified': false,
  'phone_verified': true,
  'terms_version': 's1',
  'privacy_version': 'p2',
};

http.Response _profile() => http.Response(jsonEncode({'user': _user}), 200);

void main() {
  final api = CustomerApiService();
  setUp(() async {
    await mockSession(
      MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/v1/auth/me') {
          return http.Response(jsonEncode({'user': _account}), 200);
        }
        return http.Response('{"error":"Unexpected request"}', 404);
      }),
    );
  });

  tearDown(() {
    CustomerApiService().resetForTest();
  });

  testWidgets(
    'PengaturanAkunScreen renders all elements strictly matching Figma',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));

      // Header & Profile Card
      expect(find.text('Pengaturan Akun'), findsOneWidget);
      expect(find.text('Ayu'), findsOneWidget);
      expect(find.text('Belum Terverifikasi'), findsOneWidget);
      expect(find.text('Belum ditambahkan'), findsOneWidget);

      // Settings group
      expect(find.text('PENGATURAN AKUN'), findsOneWidget);
      expect(find.text('Ubah Profil'), findsOneWidget);
      expect(find.text('Ubah Tema'), findsNothing);
      expect(find.text('Nomor WhatsApp'), findsOneWidget);
      expect(find.text('Alamat Email'), findsOneWidget);
      expect(find.text('Keamanan Akun'), findsOneWidget);
      expect(find.text('Lokasi Anda'), findsOneWidget);

      // Terms & Logout
      expect(find.text('Kebijakan Privasi & syarat'), findsOneWidget);
      expect(find.text('KELUAR AKUN'), findsOneWidget);
    },
  );

  testWidgets('PengaturanAkunScreen opens Logout confirmation dialog', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));

    await tester.tap(find.text('KELUAR AKUN'));
    await tester.pumpAndSettle();

    expect(find.text('Keluar dari akun anda?'), findsOneWidget);
    expect(find.text('KELUAR'), findsOneWidget);
    expect(find.text('BATALKAN'), findsOneWidget);

    // Cancel dialog
    await tester.tap(find.text('BATALKAN'));
    await tester.pumpAndSettle();

    expect(find.text('Keluar dari akun anda?'), findsNothing);
  });

  testWidgets('PengaturanAkunScreen navigates to sub-screens', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));

    // Test Ubah Profil navigation
    await tester.tap(find.text('Ubah Profil'));
    await tester.pumpAndSettle();
    expect(find.byType(UbahProfilScreen), findsOneWidget);
    expect(find.text('Nama Lengkap'), findsOneWidget);
    expect(find.text('SIMPAN PERUBAHAN'), findsOneWidget);

    // Go back
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(PengaturanAkunScreen), findsOneWidget);

    // Test Keamanan Akun navigation
    await tester.tap(find.text('Keamanan Akun'));
    await tester.pumpAndSettle();
    expect(find.byType(KeamananAkunScreen), findsOneWidget);
    expect(find.text('Kata Sandi Saat ini *'), findsOneWidget);
    expect(find.text('SIMPAN SANDI BARU'), findsOneWidget);

    // Go back
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(PengaturanAkunScreen), findsOneWidget);

    // Test Alamat Email navigation
    await tester.tap(find.text('Alamat Email'));
    await tester.pumpAndSettle();
    expect(find.byType(AlamatEmailScreen), findsOneWidget);
    expect(find.text('VERIFIKASI EMAIL'), findsOneWidget);

    // Go back
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(PengaturanAkunScreen), findsOneWidget);

    // Test Kebijakan Privasi navigation
    await tester.tap(find.text('Kebijakan Privasi & syarat'));
    await tester.pumpAndSettle();
    expect(find.byType(KebijakanPrivasiScreen), findsOneWidget);
  });

  testWidgets('NomorWaScreen renders 3 inputs and validates old phone match', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: NomorWaScreen(
          isPhoneVerified: true,
          currentPhone: '+6285323441080',
        ),
      ),
    );

    expect(find.text('Nomor WhatsApp'), findsOneWidget);
    expect(find.textContaining('+6285323441080'), findsOneWidget);
    expect(find.text('Konfirmasi Kata Sandi Akun'), findsOneWidget);
    expect(find.text('Nomor WhatsApp Lama'), findsOneWidget);
    expect(find.text('Nomor WhatsApp Baru'), findsOneWidget);
    expect(find.text('KIRIM KODE OTP WHATSAPP'), findsOneWidget);

    // 1. Tap send without filling fields -> Error kata sandi kosong
    await tester.tap(find.text('KIRIM KODE OTP WHATSAPP'));
    await tester.pumpAndSettle();
    expect(
      find.text('Masukkan kata sandi akun untuk konfirmasi keamanan.'),
      findsOneWidget,
    );

    // 2. Isi kata sandi -> Error nomor lama kosong
    await tester.enterText(find.byType(TextField).at(0), 'password123');
    await tester.tap(find.text('KIRIM KODE OTP WHATSAPP'));
    await tester.pumpAndSettle();
    expect(
      find.text('Masukkan nomor WhatsApp lama akun Anda.'),
      findsOneWidget,
    );

    // 3. Isi nomor lama yang salah -> Error nomor lama tidak cocok
    await tester.enterText(find.byType(TextField).at(1), '81234567890');
    await tester.enterText(find.byType(TextField).at(2), '85555555555');
    await tester.tap(find.text('KIRIM KODE OTP WHATSAPP'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nomor WhatsApp lama yang Anda masukkan tidak sesuai dengan nomor terdaftar di akun.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'AlamatEmailScreen adapts between 2-field (new) and 3-field (update) modes',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Case 1: Belum ada email (2 Fields)
      await tester.pumpWidget(
        const MaterialApp(home: AlamatEmailScreen(currentEmail: '')),
      );

      expect(find.text('Alamat Email'), findsOneWidget);
      expect(find.text('Hubungkan Email Anda'), findsOneWidget);
      expect(find.text('Konfirmasi Kata Sandi Akun'), findsOneWidget);
      expect(find.text('Alamat Email Aktif'), findsOneWidget);
      expect(find.text('Alamat Email Lama'), findsNothing);
      expect(find.text('VERIFIKASI EMAIL'), findsOneWidget);

      // Case 2: Sudah ada email (3 Fields)
      await tester.pumpWidget(
        const MaterialApp(
          home: AlamatEmailScreen(
            isEmailVerified: true,
            currentEmail: 'peter@gmail.com',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Perbarui Alamat Email'), findsOneWidget);
      expect(find.text('Konfirmasi Kata Sandi Akun'), findsOneWidget);
      expect(find.text('Alamat Email Lama'), findsOneWidget);
      expect(find.text('Alamat Email Baru'), findsOneWidget);

      // Validasi submit kosong
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      expect(
        find.text('Masukkan kata sandi akun untuk konfirmasi keamanan.'),
        findsOneWidget,
      );

      // Validasi email lama salah
      await tester.enterText(find.byType(TextField).at(0), 'password123');
      await tester.enterText(find.byType(TextField).at(1), 'wrong@gmail.com');
      await tester.enterText(find.byType(TextField).at(2), 'new@gmail.com');
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Alamat email lama yang Anda masukkan tidak sesuai dengan akun ini.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AlamatEmailScreen validates empty active email and invalid email format in 2-field mode',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: AlamatEmailScreen(currentEmail: '')),
      );

      // Enter password but leave active email empty
      await tester.enterText(find.byType(TextField).at(0), 'password123');
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      expect(find.text('Masukkan alamat email aktif Anda.'), findsOneWidget);

      // Enter invalid email format
      await tester.enterText(find.byType(TextField).at(1), 'invalid-email');
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      expect(
        find.text('Format alamat email tidak valid (contoh: user@gmail.com).'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AlamatEmailScreen validates same new email as old email in 3-field mode',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AlamatEmailScreen(
            isEmailVerified: true,
            currentEmail: 'peter@gmail.com',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'password123');
      await tester.enterText(find.byType(TextField).at(1), 'peter@gmail.com');
      await tester.enterText(find.byType(TextField).at(2), 'peter@gmail.com');
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      expect(
        find.text('Alamat email baru tidak boleh sama dengan email lama.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('AlamatEmailScreen toggles password visibility eye icon', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: AlamatEmailScreen(currentEmail: '')),
    );

    // Initial password field is obscured
    final obscureFinder = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText == true,
    );
    expect(obscureFinder, findsOneWidget);
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

    // Tap visibility icon to show password
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pumpAndSettle();

    final visibleFinder = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText == false,
    );
    expect(visibleFinder, findsWidgets);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
  });

  testWidgets('Email belum diverifikasi tetap memerlukan sesi REST', (
    tester,
  ) async {
    await api.logout();
    await tester.pumpWidget(
      const MaterialApp(
        home: AlamatEmailScreen(
          currentEmail: 'nama+uji@example.technology',
          hasPasswordOverride: false,
        ),
      ),
    );
    expect(find.text('Alamat Email Lama'), findsNothing);
    await tester.enterText(
      find.byType(TextField),
      ' nama+uji@example.technology ',
    );
    await tester.tap(find.text('VERIFIKASI EMAIL'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sesi login tidak aktif. Silakan masuk kembali.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'PengaturanAkunScreen displays email section with initial Belum ditambahkan and +Tambahkan badge',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));

      expect(find.text('Alamat Email'), findsOneWidget);
      expect(find.text('• Belum ditambahkan'), findsOneWidget);
      expect(find.text('+Tambahkan'), findsNWidgets(2));
    },
  );

  testWidgets(
    'KeamananAkunScreen renders all fields, hints, and Lupa kata sandi link',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

      expect(find.text('Keamanan Akun'), findsOneWidget);
      expect(find.text('Kata Sandi Saat ini *'), findsOneWidget);
      expect(find.text('Masukkan sandi saat ini'), findsOneWidget);
      expect(find.text('Lupa kata sandi?'), findsOneWidget);
      expect(find.text('Kata Sandi Baru *'), findsOneWidget);
      expect(find.text('Minimal 8 karakter'), findsOneWidget);
      expect(find.text('Konfirmasi Sandi Baru'), findsOneWidget);
      expect(find.text('Ketik ulang sandi baru'), findsOneWidget);
      expect(find.text('SIMPAN SANDI BARU'), findsOneWidget);
    },
  );

  testWidgets('KeamananAkunScreen validates empty old password', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

    await tester.tap(find.text('SIMPAN SANDI BARU'));
    await tester.pumpAndSettle();

    expect(find.text('Masukkan kata sandi saat ini.'), findsOneWidget);
  });

  testWidgets('KeamananAkunScreen validates short new password (< 8 chars)', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

    await tester.enterText(
      find.byKey(const Key('field_old_password')),
      'oldpass123',
    );
    await tester.enterText(
      find.byKey(const Key('field_new_password')),
      'short',
    );
    await tester.tap(find.text('SIMPAN SANDI BARU'));
    await tester.pumpAndSettle();

    expect(find.text('Kata sandi baru minimal 8 karakter.'), findsOneWidget);
  });

  testWidgets(
    'KeamananAkunScreen validates new password same as old password',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

      await tester.enterText(
        find.byKey(const Key('field_old_password')),
        'samepassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_new_password')),
        'samepassword123',
      );
      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Kata sandi baru tidak boleh sama dengan kata sandi saat ini.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'KeamananAkunScreen validates password mismatch between new password and confirmation',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

      await tester.enterText(
        find.byKey(const Key('field_old_password')),
        'oldpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_new_password')),
        'newpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_confirm_password')),
        'different123',
      );
      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(
        find.text('Konfirmasi kata sandi baru tidak cocok.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'KeamananAkunScreen toggles password visibility for all 3 fields',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

      // Initial state: all 3 textfields are obscured
      final obscureFinder = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText == true,
      );
      expect(obscureFinder, findsNWidgets(3));
      expect(find.byIcon(Icons.visibility_off_outlined), findsNWidgets(3));
      expect(find.byIcon(Icons.visibility_outlined), findsNothing);

      // Toggle field 1
      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
      expect(find.byIcon(Icons.visibility_off_outlined), findsNWidgets(2));

      // Toggle field 2
      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(2));
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      // Toggle field 3
      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(3));
      expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    },
  );

  testWidgets(
    'KeamananAkunScreen navigates to ForgotPasswordScreen when clicking Lupa kata sandi?',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

      await tester.tap(find.text('Lupa kata sandi?'));
      await tester.pumpAndSettle();

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      expect(find.text('Lupa Kata Sandi?'), findsOneWidget);
    },
  );

  testWidgets(
    'KeamananAkunScreen updates password successfully, shows success dialog modal, and pops',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final requests = await _passwordSession();
      bool? popResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                popResult = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (ctx) =>
                        const KeamananAkunScreen(hasPasswordOverride: true),
                  ),
                );
              },
              child: const Text('OPEN KEAMANAN AKUN'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN KEAMANAN AKUN'));
      await tester.pumpAndSettle();

      expect(find.byType(KeamananAkunScreen), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('field_old_password')),
        'oldpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_new_password')),
        'newpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_confirm_password')),
        'newpassword123',
      );

      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.path, '/v1/auth/password');

      // Verify dialog modal appeared
      expect(find.text('Kata Sandi Berhasil Diperbarui!'), findsOneWidget);
      expect(
        find.text(
          'Kata sandi akun Anda telah berhasil diperbarui. Gunakan kata sandi baru ini untuk masuk ke akun RideOn berikutnya.',
        ),
        findsOneWidget,
      );
      expect(find.text('SELESAI'), findsOneWidget);

      // Tap SELESAI
      await tester.tap(find.text('SELESAI'));
      await tester.pumpAndSettle();

      // Dialog and KeamananAkunScreen should both be popped
      expect(find.byType(KeamananAkunScreen), findsNothing);
      expect(popResult, isTrue);
    },
  );

  testWidgets(
    'KeamananAkunScreen displays error message banner when password update fails',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _passwordSession(reject: true);
      await tester.pumpWidget(
        const MaterialApp(home: KeamananAkunScreen(hasPasswordOverride: true)),
      );

      await tester.enterText(
        find.byKey(const Key('field_old_password')),
        'wrongpassword',
      );
      await tester.enterText(
        find.byKey(const Key('field_new_password')),
        'newpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_confirm_password')),
        'newpassword123',
      );

      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(
        find.text('Kata sandi saat ini yang Anda masukkan salah.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Kata sandi tidak bisa diubah tanpa sesi REST', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));
    for (var i = 0; i < 3; i++) {
      await tester.enterText(
        find.byType(TextField).at(i),
        i == 0 ? 'lama1234' : 'baru1234',
      );
    }
    await api.logout();
    await tester.ensureVisible(find.text('SIMPAN SANDI BARU'));
    await tester.tap(find.text('SIMPAN SANDI BARU'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sesi login tidak aktif. Silakan masuk kembali.'),
      findsOneWidget,
    );
  });

  testWidgets('KeamananAkunScreen clears error banner when typing in fields', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: KeamananAkunScreen()));

    // Trigger validation error
    await tester.tap(find.text('SIMPAN SANDI BARU'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan kata sandi saat ini.'), findsOneWidget);

    // Enter text to clear error
    await tester.enterText(find.byKey(const Key('field_old_password')), 'a');
    await tester.pumpAndSettle();
    expect(find.text('Masukkan kata sandi saat ini.'), findsNothing);
  });

  testWidgets(
    'KeamananAkunScreen handles system pop on success dialog and pops screen with true',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _passwordSession();
      bool? popResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                popResult = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (ctx) =>
                        const KeamananAkunScreen(hasPasswordOverride: true),
                  ),
                );
              },
              child: const Text('OPEN'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('field_old_password')),
        'oldpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_new_password')),
        'newpassword123',
      );
      await tester.enterText(
        find.byKey(const Key('field_confirm_password')),
        'newpassword123',
      );

      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(find.text('Kata Sandi Berhasil Diperbarui!'), findsOneWidget);

      // Simulate system back gesture
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(KeamananAkunScreen), findsNothing);
      expect(popResult, isTrue);
    },
  );

  testWidgets(
    'PengaturanAkunScreen shows SnackBar when KeamananAkunScreen returns true',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));

      await tester.tap(find.text('Keamanan Akun'));
      await tester.pumpAndSettle();
      expect(find.byType(KeamananAkunScreen), findsOneWidget);

      // Simulate pop with true from KeamananAkunScreen
      Navigator.of(tester.element(find.byType(KeamananAkunScreen))).pop(true);
      await tester.pumpAndSettle();

      expect(find.byType(PengaturanAkunScreen), findsOneWidget);
      expect(find.text('Kata sandi berhasil diperbarui!'), findsOneWidget);
    },
  );
  testWidgets(
    'Status kontak dan versi persetujuan mengikuti bukti dari server',
    (tester) async {
      await mockSession(MockClient((_) async => _profile()));
      await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Aktif'), findsOneWidget);
      expect(find.text('Verifikasi'), findsOneWidget);
      expect(find.text('Disetujui: Syarat s1 · Privasi p2'), findsOneWidget);
      await tester.tap(find.text('Alamat Email'));
      await tester.pumpAndSettle();
      expect(find.text('Alamat Email Lama'), findsNothing);
    },
  );

  testWidgets('Respons profil terlambat tidak muncul sesudah keluar', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    await mockSession(MockClient((_) => pending.future));
    await tester.pumpWidget(const MaterialApp(home: PengaturanAkunScreen()));
    await tester.pump();
    await api.logout();
    pending.complete(_profile());
    await tester.pumpAndSettle();
    expect(find.text('Ayu Baru'), findsNothing);
    expect(find.text('Aktif'), findsNothing);
  });
  testWidgets(
    'Kirim ulang dan verifikasi memakai UPDATE_CONTACT, OTP salah tidak menyimpan',
    (tester) async {
      final requests = <http.Request>[];
      await mockSession(
        MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/send')) {
            return http.Response(
              jsonEncode({
                'success': true,
                'target': 'ayu+uji@example.technology',
                'channel': 'EMAIL',
                'purpose': 'UPDATE_CONTACT',
                'provider_used': 'simulated_local',
                'simulated': true,
                'simulated_code': '123456',
              }),
              200,
            );
          }
          return http.Response('{"success":false,"verified":false}', 200);
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(home: AlamatEmailScreen(hasPasswordOverride: false)),
      );
      await tester.enterText(
        find.byType(TextField),
        ' Ayu+uji@example.technology ',
      );
      await tester.tap(find.text('VERIFIKASI EMAIL'));
      await tester.pumpAndSettle();
      if (!CustomerEnvironment.qa) {
        expect(requests, isEmpty);
        expect(
          find.textContaining('Kode verifikasi tidak dapat diminta'),
          findsOneWidget,
        );
        expect(find.text('Kode OTP 6 Digit'), findsNothing);
        return;
      }
      expect(find.text('Kode OTP 6 Digit'), findsOneWidget);
      expect(find.textContaining('123456'), findsNothing);
      await tester.pump(const Duration(seconds: 61));
      await tester.tap(find.text('Kirim Ulang OTP'));
      await tester.pumpAndSettle();
      expect(find.textContaining('123456'), findsNothing);
      for (var i = 0; i < 6; i++) {
        await tester.enterText(find.byKey(Key('email_otp_digit_$i')), '1');
      }
      await tester.tap(find.text('VERIFIKASI & SIMPAN EMAIL'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('salah atau telah kedaluwarsa'),
        findsOneWidget,
      );
      expect(requests.map((r) => r.url.path), [
        '/v1/auth/otp/send',
        '/v1/auth/otp/send',
        '/v1/auth/otp/verify',
      ]);
      for (final request in requests) {
        final body = jsonDecode(request.body);
        expect(request.headers['authorization'], 'Bearer test-a');
        expect(body['purpose'], 'UPDATE_CONTACT');
        expect(body['channel'], 'EMAIL');
        expect(body['target'], 'ayu+uji@example.technology');
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('OTP simulasi WhatsApp hanya dapat dipakai dalam QA', (
    tester,
  ) async {
    await mockSession(
      MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': true,
            'target': '6281234567890',
            'channel': 'WHATSAPP',
            'purpose': 'UPDATE_CONTACT',
            'provider_used': 'simulated_local',
            'simulated': true,
            'simulated_code': '738296',
          }),
          200,
        ),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(home: NomorWaScreen(hasPasswordOverride: false)),
    );
    await tester.enterText(find.byType(TextField), '81234567890');
    await tester.tap(find.text('KIRIM KODE OTP WHATSAPP'));
    await tester.pumpAndSettle();
    expect(find.textContaining('738296'), findsNothing);
    expect(
      find.text('Verifikasi Kode OTP WhatsApp'),
      CustomerEnvironment.qa ? findsOneWidget : findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
