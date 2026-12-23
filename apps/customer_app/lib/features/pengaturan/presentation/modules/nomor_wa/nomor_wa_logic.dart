import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_policy.dart';
import 'package:rideon/features/auth/data/wa_gateway_service.dart';

import '../shared/settings_session.dart';

class NomorWaLogic {
  NomorWaLogic(this._session, {WaGatewayService? gateway})
    : _gateway = gateway ?? WaGatewayService();

  final SettingsSession _session;
  final WaGatewayService _gateway;
  static const _purpose = 'UPDATE_CONTACT';

  String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');

  String _canonical(String value) {
    final digits = _digits(value);
    return digits.startsWith('0') ? '62${digits.substring(1)}' : digits;
  }

  String validate({
    required String? password,
    required String oldPhone,
    required String newPhone,
    required String oldDialCode,
    required String newDialCode,
    required String? currentPhone,
  }) {
    if (password != null && password.trim().isEmpty) {
      throw 'Masukkan kata sandi akun untuk konfirmasi keamanan.';
    }
    final previous = currentPhone == null ? null : _canonical(currentPhone);
    if (previous != null) {
      if (oldPhone.trim().isEmpty) {
        throw 'Masukkan nomor WhatsApp lama akun Anda.';
      }
      if (_digits('$oldDialCode$oldPhone') != previous) {
        throw 'Nomor WhatsApp lama yang Anda masukkan tidak sesuai dengan nomor terdaftar di akun.';
      }
    }
    if (newPhone.trim().isEmpty) throw 'Masukkan nomor WhatsApp baru Anda.';
    final target = '$newDialCode${_digits(newPhone)}';
    if (_digits(target) == previous) {
      throw 'Nomor WhatsApp baru tidak boleh sama dengan nomor lama.';
    }
    if (!isValidCustomerPhone(target)) throw 'Nomor WhatsApp baru tidak valid.';
    return target;
  }

  Future<WaOtpSendResult> sendOtp(String target, {String? password}) async {
    final api = _session.requireActive();
    if (password != null && !await api.verifyPassword(password)) {
      throw 'Kata sandi akun yang Anda masukkan salah.';
    }
    _session.requireActive();
    final result = await _gateway.sendOtp(target, purpose: _purpose);
    _session.requireActive();
    return result;
  }

  Future<CustomerUser?> verifyOtpAndSave({
    required String target,
    required String code,
    required String? password,
    required bool Function() canSave,
  }) async {
    _session.requireActive();
    final verified = await _gateway.verifyOtp(target, code, purpose: _purpose);
    if (!canSave()) return null;
    final api = _session.requireActive();
    if (!verified) throw 'Kode OTP salah atau telah kedaluwarsa.';
    final user = await api.updateProfile(
      phone: target,
      currentPassword: password,
    );
    _session.requireActive();
    if (!user.phoneVerified || _canonical(user.phone) != _digits(target)) {
      throw 'Nomor WhatsApp belum terverifikasi. Silakan coba lagi.';
    }
    return user;
  }
}
