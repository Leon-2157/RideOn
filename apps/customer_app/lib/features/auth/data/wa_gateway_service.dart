import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/services/customer_environment.dart';
import 'otp_delivery.dart';

class WaOtpSendResult {
  final bool success;
  final bool simulated;
  final String? simulatedCode;
  final String? message;
  final String? error;

  const WaOtpSendResult({
    required this.success,
    this.simulated = false,
    this.simulatedCode,
    this.message,
    this.error,
  });
}

/// Service komunikasi ke RideOn WhatsApp Gateway (`services/wa-gateway`)
class WaGatewayService {
  final String? customBaseUrl;
  final HttpClient Function()? clientFactory;

  WaGatewayService({this.customBaseUrl, this.clientFactory});

  List<String> get _candidates => [
    if (kDebugMode && clientFactory != null && customBaseUrl != null)
      customBaseUrl!
    else if (clientFactory == null &&
        customBaseUrl == null &&
        CustomerEnvironment.api.isNotEmpty)
      CustomerEnvironment.api,
  ];

  HttpClient _createClient() {
    final client = clientFactory != null ? clientFactory!() : HttpClient();
    client.connectionTimeout = const Duration(seconds: 3);
    return client;
  }

  /// Cek kesehatan server WA Gateway
  Future<bool> isGatewayOnline() async {
    for (final candidate in _candidates) {
      HttpClient? client;
      try {
        client = _createClient();
        final uri = Uri.parse('$candidate/health');
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 3));
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 3));
        if (res.statusCode == 200) {
          return true;
        }
      } catch (_) {
        continue;
      } finally {
        client?.close(force: true);
      }
    }
    return false;
  }

  /// Kirim kode OTP pendaftaran atau reset kata sandi via rideon-api / WA Gateway
  Future<WaOtpSendResult> sendOtp(
    String phoneNumber, {
    String purpose = 'REGISTER',
  }) async {
    if (customBaseUrl == null && clientFactory == null) {
      try {
        final simulation = await OtpDelivery(
          phoneNumber,
          'WHATSAPP',
          purpose,
        ).send();
        return WaOtpSendResult(
          success: true,
          simulated: simulation != null,
          simulatedCode: simulation,
          message: simulation == null
              ? 'OTP terkirim via WhatsApp'
              : 'Masukkan kode verifikasi untuk melanjutkan.',
        );
      } catch (_) {
        return const WaOtpSendResult(
          success: false,
          error: 'Gagal mengirim OTP WhatsApp',
        );
      }
    }

    String? lastError;

    for (final candidate in _candidates) {
      HttpClient? client;
      try {
        client = _createClient();
        final uri = Uri.parse('$candidate/api/otp/send');
        final req = await client
            .postUrl(uri)
            .timeout(const Duration(seconds: 3));
        req.headers.contentType = ContentType.json;
        req.write(
          jsonEncode({
            'phoneNumber': phoneNumber,
            'purpose': purpose.toUpperCase(),
          }),
        );
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 4));

        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;

        if (res.statusCode == 200 && data['success'] == true) {
          final simulation = checkedOtpDelivery(data);
          return WaOtpSendResult(
            success: true,
            simulated: simulation != null,
            simulatedCode: simulation,
            message: simulation != null
                ? 'Masukkan kode verifikasi untuk melanjutkan.'
                : data['message'] ?? 'OTP terkirim via WhatsApp',
          );
        } else {
          return WaOtpSendResult(
            success: false,
            error: data['error'] ?? 'Gagal mengirim OTP WhatsApp',
          );
        }
      } catch (e) {
        lastError = e.toString();
        continue;
      } finally {
        client?.close(force: true);
      }
    }

    return WaOtpSendResult(
      success: false,
      error: 'Layanan WhatsApp Gateway tidak dapat dihubungi ($lastError)',
    );
  }

  /// Verifikasi kode OTP 6 digit
  Future<bool> verifyOtp(
    String phoneNumber,
    String code, {
    String purpose = 'REGISTER',
  }) async {
    if (customBaseUrl == null && clientFactory == null) {
      try {
        return await OtpDelivery(phoneNumber, 'WHATSAPP', purpose).verify(code);
      } catch (_) {
        return false;
      }
    }

    for (final candidate in _candidates) {
      HttpClient? client;
      try {
        client = _createClient();
        final uri = Uri.parse('$candidate/api/otp/verify');
        final req = await client
            .postUrl(uri)
            .timeout(const Duration(seconds: 3));
        req.headers.contentType = ContentType.json;
        req.write(
          jsonEncode({
            'phoneNumber': phoneNumber,
            'purpose': purpose.toUpperCase(),
            'code': code,
          }),
        );
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 4));

        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;

        if (res.statusCode == 200 &&
            data['success'] == true &&
            data['error'] == null &&
            (!data.containsKey('verified') || data['verified'] == true)) {
          return true;
        }
      } catch (_) {
        continue;
      } finally {
        client?.close(force: true);
      }
    }
    return false;
  }
}
