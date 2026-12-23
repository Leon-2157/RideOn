import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/country_code.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../../../core/services/customer_push_service.dart';
import '../../../main/presentation/pages/main_screen.dart';
import '../../data/auth_service.dart';
import '../../data/wa_gateway_service.dart';
import '../modules/register/register_dialogs.dart';
import '../modules/register/register_form_section.dart';
import '../modules/register/register_otp_section.dart';
import '../modules/register/register_terms_sheet.dart';
import 'login_screen.dart';

export '../../../../core/models/country_code.dart';
export '../../../../core/utils/phone_number_formatter.dart';
export '../modules/register/register_otp_section.dart' show OtpDeliveryMode;

enum RegisterStep {
  form,
  verifyOtp,
}

class RegisterScreen extends StatefulWidget {
  final AuthService? authService;
  final WaGatewayService? waGatewayService;

  const RegisterScreen({
    super.key,
    this.authService,
    this.waGatewayService,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  RegisterStep _currentStep = RegisterStep.form;
  OtpDeliveryMode _otpDeliveryMode = OtpDeliveryMode.whatsapp;

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  CountryCode _selectedCountry = supportedCountries[0];

  final List<TextEditingController> _otpControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocusNodes =
      List.generate(6, (_) => FocusNode());

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isTermsAgreed = false;
  bool _isLoading = false;
  bool _hasError = false;
  String _errorMessage = '';

  bool _hasOtpError = false;
  String _otpErrorMessage = '';
  int _resendCountdown = 60;
  Timer? _countdownTimer;
  String? _verificationId;
  int? _resendToken;

  late final AuthService _authService;
  late final WaGatewayService _waGatewayService;

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _waGatewayService = widget.waGatewayService ?? WaGatewayService();

    _fullNameController.addListener(_onFormFieldChanged);
    _emailController.addListener(_onFormFieldChanged);
    _phoneController.addListener(_onFormFieldChanged);
    _passwordController.addListener(_onFormFieldChanged);
    _confirmPasswordController.addListener(_onFormFieldChanged);
  }

  void _onFormFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _fullNameController.removeListener(_onFormFieldChanged);
    _emailController.removeListener(_onFormFieldChanged);
    _phoneController.removeListener(_onFormFieldChanged);
    _passwordController.removeListener(_onFormFieldChanged);
    _confirmPasswordController.removeListener(_onFormFieldChanged);

    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    for (var c in _otpControllers) {
      c.dispose();
    }
    for (var f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _isNameValid => _fullNameController.text.trim().length >= 3;

  bool get _isEmailValid {
    final text = _emailController.text.trim();
    if (text.isEmpty) return true;
    return RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(text);
  }

  bool get _isPhoneValid =>
      _phoneController.text.replaceAll(' ', '').length >= 9;

  bool get _isPasswordValid => _passwordController.text.length >= 8;

  bool get _isConfirmPasswordValid =>
      _confirmPasswordController.text.isNotEmpty &&
      _confirmPasswordController.text == _passwordController.text;

  bool get _isFormValid =>
      _isNameValid &&
      _isEmailValid &&
      _isPhoneValid &&
      _isPasswordValid &&
      _isConfirmPasswordValid &&
      _isTermsAgreed;

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() {
      _resendCountdown = 60;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCountdown > 0) {
        setState(() {
          _resendCountdown--;
        });
      } else {
        timer.cancel();
      }
    });
  }

  String _formatCountdown() {
    final minutes = (_resendCountdown ~/ 60).toString().padLeft(2, '0');
    final seconds = (_resendCountdown % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _getFormattedFullPhone() {
    String cleanDigits =
        _phoneController.text.replaceAll(RegExp(r'\D'), '');
    return '${_selectedCountry.dialCode}$cleanDigits';
  }

  Future<void> _submitRegistrationForm() async {
    if (!_isFormValid) {
      setState(() {
        _hasError = true;
        if (!_isTermsAgreed) {
          _errorMessage =
              'Anda harus menyetujui Syarat & Ketentuan RideOn untuk mendaftar.';
        } else if (!_isNameValid) {
          _errorMessage = 'Nama lengkap minimal 3 karakter.';
        } else if (!_isPhoneValid) {
          _errorMessage = 'Nomor WhatsApp minimal 9 digit.';
        } else if (!_isPasswordValid) {
          _errorMessage = 'Kata sandi minimal 8 karakter.';
        } else if (!_isConfirmPasswordValid) {
          _errorMessage =
              'Konfirmasi kata sandi tidak cocok. Mohon periksa kembali.';
        } else {
          _errorMessage = 'Mohon periksa kembali data pendaftaran Anda.';
        }
      });
      return;
    }

    final fullPhone = _getFormattedFullPhone();

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final phoneInUse = await _authService.isPhoneRegistered(fullPhone);
      if (phoneInUse) {
        setState(() {
          _isLoading = false;
          _hasError = true;
          _errorMessage =
              'Nomor WhatsApp ini sudah terdaftar. Silakan masuk.';
        });
        return;
      }

      final email = _emailController.text.trim();
      if (email.isNotEmpty) {
        final emailInUse = await _authService.isEmailRegistered(email);
        if (emailInUse) {
          setState(() {
            _isLoading = false;
            _hasError = true;
            _errorMessage =
                'Alamat email ini sudah terdaftar. Silakan gunakan email lain.';
          });
          return;
        }
      }

      await _dispatchOtp(isResend: false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = 'Gagal memproses pendaftaran: ${e.toString()}';
      });
    }
  }

  Future<void> _dispatchOtp({bool isResend = false}) async {
    final fullPhone = _getFormattedFullPhone();

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final waResult = await _waGatewayService.sendOtp(fullPhone);

      if (waResult.success) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _otpDeliveryMode = OtpDeliveryMode.whatsapp;
          _currentStep = RegisterStep.verifyOtp;
          _hasOtpError = false;
        });
        _startCountdown();
        _otpFocusNodes[0].requestFocus();

        if (waResult.simulated && waResult.simulatedCode != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Kode OTP Simulasi: [${waResult.simulatedCode}] (Scan QR di http://localhost:3000/qr untuk WA asli)',
                style: GoogleFonts.roboto(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 8),
            ),
          );
        }
        return;
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      showFallbackSmsDialog();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      showFallbackSmsDialog();
    }
  }

  Future<void> _dispatchSmsOtp() async {
    final fullPhone = _getFormattedFullPhone();

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      await _authService.sendPhoneOtp(
        phoneNumber: fullPhone,
        resendToken: _resendToken,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() {
            _isLoading = false;
            _otpDeliveryMode = OtpDeliveryMode.sms;
            _verificationId = verificationId;
            _resendToken = resendToken;
            _currentStep = RegisterStep.verifyOtp;
            _hasOtpError = false;
          });
          _startCountdown();
          _otpFocusNodes[0].requestFocus();
        },
        onVerificationFailed: (error) {
          if (!mounted) return;
          debugPrint('Firebase PhoneAuth onVerificationFailed: [${error.code}] ${error.message}');
          final friendlyMsg = _getHumanReadablePhoneAuthError(error);
          setState(() {
            _isLoading = false;
            _hasError = true;
            _errorMessage = friendlyMsg;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'SMS Gagal: [$friendlyMsg]',
                style: GoogleFonts.roboto(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: const Color(0xFFE83535),
              duration: const Duration(seconds: 5),
            ),
          );
        },
        onVerificationCompleted: (credential) async {
          if (!mounted) return;
          await _completeRegistration();
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = 'Gagal memproses verifikasi SMS: ${e.toString()}';
      });
    }
  }

  String _getHumanReadablePhoneAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'missing-client-identifier':
      case 'app-not-authorized':
        return 'Perangkat ditolak Firebase (SHA-256 belum terdaftar di Firebase Console). Silakan daftarkan SHA-256 atau gunakan Nomor Pengujian di Console.';
      case 'operation-not-allowed':
        if (error.message?.contains('region') == true) {
          return 'Wilayah SMS belum diizinkan. Buka Firebase Console > Authentication > Settings > SMS Region Policy, lalu tambahkan "Indonesia (+62)".';
        }
        return 'Provider Phone Auth belum aktif atau wilayah SMS dibatasi di Firebase Console.';
      case 'quota-exceeded':
        return 'Batas kuota SMS Firebase harian tercapai. Daftarkan nomor uji coba di Firebase Console untuk pengujian.';
      case 'invalid-phone-number':
        return 'Format nomor telepon tidak valid. Pastikan format internasional benar.';
      case 'unknown':
        if (error.message?.contains('BILLING_NOT_ENABLED') == true) {
          return 'Pengiriman SMS nyata memerlukan Firebase Blaze Plan (Billing). Daftarkan nomor di "Phone numbers for testing" di Firebase Console untuk pengujian gratis tanpa kartu kredit.';
        }
        return error.message ?? 'Terjadi kesalahan sistem internal.';
      default:
        return '[${error.code}] ${error.message ?? 'Verifikasi SMS gagal.'}';
    }
  }

  Future<void> _verifyOtpAndSubmit() async {
    final otpCode = _otpControllers.map((c) => c.text).join();

    if (otpCode.length < 6) {
      setState(() {
        _hasOtpError = true;
        _otpErrorMessage = 'Masukkan 6 digit kode OTP verifikasi.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasOtpError = false;
    });

    try {
      if (_otpDeliveryMode == OtpDeliveryMode.whatsapp) {
        final fullPhone = _getFormattedFullPhone();
        final isValid = await _waGatewayService.verifyOtp(fullPhone, otpCode);
        if (!isValid) {
          if (!mounted) return;
          setState(() {
            _isLoading = false;
            _hasOtpError = true;
            _otpErrorMessage = 'Kode OTP WhatsApp salah atau telah kedaluwarsa.';
          });
          return;
        }
      } else {
        if (_verificationId != null) {
          await _authService.verifyPhoneOtpCode(
            verificationId: _verificationId!,
            smsCode: otpCode,
          );
        }
      }

      await _completeRegistration();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasOtpError = true;
        if (e.code == 'invalid-verification-code') {
          _otpErrorMessage =
              'Kode OTP yang Anda masukkan salah. Periksa kembali.';
        } else if (e.code == 'session-expired') {
          _otpErrorMessage =
              'Kode OTP telah kedaluwarsa. Silakan kirim ulang kode.';
        } else {
          _otpErrorMessage = e.message ?? 'Verifikasi kode gagal.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasOtpError = true;
        _otpErrorMessage = 'Gagal memverifikasi: ${e.toString()}';
      });
    }
  }

  Future<void> _completeRegistration() async {
    final name = _fullNameController.text.trim();
    final email = _emailController.text.trim();
    final fullPhone = _getFormattedFullPhone();
    final password = _passwordController.text;

    try {
      if (widget.authService != null) {
        await _authService.registerCustomerAccount(
          fullName: name,
          email: email.isNotEmpty ? email : null,
          phoneNumber: fullPhone,
          password: password,
        );
      } else {
        await CustomerApiService().registerCustomer(
          name: name,
          email: email.isNotEmpty ? email : null,
          phone: fullPhone,
          password: password,
        );
      }

      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasOtpError = false;
      });

      showRegisterSuccessDialog(
        context,
        onLoginPressed: () {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => LoginScreen(
                initialIdentifier: _getFormattedFullPhone(),
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasOtpError = true;
        _otpErrorMessage = 'Gagal menyimpan profil: ${e.toString()}';
      });
    }
  }

  void showFallbackSmsDialog() {
    showRegisterFallbackSmsDialog(
      context,
      onConfirmSms: _dispatchSmsOtp,
    );
  }

  Future<void> _handleGoogleSignUp() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final credential = await _authService.signInWithGoogle();
      if (!mounted) return;

      final gUser = credential?.user;
      if (gUser != null && (gUser.email ?? '').isNotEmpty) {
        await CustomerApiService().loginWithGoogle(
          email: gUser.email!,
          googleUid: gUser.uid,
          idToken: _authService.lastGoogleIdToken,
          name: gUser.displayName,
          avatarUrl: gUser.photoURL,
        );
        unawaited(CustomerPushService.instance.initAndSync());
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const MainScreen()),
          (route) => false,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _errorMessage = 'Gagal mendaftar dengan Google. Silakan coba lagi.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: AppColors.splashGradient,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 16.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: size.width > 393 ? 373 : size.width - 20,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20.0),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 15.0, sigmaY: 15.0),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 22.0, vertical: 22.0),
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
                      child: _currentStep == RegisterStep.form
                          ? RegisterFormSection(
                              fullNameController: _fullNameController,
                              emailController: _emailController,
                              phoneController: _phoneController,
                              passwordController: _passwordController,
                              confirmPasswordController: _confirmPasswordController,
                              selectedCountry: _selectedCountry,
                              obscurePassword: _obscurePassword,
                              obscureConfirmPassword: _obscureConfirmPassword,
                              isTermsAgreed: _isTermsAgreed,
                              isLoading: _isLoading,
                              hasError: _hasError,
                              errorMessage: _errorMessage,
                              isNameValid: _isNameValid,
                              isEmailValid: _isEmailValid,
                              isPhoneValid: _isPhoneValid,
                              isPasswordValid: _isPasswordValid,
                              isConfirmPasswordValid: _isConfirmPasswordValid,
                              isFormValid: _isFormValid,
                              onToggleObscurePassword: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              onToggleObscureConfirmPassword: () => setState(
                                () => _obscureConfirmPassword = !_obscureConfirmPassword,
                              ),
                              onTermsChanged: (val) => setState(
                                () => _isTermsAgreed = val ?? false,
                              ),
                              onShowTerms: () => showRegisterTermsSheet(
                                context,
                                onAgree: () => setState(() => _isTermsAgreed = true),
                              ),
                              onShowCountryPicker: () => showRegisterCountryPicker(
                                context,
                                selectedCountry: _selectedCountry,
                                onSelected: (item) =>
                                    setState(() => _selectedCountry = item),
                              ),
                              onSubmit: _submitRegistrationForm,
                              onGoogleSignUp: _handleGoogleSignUp,
                              onBackToLogin: () => Navigator.of(context).pop(),
                            )
                          : RegisterOtpVerificationSection(
                              otpDeliveryMode: _otpDeliveryMode,
                              fullPhone: _getFormattedFullPhone(),
                              hasOtpError: _hasOtpError,
                              otpErrorMessage: _otpErrorMessage,
                              otpControllers: _otpControllers,
                              otpFocusNodes: _otpFocusNodes,
                              resendCountdown: _resendCountdown,
                              formattedCountdown: _formatCountdown(),
                              isLoading: _isLoading,
                              onResendOtp: () => _dispatchOtp(isResend: true),
                              onShowFallbackSms: showFallbackSmsDialog,
                              onVerifyOtp: _verifyOtpAndSubmit,
                              onBackToForm: () => setState(() {
                                _currentStep = RegisterStep.form;
                                _hasOtpError = false;
                              }),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
