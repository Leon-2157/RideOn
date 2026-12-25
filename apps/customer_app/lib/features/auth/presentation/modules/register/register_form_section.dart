import '../../../../../core/services/customer_environment.dart';
import '../../../../../core/services/customer_policy.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../../core/constants/app_assets.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/models/country_code.dart';
import '../../../../../core/utils/phone_number_formatter.dart';

class RegisterFormSection extends StatelessWidget {
  final TextEditingController fullNameController;
  final TextEditingController emailController;
  final TextEditingController phoneController;
  final TextEditingController passwordController;
  final TextEditingController confirmPasswordController;
  final CountryCode selectedCountry;
  final bool obscurePassword;
  final bool obscureConfirmPassword;
  final bool isTermsAgreed;
  final bool isLoading;
  final bool hasError;
  final String errorMessage;
  final bool isNameValid;
  final bool isEmailValid;
  final bool isPhoneValid;
  final bool isPasswordValid;
  final bool isConfirmPasswordValid;
  final bool isFormValid;
  final VoidCallback onToggleObscurePassword;
  final VoidCallback onToggleObscureConfirmPassword;
  final ValueChanged<bool?> onTermsChanged;
  final VoidCallback onShowTerms;
  final VoidCallback onShowCountryPicker;
  final VoidCallback onSubmit;
  final VoidCallback onGoogleSignUp;
  final VoidCallback onBackToLogin;

