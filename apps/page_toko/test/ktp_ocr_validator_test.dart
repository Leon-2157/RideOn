import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:page_toko/screens/auth/toko_login_screen.dart';
import 'package:page_toko/services/ktp_ocr_validator.dart';
import 'package:page_toko/services/toko_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('KtpOcrValidator.evaluateOcrText', () {
    test('accepts valid Indonesian e-KTP text and extracts 16-digit NIK', () {
      const sample = '''
PROVINSI ACEH
KOTA LHOKSEUMAWE
NIK : 1173021234560001
Nama : MUHAMMAD TAUFIQ
Tempat/Tgl Lahir : LHOKSEUMAWE, 01-01-1990
Jenis Kelamin : LAKI-LAKI
Alamat : JL. MERDEKA NO. 10
RT/RW : 001/002
Kel/Desa : BUKIT INDAH
Kecamatan : MUARA SATU
Agama : ISLAM
Status Perkawinan : KAWIN
Pekerjaan : WIRASWASTA
Kewarganegaraan : WNI
Berlaku Hingga : SEUMUR HIDUP
''';
      final result = KtpOcrValidator.evaluateOcrText(sample);
      expect(result.isValid, isTrue);
      expect(result.detectedNik, '1173021234560001');
      expect(result.matchedKeywords, greaterThanOrEqualTo(5));
    });

    test('cleans common OCR letter-digit confusions in NIK line', () {
      const sample = '''
PROVINSI ACEH
KOTA LHOKSEUMAWE
NIK : 1173O2123456OOOI
Nama : BUDI SANTOSO
Alamat : JL. SUDIRMAN
RT/RW : 002/003
Kewarganegaraan : WNI
''';
      final result = KtpOcrValidator.evaluateOcrText(sample);
      expect(result.isValid, isTrue);
      expect(result.detectedNik, '1173021234560001');
    });

    test('rejects empty text (selfie/blank/random object)', () {
      final result = KtpOcrValidator.evaluateOcrText('   ');
      expect(result.isValid, isFalse);
      expect(result.reason, contains('tidak terdeteksi teks e-KTP'));
    });

    test('rejects store receipt/invoice text', () {
      const receipt = '''
WARUNG KOPI ACEH
Jl. Merdeka No. 5
1x Kopi Sanger   15.000
1x Mie Aceh      25.000
TOTAL            40.000
TUNAI            50.000
KEMBALI          10.000
Terima Kasih
''';
      final result = KtpOcrValidator.evaluateOcrText(receipt);
      expect(result.isValid, isFalse);
    });

    test('rejects SIM card text', () {
      const sim = '''
KEPOLISIAN NEGARA REPUBLIK INDONESIA
SURAT IZIN MENGEMUDI
SIM C
1234-5678-901234
NAMA : JONI UTAMA
ALAMAT : LHOKSEUMAWE
''';
      final result = KtpOcrValidator.evaluateOcrText(sim);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('bukan e-KTP'));
    });

    test('rejects Paspor text', () {
      const passport = '''
REPUBLIK INDONESIA
PASPOR / PASSPORT
Type P  Country Code IDN
No. X1234567
Nama : AHMAD FAUZI
''';
      final result = KtpOcrValidator.evaluateOcrText(passport);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('bukan e-KTP'));
    });

    test('rejects 16-digit card number without KTP labels', () {
      const card = '''
BANK MANDIRI
4111 2222 3333 4444
4111222233334444
VALID THRU 12/29
''';
      final result = KtpOcrValidator.evaluateOcrText(card);
      expect(result.isValid, isFalse);
    });
  });

  group('TokoLoginScreen e-KTP scan gating', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      TokoApiService.enableLocalFallback = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'),
        (MethodCall call) async {
          if (call.method == 'pickImage') {
            return '/mock/path/ktp_test.jpg';
          }
          return null;
        },
      );
    });

    tearDown(() {
      KtpOcrValidator.validatorOverride = null;
    });

    testWidgets('rejects non-KTP photo and does not mark as uploaded',
        (WidgetTester tester) async {
      KtpOcrValidator.validatorOverride = (_) async => const KtpValidationResult(
            isValid: false,
            reason:
                'Foto ditolak: gambar tidak dikenali sebagai e-KTP. Pastikan seluruh kartu e-KTP terlihat jelas dan tidak blur.',
          );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(home: TokoLoginScreen(onLoginSuccess: () {})),
      );
      await tester.tap(find.byKey(const Key('link_daftar_sekarang')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_upload_identity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload foto e-KTP'));
      await tester.pumpAndSettle();

      expect(find.text('Terupload'), findsNothing);
      expect(find.textContaining('Foto ditolak:'), findsOneWidget);
    });

    testWidgets('accepts valid e-KTP photo and auto-fills 16-digit NIK',
        (WidgetTester tester) async {
      KtpOcrValidator.validatorOverride = (_) async => const KtpValidationResult(
            isValid: true,
            detectedNik: '1173021234560001',
            matchedKeywords: 8,
            reason: 'e-KTP valid terdeteksi.',
          );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(home: TokoLoginScreen(onLoginSuccess: () {})),
      );
      await tester.tap(find.byKey(const Key('link_daftar_sekarang')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_upload_identity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload foto e-KTP'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      expect(find.text('Terupload'), findsOneWidget);
      final nikField = tester.widget<TextField>(
        find.byKey(const Key('input_reg_identity_number')),
      );
      expect(nikField.controller?.text, '1173021234560001');
      expect(find.textContaining('NIK terisi otomatis'), findsOneWidget);
    });
  });
}
