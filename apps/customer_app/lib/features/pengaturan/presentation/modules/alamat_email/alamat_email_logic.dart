import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_policy.dart';
import 'package:rideon/features/auth/data/email_otp_service.dart';

import '../shared/settings_session.dart';

class AlamatEmailLogic {
  AlamatEmailLogic(this._session, this._emailOtpService);

  final SettingsSession _session;
  final EmailOtpService _emailOtpService;
  static const _purpose = 'UPDATE_CONTACT';

  String validate({
    required String? password,
    required String oldEmail,
    required String newEmail,
    required String? currentEmail,
  }) {
    if (password != null && password.trim().isEmpty) {
      throw 'Masukkan kata sandi akun untuk konfirmasi keamanan.';
    }
    final target = newEmail.trim().toLowerCase();
    if (currentEmail != null) {
      final previous = oldEmail.trim().toLowerCase();
      if (previous.isEmpty) throw 'Masukkan alamat email lama akun Anda.';
      if (previous != currentEmail.trim().toLowerCase()) {
        throw 'Alamat email lama yang Anda masukkan tidak sesuai dengan akun ini.';
      }
      if (target.isEmpty) throw 'Masukkan alamat email baru Anda.';
      if (target == previous) {
        throw 'Alamat email baru tidak boleh sama dengan email lama.';
      }
    } else if (target.isEmpty) {
      throw 'Masukkan alamat email aktif Anda.';
    }
    if (!isValidCustomerEmail(target)) {
      throw 'Format alamat email tidak valid (contoh: user@gmail.com).';
    }
    return target;
  }

  Future<EmailOtpSendResult> sendOtp(String target, {String? password}) async {
    final api = _session.requireActive();
    if (password != null && !await api.verifyPassword(password)) {
      throw 'Kata sandi akun yang Anda masukkan salah.';
    }
    _session.requireActive();
    final result = await _emailOtpService.sendOtp(target, purpose: _purpose);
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
    final result = await _emailOtpService.verifyOtp(
      target,
      code,
      purpose: _purpose,
    );
    if (!canSave()) return null;
    final api = _session.requireActive();
    if (!result.success) throw 'Kode OTP salah atau telah kedaluwarsa.';
    final user = await api.updateProfile(
      email: target,
      currentPassword: password,
    );
    _session.requireActive();
    if (!user.emailVerified || user.email.trim().toLowerCase() != target) {
      throw 'Alamat email belum terverifikasi. Silakan coba lagi.';
    }
    return user;
  }
}
