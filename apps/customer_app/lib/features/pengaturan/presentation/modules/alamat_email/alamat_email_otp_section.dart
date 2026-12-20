import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class AlamatEmailOtpSection extends StatelessWidget {
  final List<TextEditingController> otpControllers;
  final List<FocusNode> otpFocusNodes;
  final bool hasError;
  final int countdownSeconds;
  final bool isLoading;
  final VoidCallback onOtpDigitChanged;
  final VoidCallback onResendOtp;
  final VoidCallback onConfirmOtp;

  const AlamatEmailOtpSection({
    super.key,
    required this.otpControllers,
    required this.otpFocusNodes,
    required this.hasError,
    required this.countdownSeconds,
    required this.isLoading,
    required this.onOtpDigitChanged,
    required this.onResendOtp,
    required this.onConfirmOtp,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFC7BCFE),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Text(
            'Kode OTP 6 Digit',
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(6, _buildOtpBox),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Belum menerima kode? ',
                style: GoogleFonts.roboto(
                  fontSize: 12,
                  color: const Color(0xFF17152B),
                ),
              ),
              GestureDetector(
                onTap: countdownSeconds == 0 ? onResendOtp : null,
                child: Text(
                  countdownSeconds > 0
                      ? 'Kirim ulang (${countdownSeconds}d)'
                      : 'Kirim Ulang OTP',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: countdownSeconds > 0
                        ? const Color(0xFF6B6680)
                        : const Color(0xFF6B48FC),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: isLoading ? null : onConfirmOtp,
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
                        'VERIFIKASI & SIMPAN EMAIL',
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
        ],
      ),
    );
  }

  Widget _buildOtpBox(int index) {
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
          ),
          child: Center(
            child: TextField(
              key: Key('email_otp_digit_$index'),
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
                onOtpDigitChanged();
                if (value.isNotEmpty) {
                  if (index < 5) {
                    otpFocusNodes[index + 1].requestFocus();
                  } else {
                    otpFocusNodes[index].unfocus();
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

