import '../../../../../core/services/customer_api_service.dart';
import '../../../../../core/services/customer_policy.dart';
import '../../../data/auth_service.dart';
import '../../../data/otp_delivery.dart';

class ForgotPasswordLogic {
  final _api = CustomerApiService();
  final _generation = CustomerApiService().sessionGeneration;

  bool isEmail(String text) => text.trim().contains('@');

  OtpDelivery? deliveryFor(String input) {
    final target = input.trim();
    if (isEmail(target)) {
      return isValidCustomerEmail(target)
          ? OtpDelivery(target.toLowerCase(), 'EMAIL', 'RESET_PASSWORD')
          : null;
    }
    return isValidCustomerPhone(target)
        ? OtpDelivery(
            AuthService().normalizePhoneNumber(target),
            'WHATSAPP',
            'RESET_PASSWORD',
          )
        : null;
  }

  void _requireCurrent() {
    if (_api.sessionGeneration != _generation) {
      throw CustomerApiException('Sesi telah berubah');
    }
  }

  Future<String?> sendOtp(OtpDelivery delivery) async {
    _requireCurrent();
    final simulation = await delivery.send();
    _requireCurrent();
    return simulation;
  }

  Future<bool> verifyOtp(OtpDelivery delivery, String code) async {
    _requireCurrent();
    final verified = await delivery.verify(code);
    _requireCurrent();
    return verified;
  }

  Future<void> resetPassword(OtpDelivery delivery, String newPassword) async {
    _requireCurrent();
    await _api.resetPassword(
      target: delivery.target,
      channel: delivery.channel,
      newPassword: newPassword,
    );
  }
}
