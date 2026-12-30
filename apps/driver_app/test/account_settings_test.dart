import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:driver_app/constants/app_colors.dart';
import 'package:driver_app/screens/account_settings/account_settings_screen.dart';
import 'package:driver_app/screens/account_settings/edit_profile_screen.dart';
import 'package:driver_app/screens/account_settings/driver_verification_screen.dart';
import 'package:driver_app/screens/account_settings/vehicle_info_screen.dart';
import 'package:driver_app/screens/account_settings/security_screen.dart';
import 'package:driver_app/screens/account_settings/privacy_policy_screen.dart';
import 'package:driver_app/screens/account_settings/theme_selection_sheet.dart';
import 'package:driver_app/screens/account_settings/logout_dialog.dart';
import 'package:driver_app/services/driver_api_service.dart';
import 'package:driver_app/services/image_picker_service.dart';
import 'package:driver_app/services/theme_service.dart';

class _FakeImagePickerService extends ImagePickerService {
  final XFile? fileToReturn;
  final Uint8List? bytesToReturn;

  _FakeImagePickerService({this.fileToReturn, this.bytesToReturn});

  @override
  Future<XFile?> pickImageFromGallery({
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
  }) async =>
      fileToReturn;

  @override
  Future<XFile?> pickImageFromCamera({
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
  }) async =>
      fileToReturn;

