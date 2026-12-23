import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/services/customer_policy.dart';
import '../../data/otp_delivery.dart';
import 'auth_navigation.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/country_code.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../data/auth_service.dart';
import '../modules/register/register_dialogs.dart';
import '../modules/register/register_form_section.dart';
import '../modules/register/register_otp_section.dart';
import '../modules/register/register_terms_sheet.dart';

export '../../../../core/models/country_code.dart';
export '../../../../core/utils/phone_number_formatter.dart';

enum RegisterStep { form, verifyOtp }

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  RegisterStep _currentStep = RegisterStep.form;

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  CountryCode _selectedCountry = supportedCountries[0];

  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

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
  late OtpDelivery _delivery;
  final _generation = CustomerApiService().sessionGeneration;
  final _authService = AuthService();

  @override
  void initState() {
    super.initState();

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
    return isValidCustomerEmail(text);
  }

  bool get _isPhoneValid => isValidCustomerPhone(_getFormattedFullPhone());
  bool get _isPasswordValid => _passwordController.text.length >= 8;

  bool get _isConfirmPasswordValid =>
      _confirmPasswordController.text.isNotEmpty &&
      _confirmPasswordController.text == _passwordController.text;

  bool get _isFormValid =>
      CustomerPolicy.available &&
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
    String cleanDigits = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    return '${_selectedCountry.dialCode}$cleanDigits';
  }

  Future<void> _dispatchOtp({bool isResend = false}) async {
    if (_isLoading || !_isFormValid || (isResend && _resendCountdown > 0)) {
      return;
    }
    FocusScope.of(context).unfocus();
    if (!isResend) {
      _delivery = OtpDelivery(_getFormattedFullPhone(), 'WHATSAPP', 'REGISTER');
    }
    setState(() {
      _isLoading = true;
      _hasError = false;
      _hasOtpError = false;
    });
    try {
      if (CustomerApiService().sessionGeneration != _generation) {
        throw StateError('Sesi telah berubah.');
      }
      final simulation = await _delivery.send();
      if (!mounted) return;
      for (final c in _otpControllers) {
        c.clear();
      }
      setState(() => _currentStep = RegisterStep.verifyOtp);
      _startCountdown();
      _otpFocusNodes.first.requestFocus();
      if (simulation != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('OTP simulasi QA: $simulation')));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = !isResend;
          _hasOtpError = isResend;
          _errorMessage = _otpErrorMessage =
              e is CustomerApiException && e.statusCode == 409
              ? 'Nomor atau email sudah terdaftar. Silakan masuk.'
              : 'Kode OTP tidak dapat dikirim. Coba lagi nanti.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyOtpAndSubmit() async {
    if (_isLoading ||
        !_isFormValid ||
        _currentStep != RegisterStep.verifyOtp ||
        _delivery.target != _getFormattedFullPhone()) {
      return;
    }
    final code = _otpControllers.map((c) => c.text).join();
    setState(() {
      _isLoading = true;
      _hasOtpError = false;
    });
    final api = CustomerApiService();
    final name = _fullNameController.text.trim();
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    var verified = false;
    try {
      if (api.sessionGeneration != _generation) {
        throw StateError('Sesi telah berubah.');
      }
      verified = code.length == 6 && await _delivery.verify(code);
      if (!mounted) return;
      if (!verified || api.sessionGeneration != _generation) {
        throw const FormatException();
      }
      final session = await api.registerCustomer(
        name: name,
        phone: _delivery.target,
        email: email.isEmpty ? null : email,
        password: password,
        termsVersion: CustomerPolicy.version,
        privacyVersion: CustomerPolicy.version,
      );
      await _authService.requireSession(
        session,
        registeredPhone: _delivery.target,
      );
      if (mounted) openCustomerHome(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasOtpError = true;
          _otpErrorMessage = !verified
              ? 'Kode OTP tidak valid atau kedaluwarsa. Coba lagi.'
              : e is CustomerApiException && e.statusCode == 409
              ? 'Nomor atau email sudah terdaftar. Silakan masuk.'
              : 'Pendaftaran belum dapat dikonfirmasi. Periksa akun sebelum meminta kode baru.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleGoogleSignUp() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      if (await _authService.signInWithGoogle() && mounted) {
        openCustomerHome(context);
      }
    } catch (_) {
      if (mounted) showGoogleFailure(context);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(gradient: AppColors.splashGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 10.0,
                vertical: 16.0,
              ),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22.0,
                        vertical: 22.0,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.30),
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(
                          color: const Color(0xFFF1F1FD)
                              .withValues(alpha: 0.60),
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
                      child: AbsorbPointer(
                        absorbing: _isLoading,
                        child: _currentStep == RegisterStep.form
                            ? RegisterFormSection(
                                fullNameController: _fullNameController,
                                emailController: _emailController,
                                phoneController: _phoneController,
                                passwordController: _passwordController,
                                confirmPasswordController:
                                    _confirmPasswordController,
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
                                  () => _obscureConfirmPassword =
                                      !_obscureConfirmPassword,
                                ),
                                onTermsChanged: (val) => setState(
                                  () => _isTermsAgreed = val ?? false,
                                ),
                                onShowTerms: () => showRegisterTermsSheet(
                                  context,
                                  onAgree: () =>
                                      setState(() => _isTermsAgreed = true),
                                ),
                                onShowCountryPicker: () =>
                                    showRegisterCountryPicker(
                                      context,
                                      selectedCountry: _selectedCountry,
                                      onSelected: (item) => setState(
                                        () => _selectedCountry = item,
                                      ),
                                    ),
                                onSubmit: _dispatchOtp,
                                onGoogleSignUp: _handleGoogleSignUp,
                                onBackToLogin: () =>
                                    Navigator.of(context).pop(),
                              )
                            : RegisterOtpVerificationSection(
                                fullPhone: _getFormattedFullPhone(),
                                hasOtpError: _hasOtpError,
                                otpErrorMessage: _otpErrorMessage,
                                otpControllers: _otpControllers,
                                otpFocusNodes: _otpFocusNodes,
                                resendCountdown: _resendCountdown,
                                formattedCountdown: _formatCountdown(),
                                isLoading: _isLoading,
                                onResendOtp: () => _dispatchOtp(isResend: true),

                                onVerifyOtp: _verifyOtpAndSubmit,
                                onBackToForm: () => setState(() {
                                  _countdownTimer?.cancel();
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
      ),
    );
  }
}
