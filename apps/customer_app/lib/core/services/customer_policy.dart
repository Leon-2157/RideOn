import 'customer_environment.dart';

bool isValidCustomerEmail(String value) {
  final email = value.trim();
  final parts = email.split('@');
  if (email.length > 191 || parts.length != 2 || parts.first.length > 64) {
    return false;
  }
  final atom = RegExp(r"^[a-zA-Z0-9!#$%&'*+/=?^_{|}~-]+$");
  final labels = parts.last.split('.');
  final label = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
  return parts.first.split('.').every(atom.hasMatch) &&
      labels.length >= 2 &&
      labels.every(label.hasMatch) &&
      RegExp(r'^[a-zA-Z]{2,63}$').hasMatch(labels.last);
}

bool isValidCustomerPhone(String value) {
  final raw = value.trim();
  if (!RegExp(r'^\+?[0-9][0-9 -]*$').hasMatch(raw) || raw.startsWith('+0')) {
    return false;
  }
  return RegExp(r'^(?:0|\+?62)8\d{8,11}$')
      .hasMatch(raw.replaceAll(RegExp(r'[ -]'), ''));
}

abstract final class CustomerPolicy {
  static const version = 'qa-1';
  static const available = CustomerEnvironment.qa;
  static const unavailable =
      'Syarat dan kebijakan privasi belum tersedia. Pendaftaran belum dibuka.';
  static const description = available
      ? 'Dokumen uji QA · $version'
      : unavailable;
  static const sections = <String, List<String>>{
    'Syarat & Ketentuan RideOn': [
      'Gunakan hanya data uji dan nomor simulasi. Jangan membuat pesanan atau transaksi nyata.',
      'Jaga kerahasiaan kata sandi dan kode OTP. Jangan gunakan akun uji milik orang lain.',
    ],
    'Kebijakan Privasi RideOn': [
      'RideOn menyimpan nama, nomor WhatsApp dan email opsional untuk mengelola akun uji. Kode OTP di lingkungan QA hanya simulasi dan tidak membuktikan kepemilikan kontak nyata.',
      'Email yang diisi saat daftar belum terverifikasi. Verifikasi email di pengaturan sebelum memakainya untuk memulihkan akun.',
      'Pencarian katalog tidak mengirim teks ke penyedia tempat. RideOn memakai titik yang Anda pilih untuk alamat atau rute. Penyedia peta eksternal dan panggilan suara belum aktif di QA.',
      'Server mencatat versi syarat dan kebijakan privasi yang Anda setujui. Hubungi pengelola QA untuk menghapus data uji.',
    ],
  };
}