  @override
  Future<Uint8List?> readBytes(XFile file) async => bytesToReturn;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pengaturan Akun Screen & Sub-screens Tests', () {
    testWidgets('AccountSettingsScreen renders profile card and all menu items',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(
            initialDriverName: 'Joni Utama',
            initialPlateNumber: 'BK 4892 ABC',
          ),
        ),
      );

      // Verifikasi Header
      expect(find.text('Pengaturan Akun'), findsOneWidget);

      // Verifikasi Profil Driver
      expect(find.text('Joni Utama'), findsOneWidget);
      expect(find.textContaining('BK 4892 ABC', findRichText: true), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);

      // Verifikasi Menu Utama
      expect(find.text('PENGATURAN AKUN'), findsOneWidget);
      expect(find.text('Ubah Profil'), findsOneWidget);
      expect(find.text('Nama dan foto akun'), findsOneWidget);
      expect(find.text('Ubah Tema'), findsOneWidget);
      expect(find.text('Status Verifikasi'), findsOneWidget);
      expect(find.text('Informasi Kendaraan'), findsOneWidget);
      expect(find.text('Keamanan Akun'), findsOneWidget);

      // Verifikasi Kebijakan Privasi
      expect(find.text('Kebijakan Privasi & syarat'), findsOneWidget);
      expect(find.text('Ketentuan Penggunaan Platfrom'), findsOneWidget);

      // Verifikasi Tombol Keluar
      expect(find.text('KELUAR AKUN'), findsOneWidget);
    });

    testWidgets('Tapping KELUAR AKUN shows LogoutDialog with confirm and cancel buttons',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool logoutCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: AccountSettingsScreen(
            onLogout: () {
              logoutCalled = true;
            },
          ),
        ),
      );

      final keluarBtn = find.text('KELUAR AKUN');
      await tester.ensureVisible(keluarBtn);
      await tester.tap(keluarBtn);
      await tester.pumpAndSettle();

      expect(find.byType(LogoutDialog), findsOneWidget);
      expect(find.text('Keluar dari akun anda?'), findsOneWidget);
      expect(find.text('KELUAR'), findsOneWidget);
      expect(find.text('BATALKAN'), findsOneWidget);

      // Klik KELUAR
      await tester.tap(find.text('KELUAR'));
      await tester.pumpAndSettle();

      expect(logoutCalled, isTrue);
    });

    testWidgets('Tapping Ubah Tema opens ThemeSelectionSheet with options',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(),
        ),
      );

      await tester.tap(find.text('Ubah Tema'));
      await tester.pumpAndSettle();

      expect(find.byType(ThemeSelectionSheet), findsOneWidget);
      expect(find.text('Pilih Tema'), findsOneWidget);
      expect(find.text('Mode Terang'), findsOneWidget);
      expect(find.text('Mode Gelap'), findsOneWidget);
      expect(find.text('Ikuti Sistem'), findsOneWidget);
      expect(find.text('SELESAI'), findsOneWidget);

      // Tap Selesai
      await tester.tap(find.text('SELESAI'));
      await tester.pumpAndSettle();
      expect(find.byType(ThemeSelectionSheet), findsNothing);
    });

    testWidgets('Tapping Mode Gelap in ThemeSelectionSheet activates dark theme',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        ThemeService().reset();
      });

      ThemeService().reset();

      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(),
        ),
      );

      await tester.tap(find.text('Ubah Tema'));
      await tester.pumpAndSettle();

      // Tap Mode Gelap
      await tester.tap(find.text('Mode Gelap'));
      await tester.pumpAndSettle();

      // ThemeService immediately sets dark theme
      expect(ThemeService().currentTheme, AppThemeMode.dark);

      // Tap Selesai
      await tester.tap(find.text('SELESAI'));
      await tester.pumpAndSettle();

      expect(ThemeService().currentTheme, AppThemeMode.dark);
      expect(ThemeService().themeMode, ThemeMode.dark);
    });

    testWidgets('Tapping Mode Terang in ThemeSelectionSheet activates light theme',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        ThemeService().reset();
      });

      ThemeService().setTheme(AppThemeMode.dark);

      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(),
        ),
      );

      await tester.tap(find.text('Ubah Tema'));
      await tester.pumpAndSettle();

      // Tap Mode Terang
      await tester.tap(find.text('Mode Terang'));
      await tester.pumpAndSettle();

      expect(ThemeService().currentTheme, AppThemeMode.light);

      // Tap Selesai
      await tester.tap(find.text('SELESAI'));
      await tester.pumpAndSettle();

      expect(ThemeService().currentTheme, AppThemeMode.light);
      expect(ThemeService().themeMode, ThemeMode.light);
    });

    testWidgets('EditProfileScreen renders avatar, text field and saves name',
        (WidgetTester tester) async {
      String? savedName;

      await tester.pumpWidget(
        MaterialApp(
          home: EditProfileScreen(
            initialName: 'Joni Utama',
            onNameSaved: (name) {
              savedName = name;
            },
          ),
        ),
      );

      expect(find.text('Ubah Profil'), findsOneWidget);
      expect(find.text('Nama Lengkap'), findsOneWidget);
      expect(find.text('Joni Utama'), findsOneWidget);
      expect(find.text('SIMPAN PERUBAHAN'), findsOneWidget);

      // Edit nama
      await tester.enterText(find.byType(TextField), 'Peter Parker');
      await tester.tap(find.text('SIMPAN PERUBAHAN'));
      await tester.pumpAndSettle();

      expect(savedName, equals('Peter Parker'));
    });

    testWidgets('DriverVerificationScreen renders verification status and documents',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DriverVerificationScreen(
            status: 'Terverifikasi',
            verificationDate: '15 Oktober 2026',
          ),
        ),
      );

      expect(find.text('Verifikasi Driver'), findsWidgets);
      expect(find.text('Pastikan data dan dokumen kamu sudah lengkap.'), findsOneWidget);
      expect(find.text('Status Akun'), findsOneWidget);
      expect(find.text('Terverifikasi'), findsOneWidget);
      expect(find.text('Dokumen Pengemudi'), findsOneWidget);
      expect(find.text('KTP'), findsOneWidget);
      expect(find.text('SIM C'), findsOneWidget);
      expect(find.text('STNK'), findsOneWidget);
      expect(find.text('15 Oktober 2026'), findsOneWidget);
    });

    testWidgets('VehicleInfoScreen renders motorcycle specs and triggers edit mode',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: VehicleInfoScreen(
            brand: 'Honda',
            model: 'Vario 160',
            plateNumber: 'BL 1234 XX',
            color: 'Merah',
            year: '2024',
          ),
        ),
      );

      expect(find.text('Honda Vario 160'), findsOneWidget);
      expect(find.text('Sepeda Motor'), findsOneWidget);
      expect(find.text('Detail Kendaraan'), findsOneWidget);
      expect(find.text('Merek Kendaraan'), findsOneWidget);
      expect(find.text('Honda'), findsOneWidget);
      expect(find.text('BL 1234 XX'), findsOneWidget);
      expect(find.text('Ubah Informasi Kendaraan'), findsOneWidget);

      // Masuk ke mode edit
      final ubahBtn = find.text('Ubah Informasi Kendaraan');
      await tester.ensureVisible(ubahBtn);
      await tester.tap(ubahBtn);
      await tester.pumpAndSettle();

      expect(find.text('Perbarui'), findsOneWidget);
    });

    testWidgets('SecurityScreen validates password input and displays error',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SecurityScreen(),
        ),
      );

      expect(find.text('Keamanan Akun'), findsOneWidget);
      expect(find.text('Kata Sandi Saat ini *'), findsOneWidget);
      expect(find.text('Kata Sandi Baru *'), findsOneWidget);
      expect(find.text('Konfirmasi Sandi Baru'), findsOneWidget);
      expect(find.text('SIMPAN SANDI BARU'), findsOneWidget);

      // Klik simpan tanpa input kata sandi
      await tester.tap(find.text('SIMPAN SANDI BARU'));
      await tester.pumpAndSettle();

      expect(find.text('Kata sandi saat ini tidak boleh kosong'), findsOneWidget);
    });

    testWidgets('PrivacyPolicyScreen renders full terms and conditions content',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PrivacyPolicyScreen(),
        ),
      );

      expect(find.text('Kebijakan Privasi & syarat'), findsOneWidget);
      expect(find.text('Syarat & Ketentuan RideOn'), findsOneWidget);
      expect(find.text('Ketentuan umum penggunaan layanan transportas'), findsOneWidget);
      expect(find.text('1. Ketentuan Umum & Definisi'), findsOneWidget);
      expect(find.text('2. Tanggung Jawab & Kewajiban Customer'), findsOneWidget);
    });

    testWidgets(
        'AccountSettingsScreen renders 6 menu icons in primary purple on light mode and secondary on dark mode',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        ThemeService().reset();
      });

      const expectedMenuIcons = [
        Icons.person_outline_rounded,
        Icons.palette_outlined,
        Icons.check_circle_outline_rounded,
        Icons.two_wheeler_rounded,
        Icons.lock_outline_rounded,
        Icons.shield_outlined,
      ];

      ThemeService().setTheme(AppThemeMode.light);
      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(),
        ),
      );
      for (final iconData in expectedMenuIcons) {
        final iconWidget = tester.widget<Icon>(find.byIcon(iconData));
        expect(iconWidget.color, equals(AppColors.primary));
      }

      ThemeService().setTheme(AppThemeMode.dark);
      await tester.pumpAndSettle();
      for (final iconData in expectedMenuIcons) {
        final iconWidget = tester.widget<Icon>(find.byIcon(iconData));
        expect(iconWidget.color, equals(AppColors.secondary));
      }
    });

    testWidgets(
        'EditProfileScreen uploads photo, calls PATCH /v1/auth/me, and persists across reopen/cold restart',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        DriverApiService().resetForTest();
      });

      SharedPreferences.setMockInitialValues({});
      bool uploaded = false;
      String? patchedName;
      String? patchedAvatarUrl;

      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'jwt-edit-test',
              'user': {
                'id': 'usr-edit-1',
                'name': 'Budi Lama',
                'email': 'budi@rideon.my.id',
                'phone': '62852',
                'role': 'DRIVER',
                'status': 'ACTIVE',
                'avatar_url': '',
                'driver': {
                  'id': 'drv-edit-1',
                  'vehicle_type': 'MOTOR',
                  'vehicle_brand': 'Vario',
                  'vehicle_plate': 'BL 9999 XX',
                  'rating_avg': 5.0,
                  'total_trips': 3,
                  'is_online': false,
                  'wallet_balance': 0,
                  'cash_float_amount': 0,
                },
              },
            }),
            200,
          );
        }
        if (req.url.path == '/v1/upload') {
          uploaded = true;
          return http.Response(
            jsonEncode({
              'url': '/uploads/driver_profile/999-avatar.png',
            }),
            201,
          );
        }
        if (req.url.path == '/v1/auth/me' && req.method == 'PATCH') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          patchedName = body['name']?.toString();
          patchedAvatarUrl = body['avatar_url']?.toString();
          return http.Response(
            jsonEncode({
              'user': {
                'id': 'usr-edit-1',
                'name': patchedName,
                'email': 'budi@rideon.my.id',
                'phone': '62852',
                'role': 'DRIVER',
                'status': 'ACTIVE',
                'avatar_url': patchedAvatarUrl,
                'driver': {
                  'id': 'drv-edit-1',
                  'vehicle_type': 'MOTOR',
                  'vehicle_brand': 'Vario',
                  'vehicle_plate': 'BL 9999 XX',
                  'rating_avg': 5.0,
                  'total_trips': 3,
                  'is_online': false,
                  'wallet_balance': 0,
                  'cash_float_amount': 0,
                },
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final api = DriverApiService();
      api.resetForTest(client: mockClient);
      await api.login('budi@rideon.my.id', 'secret');

      // 1x1 transparent PNG bytes
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
      ]);
      final fakePicker = _FakeImagePickerService(
        fileToReturn: XFile.fromData(pngBytes, name: 'avatar.png'),
        bytesToReturn: pngBytes,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EditProfileScreen(
            initialName: 'Budi Lama',
            imagePickerService: fakePicker,
          ),
        ),
      );

      // Pilih foto dari galeri
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih Dari Galeri'));
      await tester.pumpAndSettle();

      // Ubah nama lalu simpan
      await tester.enterText(find.byType(TextField), 'Budi Baru');
      await tester.tap(find.text('SIMPAN PERUBAHAN'));
      await tester.pumpAndSettle();

      expect(uploaded, isTrue);
      expect(patchedName, 'Budi Baru');
      expect(patchedAvatarUrl, '/uploads/driver_profile/999-avatar.png');
      expect(api.cachedUserName, 'Budi Baru');
      expect(api.cachedAvatarUrl, '/uploads/driver_profile/999-avatar.png');

      // Simulasikan cold restart dan buka ulang AccountSettingsScreen tanpa argumen
      api.resetForTest(client: mockClient);
      await api.restoreSession();
      await tester.pumpWidget(
        const MaterialApp(
          home: AccountSettingsScreen(),
        ),
      );
      await tester.pump();
      expect(find.text('Budi Baru'), findsOneWidget);
      expect(find.textContaining('BL 9999 XX', findRichText: true), findsOneWidget);
      final netImages = tester.widgetList<Image>(find.byType(Image)).where(
            (img) =>
                img.image is NetworkImage &&
                (img.image as NetworkImage)
                    .url
                    .contains('/uploads/driver_profile/999-avatar.png'),
          );
      expect(netImages, isNotEmpty);
    });

    testWidgets(
        'EditProfileScreen shows error and stays open when backend save fails',
        (WidgetTester tester) async {
      addTearDown(() => DriverApiService().resetForTest());
      SharedPreferences.setMockInitialValues({});

      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'jwt-err-test',
              'user': {
                'id': 'usr-err-1',
                'name': 'Budi Asli',
                'email': 'budi@rideon.my.id',
                'phone': '62852',
                'role': 'DRIVER',
                'status': 'ACTIVE',
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'error': 'Database down'}), 500);
      });

      final api = DriverApiService();
      api.resetForTest(client: mockClient);
      await api.login('budi@rideon.my.id', 'secret');

      await tester.pumpWidget(
        const MaterialApp(
          home: EditProfileScreen(initialName: 'Budi Asli'),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Budi Gagal');
      await tester.tap(find.text('SIMPAN PERUBAHAN'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Gagal menyimpan profil'), findsOneWidget);
      expect(find.text('Profil berhasil diperbarui!'), findsNothing);
      expect(find.byType(EditProfileScreen), findsOneWidget);
      expect(api.cachedUserName, 'Budi Asli');
    });

    testWidgets(
        'EditProfileScreen without active session shows error instead of fake success',
        (WidgetTester tester) async {
      DriverApiService().resetForTest();
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        const MaterialApp(
          home: EditProfileScreen(initialName: 'Mitra Driver'),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Tanpa Sesi');
      await tester.tap(find.text('SIMPAN PERUBAHAN'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Gagal menyimpan profil'), findsOneWidget);
      expect(find.text('Profil berhasil diperbarui!'), findsNothing);
      expect(find.byType(EditProfileScreen), findsOneWidget);
    });
  });
}
