import '../shared/settings_session.dart';

class KeamananAkunLogic {
  KeamananAkunLogic(this._session);

  final SettingsSession _session;

  String? validatePasswords({
    required String? oldPass,
    required String newPass,
    required String confirmPass,
  }) {
    if (oldPass != null && oldPass.trim().isEmpty) {
      return 'Masukkan kata sandi saat ini.';
    }
    if (newPass.length < 8) {
      return 'Kata sandi baru minimal 8 karakter.';
    }
    if (newPass == oldPass) {
      return 'Kata sandi baru tidak boleh sama dengan kata sandi saat ini.';
    }
    if (confirmPass != newPass) {
      return 'Konfirmasi kata sandi baru tidak cocok.';
    }
    return null;
  }

  Future<void> updatePassword({
    required String? oldPass,
    required String newPass,
  }) => _session.requireActive().updatePassword(
    currentPassword: oldPass ?? '',
    newPassword: newPass,
  );
}
