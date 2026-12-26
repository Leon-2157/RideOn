import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../data/auth_service.dart';
import '../../data/wa_gateway_service.dart';
import '../modules/forgot_password/forgot_password_dialogs.dart';
import '../modules/forgot_password/forgot_password_step_cards.dart';

enum ForgotPasswordStep {
  requestOtp,
  verifyOtp,
  resetPassword,
}

class ForgotPasswordScreen extends StatefulWidget {
  final AuthService? authService;
  final WaGatewayService? waGatewayService;

  const ForgotPasswordScreen({
    super.key,
    this.authService,
    this.waGatewayService,
  });

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  ForgotPasswordStep _currentStep = ForgotPasswordStep.requestOtp;

  late final AuthService _authService;
  late final WaGatewayService _waGatewayService;

  final TextEditingController _identifierController = TextEditingController();
  final List<TextEditingController> _otpControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocusNodes =
      List.generate(6, (_) => FocusNode());
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  bool _hasOtpError = false;
  bool _hasPasswordError = false;
  String? _errorMessage;

  String _normalizedPhone = '';
  String _resetChannel = 'WHATSAPP';
  String _verifiedEmailOtp = '';
  String? _matchedUserEmail;
  int _resendCountdown = 60;
  Timer? _countdownTimer;

