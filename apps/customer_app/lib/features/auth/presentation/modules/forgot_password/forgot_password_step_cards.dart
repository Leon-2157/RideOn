import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../../core/constants/app_colors.dart';

class ForgotRequestOtpCard extends StatelessWidget {
  final TextEditingController identifierController;
  final bool isEmail;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback onSendOtp;
  final VoidCallback onBackToLogin;

  const ForgotRequestOtpCard({
    super.key,
    required this.identifierController,
    required this.isEmail,
    required this.isLoading,
    required this.errorMessage,
    required this.onSendOtp,
    required this.onBackToLogin,
  });

  @override
  Widget build(BuildContext context) {
    return _ForgotGlassCardWrapper(
      children: [
        const _ForgotCircleIcon(Icons.key_rounded),
        const SizedBox(height: 16),
        Text(
          'Lupa Kata Sandi?',
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Masukkan nomor WhatsApp atau alamat email yang terdaftar di akun RideOn Anda.',
          textAlign: TextAlign.center,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            color: AppColors.dark.withValues(alpha: 0.8),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        if (errorMessage != null) ...[
          _ForgotErrorBanner(message: errorMessage!),
          const SizedBox(height: 14),
        ],
        _ForgotInputField(
          controller: identifierController,
          hintText: 'No. WhatsApp / Email',
          prefixIcon: isEmail ? Icons.email_outlined : Icons.person_rounded,
          keyName: 'input_forgot_identifier',
          keyboardType: isEmail
              ? TextInputType.emailAddress
              : TextInputType.text,
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 44,
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const Key('btn_kirim_kode_otp'),
            onPressed: isLoading ? null : onSendOtp,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dark,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.dark.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            icon: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Icon(
                    isEmail ? Icons.mail_outline_rounded : Icons.send_rounded,
                    size: 16,
                  ),
            label: Text(
              isLoading
                  ? 'MEMPROSES...'
                  : (isEmail ? 'KIRIM KODE OTP KE EMAIL' : 'KIRIM KODE OTP'),
              style: GoogleFonts.roboto(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        _ForgotBackToLoginLink(onTap: onBackToLogin),
      ],
    );
  }
}

class ForgotVerifyOtpCard extends StatelessWidget {
  final String target;
  final bool isEmail;
  final bool hasOtpError;
  final String? errorMessage;
  final List<TextEditingController> otpControllers;
  final List<FocusNode> otpFocusNodes;
  final int resendCountdown;
  final bool isLoading;
  final VoidCallback onVerifyOtp;
  final VoidCallback onResendOtp;
  final VoidCallback onChangeContact;

  const ForgotVerifyOtpCard({
    super.key,
    required this.target,
    required this.isEmail,
    required this.hasOtpError,
    required this.errorMessage,
    required this.otpControllers,
    required this.otpFocusNodes,
    required this.resendCountdown,
    required this.isLoading,
    required this.onVerifyOtp,
    required this.onResendOtp,
    required this.onChangeContact,
  });

  @override
  Widget build(BuildContext context) {
    return _ForgotGlassCardWrapper(
      children: [
        const _ForgotCircleIcon(Icons.mark_chat_unread_rounded),
        const SizedBox(height: 16),
        Text(
          isEmail ? 'Verifikasi Email' : 'Verifikasi WhatsApp',
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Masukkan 6 digit kode verifikasi untuk $target.',
          textAlign: TextAlign.center,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            color: AppColors.dark.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 16),
        if (hasOtpError || errorMessage != null) ...[
          _ForgotErrorBanner(message: errorMessage ?? 'Kode OTP tidak valid.'),
          const SizedBox(height: 14),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: const Alignment(-0.94, -0.69),
              end: const Alignment(0.94, 0.78),
              stops: const [0.45, 1.0],
              colors: [
                AppColors.primary.withValues(alpha: 0.20),
                Colors.white.withValues(alpha: 0.20),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(6, (i) {
              return SizedBox(
                width: 38,
                height: 42,
                child: KeyboardListener(
                  focusNode: FocusNode(),
                  onKeyEvent: (event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.backspace &&
                        otpControllers[i].text.isEmpty &&
                        i > 0) {
                      otpFocusNodes[i - 1].requestFocus();
                    }
                  },
                  child: TextField(
                    key: Key('otp_box_$i'),
                    controller: otpControllers[i],
                    focusNode: otpFocusNodes[i],
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 1,
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dark,
                    ),
                    decoration: const InputDecoration(
                      counterText: '',
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                    onChanged: (val) {
                      if (val.isNotEmpty && i < 5) {
                        otpFocusNodes[i + 1].requestFocus();
                      } else if (val.isEmpty && i > 0) {
                        otpFocusNodes[i - 1].requestFocus();
                      }
                      if (otpControllers.every((c) => c.text.isNotEmpty)) {
                        onVerifyOtp();
                      }
                    },
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        if (resendCountdown > 0)
          Text(
            'Kirim ulang dalam 0:${resendCountdown.toString().padLeft(2, '0')}',
            textAlign: TextAlign.center,
            style: GoogleFonts.roboto(
              fontSize: 11,
              color: AppColors.dark.withValues(alpha: 0.75),
              height: 1.4,
            ),
          )
        else
          TextButton(
            key: const Key('btn_kirim_ulang_kode_pemulihan'),
            onPressed: isLoading ? null : onResendOtp,
            child: Text(
              isEmail ? 'KIRIM ULANG KE EMAIL' : 'KIRIM ULANG KE WHATSAPP',
              style: GoogleFonts.roboto(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF6B48FC),
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        const SizedBox(height: 18),
        SizedBox(
          height: 44,
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const Key('btn_verifikasi_otp'),
            onPressed: isLoading ? null : onVerifyOtp,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dark,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.dark.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            icon: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.send_rounded, size: 16),
            label: Text(
              isLoading ? 'MEMVERIFIKASI...' : 'KONFIRMASI',
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        TextButton(
          key: const Key('btn_ganti_kontak_pemulihan'),
          onPressed: isLoading ? null : onChangeContact,
          child: const Text('Ganti email atau nomor WhatsApp'),
        ),
      ],
    );
  }
}

class ForgotResetPasswordCard extends StatelessWidget {
  final TextEditingController newPasswordController;
  final TextEditingController confirmPasswordController;
  final bool obscureNewPassword;
  final bool obscureConfirmPassword;
  final bool hasPasswordError;
  final String? errorMessage;
  final bool isLoading;
  final VoidCallback onToggleNewPassword;
  final VoidCallback onToggleConfirmPassword;
  final VoidCallback onSaveNewPassword;
  final VoidCallback onBackToLogin;

  const ForgotResetPasswordCard({
    super.key,
    required this.newPasswordController,
    required this.confirmPasswordController,
    required this.obscureNewPassword,
    required this.obscureConfirmPassword,
    required this.hasPasswordError,
    required this.errorMessage,
    required this.isLoading,
    required this.onToggleNewPassword,
    required this.onToggleConfirmPassword,
    required this.onSaveNewPassword,
    required this.onBackToLogin,
  });

  @override
  Widget build(BuildContext context) {
    return _ForgotGlassCardWrapper(
      children: [
        const _ForgotCircleIcon(Icons.shield_outlined),
        const SizedBox(height: 16),
        Text(
          'Buat Kata Sandi Baru',
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Pastikan sandi baru Anda kuat dan mudah diingat',
          textAlign: TextAlign.center,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            color: AppColors.dark.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 16),
        if (hasPasswordError || errorMessage != null) ...[
          _ForgotErrorBanner(
            message:
                errorMessage ?? 'Kata sandi minimal 8 karakter dan harus sama.',
          ),
          const SizedBox(height: 14),
        ],
        _ForgotInputField(
          controller: newPasswordController,
          hintText: 'Kata sandi Baru',
          prefixIcon: Icons.lock_rounded,
          obscureText: obscureNewPassword,
          keyName: 'input_new_password',
          suffixIcon: GestureDetector(
            onTap: onToggleNewPassword,
            child: Icon(
              obscureNewPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 17,
              color: AppColors.dark,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _ForgotInputField(
          controller: confirmPasswordController,
          hintText: 'Konfirmasi Kata Sandi Baru',
          prefixIcon: Icons.lock_open_rounded,
          obscureText: obscureConfirmPassword,
          keyName: 'input_confirm_new_password',
          suffixIcon: GestureDetector(
            onTap: onToggleConfirmPassword,
            child: Icon(
              obscureConfirmPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 17,
              color: AppColors.dark,
            ),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 44,
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const Key('btn_simpan_sandi_baru'),
            onPressed: isLoading ? null : onSaveNewPassword,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dark,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.dark.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            icon: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.save_rounded, size: 16),
            label: Text(
              isLoading ? 'MENYIMPAN...' : 'SIMPAN SANDI BARU',
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        _ForgotBackToLoginLink(onTap: onBackToLogin),
      ],
    );
  }
}

class _ForgotGlassCardWrapper extends StatelessWidget {
  final List<Widget> children;

  const _ForgotGlassCardWrapper({required this.children});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20.0),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 15.0, sigmaY: 15.0),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 26.0),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.30),
            borderRadius: BorderRadius.circular(20.0),
            border: Border.all(
              color: const Color(0xFFF1F1FD).withValues(alpha: 0.60),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                offset: const Offset(0, 4),
                blurRadius: 20.0,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _ForgotCircleIcon extends StatelessWidget {
  final IconData icon;

  const _ForgotCircleIcon(this.icon);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: const Color(0xFFE2DCFE),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.8),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(icon, color: AppColors.dark, size: 24),
    );
  }
}

class _ForgotErrorBanner extends StatelessWidget {
  final String message;

  const _ForgotErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE83535), width: 1),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFE83535),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.roboto(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFE83535),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ForgotInputField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final IconData prefixIcon;
  final String? keyName;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputType keyboardType;

  const _ForgotInputField({
    required this.controller,
    required this.hintText,
    required this.prefixIcon,
    this.keyName,
    this.obscureText = false,
    this.suffixIcon,
    this.keyboardType = TextInputType.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14.0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13.0),
        gradient: LinearGradient(
          begin: const Alignment(-0.94, -0.69),
          end: const Alignment(0.94, 0.78),
          stops: const [0.45, 1.0],
          colors: [
            AppColors.primary.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.20),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            offset: const Offset(2, 2),
            blurRadius: 8.0,
          ),
        ],
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Icon(prefixIcon, size: 19, color: AppColors.dark),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: keyName != null ? Key(keyName!) : null,
              controller: controller,
              obscureText: obscureText,
              keyboardType: keyboardType,
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppColors.dark,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                hintText: hintText,
                hintStyle: GoogleFonts.roboto(
                  fontSize: 12,
                  fontWeight: FontWeight.w300,
                  color: AppColors.dark.withValues(alpha: 0.70),
                ),
                border: InputBorder.none,
              ),
            ),
          ),
          ?suffixIcon,
        ],
      ),
    );
  }
}

class _ForgotBackToLoginLink extends StatelessWidget {
  final VoidCallback onTap;

  const _ForgotBackToLoginLink({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('link_kembali_ke_masuk'),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.arrow_back_rounded, size: 14, color: AppColors.dark),
          const SizedBox(width: 4),
          Text(
            'Kembali ke halaman Masuk',
            style: GoogleFonts.roboto(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: AppColors.dark,
            ),
          ),
        ],
      ),
    );
  }
}
