import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/pengaturan/presentation/pages/keamanan_akun_screen.dart';
import 'package:rideon/features/pengaturan/presentation/pages/nomor_wa_screen.dart';

/// Blocks live order creation when the signed-in user has not yet verified
/// a WhatsApp number or created an account password (e.g. fresh Google sign-in).
Future<bool> ensureAccountReadyForOrder(BuildContext context) async {
  if (CustomerApiService.enableLocalFallback) return true;
  final api = CustomerApiService();
  if (!api.hasSession) {
    try {
      await api.restoreSession();
    } catch (_) {}
  }
  if (!api.hasSession) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masuk sebelum membuat pesanan.')),
      );
    }
    return false;
  }

  String phone = (api.cachedUserPhone ?? '').trim();
  bool hasPassword = api.cachedHasPassword;

  if (phone.isEmpty || !api.cachedPhoneVerified || !hasPassword) {
    try {
      final me = await api.getMe();
      phone = me.phone.trim();
      hasPassword = me.hasPassword;
    } catch (_) {
      // Keep cached values if offline
    }
  }

  final missingPhone = phone.isEmpty || !api.cachedPhoneVerified;
  final missingPassword = !hasPassword;
  if (!missingPhone && !missingPassword) return true;
  if (!context.mounted) return false;

  final missingItems = <String>[
    if (missingPhone) 'Nomor WhatsApp terverifikasi',
    if (missingPassword) 'Kata Sandi Keamanan Akun',
  ];

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF3EFFF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.verified_user_rounded,
              color: Color(0xFF6B48FC),
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Lengkapi Data Akun',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'Sebelum membuat pesanan, harap lengkapi ${missingItems.join(' dan ')} terlebih dahulu agar driver dapat menghubungi Anda dan akun tetap aman.',
        style: GoogleFonts.roboto(
          fontSize: 13.5,
          height: 1.45,
          color: const Color(0xFF4A4763),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx),
          child: Text(
            'Nanti',
            style: GoogleFonts.poppins(
              color: const Color(0xFF6B6880),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (missingPhone)
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NomorWaScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6B48FC),
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Atur Nomor WA',
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const KeamananAkunScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6B48FC),
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Buat Kata Sandi',
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    ),
  );
  return false;
}