  bool get _isEmailInput => _identifierController.text.trim().contains('@');

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _waGatewayService = widget.waGatewayService ?? WaGatewayService();
    _identifierController.addListener(_onIdentifierChanged);
  }

  void _onIdentifierChanged() {
    if (mounted) {
      setState(() {
        _errorMessage = null;
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _identifierController.removeListener(_onIdentifierChanged);
    _identifierController.dispose();
    for (var c in _otpControllers) {
      c.dispose();
    }
    for (var f in _otpFocusNodes) {
      f.dispose();
    }
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _resendCountdown = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCountdown > 0) {
        setState(() => _resendCountdown--);
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _sendOtp({bool isResend = false}) async {
    final text = _identifierController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _errorMessage = 'Masukkan no. WhatsApp atau alamat email.';
      });
      return;
    }

    final isEmail = text.contains('@');

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _hasOtpError = false;
    });

    if (isEmail) {
      final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
      if (!emailRegex.hasMatch(text)) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Format alamat email tidak valid.';
        });
        return;
      }

      final emailLower = text.toLowerCase();
      try {
        await CustomerApiService().sendOtp(
          target: emailLower,
          channel: 'EMAIL',
          purpose: 'reset_password',
        );
        if (!mounted) return;
        for (var c in _otpControllers) {
          c.clear();
        }
        setState(() {
          _isLoading = false;
          _resetChannel = 'EMAIL';
          _normalizedPhone = emailLower;
          _currentStep = ForgotPasswordStep.verifyOtp;
          _hasOtpError = false;
          _errorMessage = null;
        });
        _startCountdown();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'Gagal mengirim OTP ke email: $e';
        });
      }
    } else {
      final normalized = _authService.normalizePhoneNumber(text);
      if (normalized.length < 10) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Nomor WhatsApp tidak valid (minimal 10 digit).';
        });
        return;
      }

      try {
        final waResult = await _waGatewayService.sendOtp(
          normalized,
          purpose: 'reset_password',
        );

        if (!mounted) return;
        if (!waResult.success) {
          setState(() {
            _isLoading = false;
            _errorMessage =
                waResult.error ?? 'Gagal mengirimkan kode OTP ke WhatsApp.';
          });
          return;
        }

        for (var c in _otpControllers) {
          c.clear();
        }

        setState(() {
          _isLoading = false;
          _resetChannel = 'WHATSAPP';
          _normalizedPhone = normalized;
          _currentStep = ForgotPasswordStep.verifyOtp;
          _hasOtpError = false;
          _errorMessage = null;
        });

        _startCountdown();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'Terjadi kesalahan: $e';
        });
      }
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpControllers.map((c) => c.text.trim()).join();
    if (otp.length < 6) {
      setState(() {
        _hasOtpError = true;
        _errorMessage = 'Masukkan 6 digit kode OTP WhatsApp secara lengkap.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasOtpError = false;
      _errorMessage = null;
    });

    try {
      final isValid = _resetChannel == 'EMAIL'
          ? await CustomerApiService().verifyOtp(
              target: _normalizedPhone,
              channel: 'EMAIL',
              code: otp,
            )
          : await _waGatewayService.verifyOtp(_normalizedPhone, otp);
      if (!mounted) return;

      if (!isValid) {
        setState(() {
          _isLoading = false;
          _hasOtpError = true;
          _errorMessage = _resetChannel == 'EMAIL'
              ? 'Kode OTP Email tidak valid atau telah kedaluwarsa.'
              : 'Kode OTP WhatsApp tidak valid atau telah kedaluwarsa.';
        });
        return;
      }
      if (_resetChannel == 'EMAIL') {
        _verifiedEmailOtp = otp;
      }

      setState(() {
        _isLoading = false;
        _hasOtpError = false;
        _errorMessage = null;
        _currentStep = ForgotPasswordStep.resetPassword;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasOtpError = true;
        _errorMessage = 'Gagal memverifikasi OTP: $e';
      });
    }
  }

  Future<void> _saveNewPassword() async {
    final p1 = _newPasswordController.text;
    final p2 = _confirmPasswordController.text;

    if (p1.length < 6) {
      setState(() {
        _hasPasswordError = true;
        _errorMessage = 'Kata sandi minimal 6 karakter.';
      });
      return;
    }

    if (p1 != p2) {
      setState(() {
        _hasPasswordError = true;
        _errorMessage = 'Konfirmasi kata sandi baru tidak cocok.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasPasswordError = false;
      _errorMessage = null;
    });

    try {
      if (_resetChannel == 'EMAIL') {
        final ok = await CustomerApiService().resetPassword(
          target: _normalizedPhone,
          channel: 'EMAIL',
          code: _verifiedEmailOtp,
          newPassword: p1,
          role: 'CUSTOMER',
        );
        if (!mounted) return;
        if (ok) {
          setState(() => _isLoading = false);
          showForgotSuccessDialog(context);
          return;
        }
        setState(() {
          _isLoading = false;
          _hasPasswordError = true;
          _errorMessage = 'Gagal memperbarui kata sandi.';
        });
        return;
      }

      final result = await _waGatewayService.resetPassword(
        phoneNumber: _normalizedPhone,
        newPassword: p1,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        setState(() => _isLoading = false);
        showForgotSuccessDialog(context);
        return;
      }

      if (_matchedUserEmail != null &&
          _matchedUserEmail!.isNotEmpty &&
          !_matchedUserEmail!.endsWith('@rideon.id')) {
        await _authService.auth
            .sendPasswordResetEmail(email: _matchedUserEmail!);
        if (!mounted) return;
        setState(() => _isLoading = false);
        showForgotEmailFallbackDialog(context, _matchedUserEmail!);
        return;
      }

      setState(() {
        _isLoading = false;
        _hasPasswordError = true;
        _errorMessage = result['error'] ?? 'Gagal memperbarui kata sandi.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasPasswordError = true;
        _errorMessage = 'Terjadi kesalahan: $e';
      });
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
                child: _buildCurrentStepCard(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepCard() {
    switch (_currentStep) {
      case ForgotPasswordStep.requestOtp:
        return ForgotRequestOtpCard(
          identifierController: _identifierController,
          isEmail: _isEmailInput,
          isLoading: _isLoading,
          errorMessage: _errorMessage,
          onSendOtp: () => _sendOtp(),
          onBackToLogin: () => Navigator.of(context).pop(),
        );
      case ForgotPasswordStep.verifyOtp:
        return ForgotVerifyOtpCard(
          normalizedPhone: _normalizedPhone,
          hasOtpError: _hasOtpError,
          errorMessage: _errorMessage,
          otpControllers: _otpControllers,
          otpFocusNodes: _otpFocusNodes,
          resendCountdown: _resendCountdown,
          isLoading: _isLoading,
          onVerifyOtp: _verifyOtp,
          onResendOtp: () => _sendOtp(isResend: true),
          onBackToLogin: () => Navigator.of(context).pop(),
        );
      case ForgotPasswordStep.resetPassword:
        return ForgotResetPasswordCard(
          newPasswordController: _newPasswordController,
          confirmPasswordController: _confirmPasswordController,
          obscureNewPassword: _obscureNewPassword,
          obscureConfirmPassword: _obscureConfirmPassword,
          hasPasswordError: _hasPasswordError,
          errorMessage: _errorMessage,
          isLoading: _isLoading,
          onToggleNewPassword: () => setState(
            () => _obscureNewPassword = !_obscureNewPassword,
          ),
          onToggleConfirmPassword: () => setState(
            () => _obscureConfirmPassword = !_obscureConfirmPassword,
          ),
          onSaveNewPassword: _saveNewPassword,
          onBackToLogin: () => Navigator.of(context).pop(),
        );
    }
  }
}
