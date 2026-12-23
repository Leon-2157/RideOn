import 'package:rideon/core/services/customer_api_service.dart';

/// One form belongs to the session that opened it, including across OTP steps.
class SettingsSession {
  final int _generation = CustomerApiService().sessionGeneration;

  bool get unchanged => _generation == CustomerApiService().sessionGeneration;

  CustomerApiService requireActive() {
    final api = CustomerApiService();
    if (!unchanged || !api.hasSession) {
      throw 'Sesi login tidak aktif. Silakan masuk kembali.';
    }
    return api;
  }
}
