import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../../core/constants/app_colors.dart';

void showForgotEmailSentDialog(BuildContext context, String email) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return _ForgotGlassDialog(
        icon: Icons.mark_email_read_rounded,
        title: 'Tautan Reset Terkirim!',
        message:
            'Kami telah mengirimkan tautan untuk mengatur ulang kata sandi ke:\n$email\n\nSilakan periksa Kotak Masuk (Inbox) atau folder Spam pada Gmail Anda, lalu klik tautan tersebut untuk membuat kata sandi baru.',
        buttonKey: const Key('btn_kembali_setelah_kirim_email'),
        buttonIcon: Icons.arrow_back_rounded,
        buttonLabel: 'KEMBALI KE HALAMAN MASUK',
        onPressed: () {
          Navigator.of(context).pop();
          Navigator.of(context).pop();
        },
      );
    },
  );
}

void showForgotSuccessDialog(BuildContext context) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return _ForgotGlassDialog(
        icon: Icons.check_circle_rounded,
        title: 'Berhasil Diubah!',
        message:
            'Kata sandi akun Anda telah berhasil diperbarui. Silakan masuk menggunakan kata sandi yang baru.',
        buttonKey: const Key('btn_masuk_sekarang_reset_success'),
        buttonIcon: Icons.login_rounded,
        buttonLabel: 'MASUK SEKARANG',
        onPressed: () {
          Navigator.of(context).pop();
          Navigator.of(context).pop();
        },
      );
    },
  );
}

void showForgotEmailFallbackDialog(BuildContext context, String email) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return _ForgotGlassDialog(
        icon: Icons.mark_email_read_rounded,
        title: 'Verifikasi WhatsApp Berhasil!',
        message:
            'Nomor WhatsApp Anda telah diverifikasi. Demi keamanan ganda, tautan reset kata sandi telah dikirimkan ke email terdaftar Anda:\n\n$email\n\nSilakan periksa Kotak Masuk atau folder Spam pada Gmail Anda untuk menyelesaikan penggantian kata sandi.',
        buttonIcon: Icons.arrow_back_rounded,
        buttonLabel: 'KEMBALI KE HALAMAN MASUK',
        onPressed: () {
          Navigator.of(context).pop();
          Navigator.of(context).pop();
        },
      );
    },
  );
}

class _ForgotGlassDialog extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Key? buttonKey;
  final IconData buttonIcon;
  final String buttonLabel;
  final VoidCallback onPressed;

  const _ForgotGlassDialog({
    required this.icon,
    required this.title,
    required this.message,
    this.buttonKey,
    required this.buttonIcon,
    required this.buttonLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFFF1F1FD).withValues(alpha: 0.8),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  offset: const Offset(0, 4),
                  blurRadius: 20,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEDE9FE),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: const Color(0xFF6B48FC),
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dark,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.roboto(
                    fontSize: 12,
                    color: AppColors.dark.withValues(alpha: 0.75),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton.icon(
                    key: buttonKey,
                    onPressed: onPressed,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.dark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    icon: Icon(buttonIcon, size: 16),
                    label: Text(
                      buttonLabel,
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

