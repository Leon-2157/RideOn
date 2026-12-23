import '../../../core/services/customer_api_service.dart';
import '../../../core/services/customer_environment.dart';

// Only the injected legacy email gateway uses devOtp as its simulation marker.
// Never use these aliases to interpret a /v1/auth response.
String? checkedOtpDelivery(
  Map<String, dynamic> response, {
  bool legacyEmail = false,
}) {
  const unavailable = FormatException('Pengiriman OTP tidak tersedia.');
  if (response['success'] != true || response['error'] != null) {
    throw unavailable;
  }
  final codes = [
    'simulated_code',
    'devOtp',
    'code',
  ].where(response.containsKey);
  if (codes.isEmpty &&
      (response['simulated'] == null || response['simulated'] == false) &&
      response['provider_used'] != 'simulated_local') {
    return null;
  }
  if (!CustomerEnvironment.qa || codes.length != 1) throw unavailable;
  final code = response[codes.single];
  final devOtp =
      legacyEmail &&
      codes.single == 'devOtp' &&
      !response.containsKey('simulated');
  if ((!devOtp && response['simulated'] != true) ||
      code is! String ||
      !RegExp(r'^[0-9]{6}$').hasMatch(code)) {
    throw unavailable;
  }
  return code;
}

class OtpDelivery {
  final String target;
  final String channel;
  final String purpose;

  const OtpDelivery(this.target, this.channel, this.purpose);

  Future<String?> send() async {
    final data = await CustomerApiService().sendOtp(
      target: target,
      channel: channel,
      purpose: purpose,
    );
    return data['simulated_code'] as String;
  }

  Future<bool> verify(String code) => CustomerApiService().verifyOtp(
    target: target,
    channel: channel,
    purpose: purpose,
    code: code,
  );
}
