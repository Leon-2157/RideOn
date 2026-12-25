import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'otp_delivery.dart';

class EmailOtpSendResult {
  final bool success;
  final String? message;
  final String? error;
  final String? devOtp;

  const EmailOtpSendResult({
    required this.success,
    this.message,
    this.error,
    this.devOtp,
  });
}

class EmailOtpVerifyResult {
  final bool success;
  final String? message;
  final String? error;

  const EmailOtpVerifyResult({required this.success, this.message, this.error});
}

/// Service komunikasi pengiriman & verifikasi kode OTP Email via RideOn Gateway
class EmailOtpService {
  final String? customBaseUrl;
  final HttpClient Function()? clientFactory;

  EmailOtpService({this.customBaseUrl, this.clientFactory});

  List<String> get _candidates => [
    if (kDebugMode && clientFactory != null && customBaseUrl != null)
      customBaseUrl!,
  ];

  HttpClient _createClient() {
    final client = clientFactory != null ? clientFactory!() : HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);
    return client;
  }

  /// Kirim kode verifikasi OTP ke alamat email via rideon-api.
  Future<EmailOtpSendResult> sendOtp(
    String email, {
    String purpose = 'REGISTER',
  }) async {
    if (customBaseUrl == null && clientFactory == null) {
      try {
        final simulation = await OtpDelivery(
          email.trim().toLowerCase(),
          'EMAIL',
          purpose,
        ).send();
        return EmailOtpSendResult(
          success: true,
          message: simulation == null
              ? 'Kode verifikasi telah dikirimkan ke email Anda.'
              : 'Masukkan kode verifikasi untuk melanjutkan.',
          devOtp: simulation,
        );
      } catch (_) {
        return const EmailOtpSendResult(
          success: false,
          error: 'Gagal mengirim kode verifikasi email.',
        );
      }
    }

    String? lastError;

    for (final candidate in _candidates) {
      HttpClient? client;
      try {
        client = _createClient();
        final uri = Uri.parse('$candidate/api/email/otp/send');
        final req = await client
            .postUrl(uri)
            .timeout(const Duration(seconds: 4));
        req.headers.contentType = ContentType.json;
        req.write(
          jsonEncode({
            'email': email.trim().toLowerCase(),
            'purpose': purpose.toUpperCase(),
          }),
        );
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 5));

        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;

        if (res.statusCode == 200 && data['success'] == true) {
          final simulation = checkedOtpDelivery(data, legacyEmail: true);
          return EmailOtpSendResult(
            success: true,
            message: simulation != null
                ? 'Masukkan kode verifikasi untuk melanjutkan.'
                : data['message'] ??
                      'Kode verifikasi telah dikirimkan ke email Anda.',
            devOtp: simulation,
          );
        } else {
          return EmailOtpSendResult(
            success: false,
            error: data['error'] ?? 'Gagal mengirim kode verifikasi email.',
          );
        }
      } catch (e) {
        lastError = e.toString();
        continue;
      } finally {
        client?.close(force: true);
      }
    }

    return EmailOtpSendResult(
      success: false,
      error: 'Layanan email verification tidak dapat dihubungi ($lastError)',
    );
  }

  /// Verifikasi kode OTP 6 digit email via rideon-api
  Future<EmailOtpVerifyResult> verifyOtp(
    String email,
    String code, {
    String purpose = 'REGISTER',
  }) async {
    if (customBaseUrl == null && clientFactory == null) {
      try {
        final ok = await OtpDelivery(
          email.trim().toLowerCase(),
          'EMAIL',
          purpose,
        ).verify(code.trim());
        return EmailOtpVerifyResult(
          success: ok,
          message: ok ? 'Alamat email berhasil diverifikasi.' : null,
          error: ok ? null : 'Kode verifikasi yang Anda masukkan salah.',
        );
      } catch (e) {
        return EmailOtpVerifyResult(success: false, error: e.toString());
      }
    }

    String? lastError;

    for (final candidate in _candidates) {
      HttpClient? client;
      try {
        client = _createClient();
        final uri = Uri.parse('$candidate/api/email/otp/verify');
        final req = await client
            .postUrl(uri)
            .timeout(const Duration(seconds: 4));
        req.headers.contentType = ContentType.json;
        req.write(
          jsonEncode({
            'email': email.trim().toLowerCase(),
            'purpose': purpose.toUpperCase(),
            'code': code.trim(),
          }),
        );
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 5));

        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;

        if (res.statusCode == 200 &&
            data['success'] == true &&
            data['error'] == null &&
            (!data.containsKey('verified') || data['verified'] == true)) {
          return EmailOtpVerifyResult(
            success: true,
            message: data['message'] ?? 'Alamat email berhasil diverifikasi.',
          );
        } else {
          return EmailOtpVerifyResult(
            success: false,
            error: data['error'] ?? 'Kode verifikasi yang Anda masukkan salah.',
          );
        }
      } catch (e) {
        lastError = e.toString();
        continue;
      } finally {
        client?.close(force: true);
      }
    }

    return EmailOtpVerifyResult(
      success: false,
      error: 'Layanan verifikasi tidak dapat dihubungi ($lastError)',
    );
  }
}
