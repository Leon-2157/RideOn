import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class NomorWaOtpSection extends StatelessWidget {
  final String targetNormalizedPhone;
  final List<TextEditingController> otpControllers;
  final List<FocusNode> otpFocusNodes;
  final bool hasError;
  final int countdownSeconds;
  final bool isLoading;
  final VoidCallback onResendOtp;
  final VoidCallback onVerifyAndSave;
  final VoidCallback onBackToForm;

  const NomorWaOtpSection({
    super.key,
    required this.targetNormalizedPhone,
    required this.otpControllers,
    required this.otpFocusNodes,
    required this.hasError,
    required this.countdownSeconds,
    required this.isLoading,
    required this.onResendOtp,
    required this.onVerifyAndSave,
    required this.onBackToForm,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFC7BCFE),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Text(
            'Verifikasi Kode OTP WhatsApp',
            style: GoogleFonts.roboto(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Kode verifikasi telah dikirim ke $targetNormalizedPhone',
            textAlign: TextAlign.center,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              color: const Color(0xFF17152B).withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(6, _buildOtpDigitBox),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                countdownSeconds > 0
                    ? 'Kirim ulang kode dalam 00:${countdownSeconds.toString().padLeft(2, '0')}'
                    : 'Belum menerima kode?',
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  color: const Color(0xFF17152B),
                ),
              ),
              if (countdownSeconds == 0) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: isLoading ? null : onResendOtp,
                  child: Text(
                    'Kirim Ulang',
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1B1832),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          GestureDetector(
            onTap: isLoading ? null : onVerifyAndSave,
            child: Container(
              height: 44,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF1B1832),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'VERIFIKASI & SIMPAN NOMOR',
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: onBackToForm,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Ganti Nomor atau Masukkan Ulang Sandi',
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B).withValues(alpha: 0.8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpDigitBox(int index) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasError
                  ? Colors.red
                  : otpControllers[index].text.isNotEmpty
                      ? const Color(0xFF6B48FC)
                      : Colors.white,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: TextField(
              controller: otpControllers[index],
              focusNode: otpFocusNodes[index],
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              maxLength: 1,
              style: GoogleFonts.roboto(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                counterText: '',
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (value) {
                if (value.isNotEmpty) {
                  if (index < 5) {
                    otpFocusNodes[index + 1].requestFocus();
                  } else {
                    otpFocusNodes[index].unfocus();
                    onVerifyAndSave();
                  }
                } else if (value.isEmpty && index > 0) {
                  otpFocusNodes[index - 1].requestFocus();
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

