import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class KtpValidationResult {
  final bool isValid;
  final String? detectedNik;
  final String reason;
  final int matchedKeywords;

  const KtpValidationResult({
    required this.isValid,
    required this.reason,
    this.detectedNik,
    this.matchedKeywords = 0,
  });
}

/// Validates Indonesian e-KTP images on-device using ML Kit OCR text matching.
/// Rejects selfies, receipts, random objects, SIM, STNK, Paspor, and blurred images.
class KtpOcrValidator {
  @visibleForTesting
  static Future<KtpValidationResult> Function(String filePath)? validatorOverride;

  static const List<List<String>> _ktpKeywordGroups = [
    ['PROVINSI'],
    ['KABUPATEN', 'KOTA'],
    ['NIK'],
    ['NAMA'],
    ['TEMPAT', 'LAHIR'],
    ['JENIS KELAMIN', 'KELAMIN', 'LAKI-LAKI', 'PEREMPUAN'],
    ['ALAMAT'],
    ['RT/RW', 'RTRW', 'RT / RW'],
    ['KEL/DESA', 'KELURAHAN', 'DESA'],
    ['KECAMATAN'],
    ['AGAMA', 'ISLAM', 'KRISTEN', 'KATOLIK', 'HINDU', 'BUDDHA', 'KONGHUCU'],
    ['STATUS PERKAWINAN', 'PERKAWINAN', 'BELUM KAWIN', 'KAWIN'],
    ['PEKERJAAN'],
    ['KEWARGANEGARAAN', 'WNI'],
    ['BERLAKU HINGGA', 'SEUMUR HIDUP'],
    ['GOL. DARAH', 'GOL DARAH'],
  ];

  static const List<String> _nonKtpMarkers = [
    'PASPOR',
    'PASSPORT',
    'SURAT IZIN MENGEMUDI',
    'STNK',
    'SURAT TANDA NOMOR KENDARAAN',
  ];

  static String _cleanNikCandidate(String input) {
    final mapped = input
        .toUpperCase()
        .replaceAll('O', '0')
        .replaceAll('D', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1')
        .replaceAll('S', '5')
        .replaceAll('B', '8')
        .replaceAll('Z', '2');
    return mapped.replaceAll(RegExp(r'[\s\-:.]'), '');
  }

  static bool _isTrivialDigits(String nik) {
    return RegExp(r'^(\d)\1{15}$').hasMatch(nik);
  }

  static String? _extractNik(String rawText) {
    final lines = rawText.split(RegExp(r'[\r\n]+'));
    for (final line in lines) {
      final upper = line.toUpperCase();
      final nikIdx = upper.indexOf('NIK');
      if (nikIdx != -1) {
        final tail = upper.substring(nikIdx + 3);
        final cleaned = _cleanNikCandidate(tail);
        final match = RegExp(r'(\d{16})').firstMatch(cleaned);
        if (match != null) {
          final nik = match.group(1)!;
          if (!_isTrivialDigits(nik)) return nik;
        }
      }
    }

    final fallback = RegExp(r'\b(\d{16})\b').firstMatch(rawText);
    if (fallback != null) {
      final nik = fallback.group(1)!;
      if (!_isTrivialDigits(nik)) return nik;
    }
    return null;
  }

  @visibleForTesting
  static KtpValidationResult evaluateOcrText(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const KtpValidationResult(
        isValid: false,
        reason:
            'Foto ditolak: tidak terdeteksi teks e-KTP. Posisikan e-KTP di tempat terang dan fokus.',
      );
    }

    final normalized = trimmed.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final hasNonKtpMarker = _nonKtpMarkers.any(normalized.contains);
    final hasCoreKtpMarkers = normalized.contains('NIK') &&
        (normalized.contains('RT/RW') ||
            normalized.contains('RTRW') ||
            normalized.contains('RT / RW')) &&
        (normalized.contains('KEWARGANEGARAAN') || normalized.contains('WNI'));

    if (hasNonKtpMarker && !hasCoreKtpMarkers) {
      return const KtpValidationResult(
        isValid: false,
        reason: 'Foto ditolak: dokumen bukan e-KTP. Harap gunakan e-KTP asli.',
      );
    }

    int matchedGroups = 0;
    for (final group in _ktpKeywordGroups) {
      if (group.any(normalized.contains)) {
        matchedGroups++;
      }
    }

    final detectedNik = _extractNik(trimmed);
    final isValid =
        (detectedNik != null && matchedGroups >= 3) || matchedGroups >= 5;

    if (!isValid) {
      return KtpValidationResult(
        isValid: false,
        detectedNik: detectedNik,
        matchedKeywords: matchedGroups,
        reason:
            'Foto ditolak: gambar tidak dikenali sebagai e-KTP. Pastikan seluruh kartu e-KTP terlihat jelas dan tidak blur.',
      );
    }

    return KtpValidationResult(
      isValid: true,
      detectedNik: detectedNik,
      matchedKeywords: matchedGroups,
      reason: 'e-KTP valid terdeteksi.',
    );
  }

  static Future<KtpValidationResult> validateImageFile(String filePath) async {
    if (validatorOverride != null) {
      return validatorOverride!(filePath);
    }
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return const KtpValidationResult(
        isValid: true,
        reason: 'OCR dilewati di platform non-mobile.',
      );
    }

    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(filePath);
      final recognized = await recognizer.processImage(inputImage);
      return evaluateOcrText(recognized.text);
    } on MissingPluginException {
      return const KtpValidationResult(
        isValid: true,
        reason: 'OCR tidak tersedia di lingkungan pengujian ini.',
      );
    } catch (e) {
      debugPrint('[KtpOcrValidator] scan error: $e');
      return const KtpValidationResult(
        isValid: false,
        reason:
            'Gagal memindai e-KTP. Pastikan foto jelas, tidak buram/silau, lalu coba lagi.',
      );
    } finally {
      await recognizer.close();
    }
  }
}