  const RegisterFormSection({
    super.key,
    required this.fullNameController,
    required this.emailController,
    required this.phoneController,
    required this.passwordController,
    required this.confirmPasswordController,
    required this.selectedCountry,
    required this.obscurePassword,
    required this.obscureConfirmPassword,
    required this.isTermsAgreed,
    required this.isLoading,
    required this.hasError,
    required this.errorMessage,
    required this.isNameValid,
    required this.isEmailValid,
    required this.isPhoneValid,
    required this.isPasswordValid,
    required this.isConfirmPasswordValid,
    required this.isFormValid,
    required this.onToggleObscurePassword,
    required this.onToggleObscureConfirmPassword,
    required this.onTermsChanged,
    required this.onShowTerms,
    required this.onShowCountryPicker,
    required this.onSubmit,
    required this.onGoogleSignUp,
    required this.onBackToLogin,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Daftar Akun',
          style: GoogleFonts.poppins(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Lengkapi data diri Anda untuk memulai',
          style: GoogleFonts.roboto(
            fontSize: 11,
            fontWeight: FontWeight.w400,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 14),

        if (hasError) ...[
          Container(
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
                    errorMessage,
                    style: GoogleFonts.roboto(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFE83535),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (CustomerEnvironment.firebase) ...[
          _buildGoogleButton(),
          const SizedBox(height: 10),
          _buildOrDivider(),
          const SizedBox(height: 10),
        ],

        _buildInputField(
          controller: fullNameController,
          hintText: 'Nama Lengkap *',
          prefixIcon: Icons.person_rounded,
          isValid: isNameValid,
          keyName: 'input_register_name',
        ),
        const SizedBox(height: 12),

        _buildInputField(
          controller: emailController,
          hintText: 'Alamat Email (Opsional)',
          prefixIcon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.emailAddress,
          isValid: isEmailValid,
          keyName: 'input_register_email',
        ),
        if (emailController.text.trim().isNotEmpty && isEmailValid)
          const Text(
            'Email belum terverifikasi. Verifikasi di pengaturan setelah daftar.',
            style: TextStyle(fontSize: 11),
          ),
        const SizedBox(height: 12),

        _buildPhoneFieldWithCountryPicker(),
        const SizedBox(height: 12),

        _buildInputField(
          controller: passwordController,
          hintText: 'Kata sandi (Min. 8 karakter) *',
          prefixIcon: Icons.lock_rounded,
          obscureText: obscurePassword,
          isValid: isPasswordValid,
          keyName: 'input_register_password',
          suffixIcon: GestureDetector(
            onTap: onToggleObscurePassword,
            child: Icon(
              obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 17,
              color: AppColors.dark,
            ),
          ),
        ),
        const SizedBox(height: 12),

        _buildInputField(
          controller: confirmPasswordController,
          hintText: 'Ulangi Kata Sandi *',
          prefixIcon: Icons.security_rounded,
          obscureText: obscureConfirmPassword,
          isValid: isConfirmPasswordValid,
          keyName: 'input_register_confirm_password',
          suffixIcon: GestureDetector(
            onTap: onToggleObscureConfirmPassword,
            child: Icon(
              obscureConfirmPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 17,
              color: AppColors.dark,
            ),
          ),
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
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
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  key: const Key('checkbox_terms'),
                  value: isTermsAgreed,
                  activeColor: AppColors.dark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  onChanged: CustomerPolicy.available ? onTermsChanged : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  key: const Key('link_syarat_ketentuan'),
                  onTap: onShowTerms,
                  child: RichText(
                    text: TextSpan(
                      text: 'Saya menyetujui ',
                      style: GoogleFonts.roboto(
                        fontSize: 10.5,
                        color: AppColors.dark,
                      ),
                      children: [
                        TextSpan(
                          text: 'Syarat & Ketentuan dan Kebijakan Privasi',
                          style: GoogleFonts.roboto(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                            color: AppColors.dark,
                          ),
                        ),
                        const TextSpan(text: ' RideOn.'),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!CustomerPolicy.available)
          const Text(
            CustomerPolicy.unavailable,
            style: TextStyle(fontSize: 11),
          ),
        const SizedBox(height: 16),

        SizedBox(
          height: 42,
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('btn_buat_akun'),
            onPressed: isFormValid && !isLoading ? onSubmit : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: isFormValid
                  ? AppColors.dark
                  : const Color(0xFF9E9EAF).withValues(alpha: 0.40),
              foregroundColor: isFormValid
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.60),
              disabledBackgroundColor: const Color(0xFF9E9EAF)
                  .withValues(alpha: 0.40),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.60),
              elevation: isFormValid ? 2 : 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13.0),
              ),
              padding: EdgeInsets.zero,
            ),
            child: isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'BUAT AKUN',
                    style: GoogleFonts.roboto(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 16),

        GestureDetector(
          key: const Key('link_ke_halaman_masuk'),
          onTap: onBackToLogin,
          child: RichText(
            text: TextSpan(
              text: 'Sudah punya akun? ',
              style: GoogleFonts.roboto(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                color: AppColors.dark,
              ),
              children: [
                TextSpan(
                  text: 'Masuk di sini',
                  style: GoogleFonts.roboto(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneFieldWithCountryPicker() {
    Color phoneBorderColor;
    double phoneBorderWidth;

    if (phoneController.text.trim().isEmpty) {
      phoneBorderColor = Colors.white.withValues(alpha: 0.35);
      phoneBorderWidth = 0.8;
    } else if (isPhoneValid) {
      phoneBorderColor = const Color(0xFF00B894);
      phoneBorderWidth = 1.2;
    } else {
      phoneBorderColor = const Color(0xFFE83535);
      phoneBorderWidth = 1.2;
    }

    return Container(
      height: 42,
      padding: const EdgeInsets.only(left: 6.0, right: 14.0),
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
        border: Border.all(color: phoneBorderColor, width: phoneBorderWidth),
      ),
      child: Row(
        children: [
          InkWell(
            key: const Key('btn_country_picker'),
            onTap: onShowCountryPicker,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selectedCountry.flag,
                    style: const TextStyle(fontSize: 18),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    selectedCountry.dialCode,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dark,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: AppColors.dark,
                  ),
                ],
              ),
            ),
          ),
          Container(
            height: 20,
            width: 1,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: AppColors.dark.withValues(alpha: 0.25),
          ),
          Expanded(
            child: TextField(
              key: const Key('input_register_phone'),
              controller: phoneController,
              keyboardType: TextInputType.phone,
              inputFormatters: [PhoneNumberFormatter()],
              style: GoogleFonts.roboto(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: AppColors.dark,
              ),
              decoration: InputDecoration(
                hintText: '812 3456 7890',
                hintStyle: GoogleFonts.roboto(
                  fontSize: 11.0,
                  fontWeight: FontWeight.w400,
                  color: AppColors.dark.withValues(alpha: 0.65),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hintText,
    required IconData prefixIcon,
    required bool isValid,
    String? keyName,
    bool obscureText = false,
    Widget? suffixIcon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    Color borderColor;
    double borderWidth;

    if (controller.text.trim().isEmpty) {
      borderColor = Colors.white.withValues(alpha: 0.35);
      borderWidth = 0.8;
    } else if (isValid) {
      borderColor = const Color(0xFF00B894);
      borderWidth = 1.2;
    } else {
      borderColor = const Color(0xFFE83535);
      borderWidth = 1.2;
    }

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
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Center(
        child: Row(
          children: [
            Icon(prefixIcon, size: 16.0, color: AppColors.dark),
            const SizedBox(width: 10.0),
            Expanded(
              child: TextField(
                key: keyName != null ? Key(keyName) : null,
                controller: controller,
                obscureText: obscureText,
                keyboardType: keyboardType,
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.dark,
                ),
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle: GoogleFonts.roboto(
                    fontSize: 11.0,
                    fontWeight: FontWeight.w400,
                    color: AppColors.dark.withValues(alpha: 0.65),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            ?suffixIcon,
          ],
        ),
      ),
    );
  }

  Widget _buildGoogleButton() {
    return Container(
      height: 42,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            offset: const Offset(0, 3),
            blurRadius: 8.0,
          ),
        ],
      ),
      child: ElevatedButton(
        key: const Key('btn_google_signup'),
        onPressed: isLoading ? null : onGoogleSignUp,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.dark,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13.0),
          ),
          padding: EdgeInsets.zero,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              AppAssets.googleIcon,
              width: 17,
              height: 17,
              errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.g_mobiledata_rounded,
                color: Colors.red,
                size: 20,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Lanjutkan Dengan Google',
              style: GoogleFonts.roboto(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.dark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrDivider() {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 0.7,
            color: AppColors.dark.withValues(alpha: 0.25),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.0),
          child: Text(
            'ATAU',
            style: GoogleFonts.roboto(
              fontSize: 10.0,
              fontWeight: FontWeight.w600,
              color: AppColors.dark.withValues(alpha: 0.65),
              letterSpacing: 0.5,
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 0.7,
            color: AppColors.dark.withValues(alpha: 0.25),
          ),
        ),
      ],
    );
  }
}
