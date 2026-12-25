import 'dart:async';
import 'dart:convert';

import '../../data/otp_delivery.dart';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/customer_api_service.dart';
import '../modules/forgot_password/forgot_password_logic.dart';
import '../modules/forgot_password/forgot_password_dialogs.dart';
import '../modules/forgot_password/forgot_password_step_cards.dart';
import 'login_screen.dart';

enum ForgotPasswordStep { requestOtp, verifyOtp, resetPassword }

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  ForgotPasswordStep _currentStep = ForgotPasswordStep.requestOtp;

  final _logic = ForgotPasswordLogic();
  late OtpDelivery _delivery;

  final TextEditingController _identifierController = TextEditingController();
  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  bool _hasOtpError = false;
  bool _hasPasswordError = false;
  String? _errorMessage;

  int _resendCountdown = 60;
  Timer? _countdownTimer;

  bool get _isEmailInput => _logic.isEmail(_identifierController.text);

  @override
  void initState() {
    super.initState();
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

  void _returnToRequest({String? message}) {
    _countdownTimer?.cancel();
    for (final controller in _otpControllers) {
      controller.clear();
    }
    _newPasswordController.clear();
    _confirmPasswordController.clear();
    setState(() {
      _currentStep = ForgotPasswordStep.requestOtp;
      _isLoading = false;
      _hasOtpError = false;
      _hasPasswordError = false;
      _obscureNewPassword = true;
      _obscureConfirmPassword = true;
      _errorMessage = message;
    });
  }

  Future<void> _sendOtp({bool isResend = false}) async {
    if (_isLoading || (isResend && _resendCountdown > 0)) return;
    if (!isResend) {
      final delivery = _logic.deliveryFor(_identifierController.text);
      if (delivery == null) {
        setState(
          () =>
              _errorMessage = 'Masukkan nomor WhatsApp atau email yang valid.',
        );
        return;
      }
      _delivery = delivery;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _hasOtpError = false;
    });
    try {
      await _logic.sendOtp(_delivery);
      if (!mounted) return;
      for (final c in _otpControllers) {
        c.clear();
      }
      setState(() => _currentStep = ForgotPasswordStep.verifyOtp);
      _startCountdown();
      _otpFocusNodes.first.requestFocus();
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasOtpError = isResend;
          _errorMessage =
              'Kode verifikasi tidak dapat diminta. Coba lagi nanti.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_isLoading || _currentStep != ForgotPasswordStep.verifyOtp) return;
    final code = _otpControllers.map((c) => c.text).join();
    setState(() {
      _isLoading = true;
      _hasOtpError = false;
    });
    try {
      if (code.length != 6 || !await _logic.verifyOtp(_delivery, code)) {
        throw const FormatException();
      }
      if (!mounted) return;
      _countdownTimer?.cancel();
      setState(() {
        _currentStep = ForgotPasswordStep.resetPassword;
        _errorMessage = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasOtpError = true;
          _errorMessage = 'Kode OTP tidak valid atau kedaluwarsa. Coba lagi.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveNewPassword() async {
    if (_isLoading || _currentStep != ForgotPasswordStep.resetPassword) return;
    final p1 = _newPasswordController.text;
    final p2 = _confirmPasswordController.text;

    if (p1.trim().length < 8) {
      setState(() {
        _hasPasswordError = true;
        _errorMessage = 'Kata sandi minimal 8 karakter.';
      });
      return;
    }

    if (utf8.encode(p1).length > 72) {
      setState(() {
        _hasPasswordError = true;
        _errorMessage =
            'Kata sandi terlalu panjang. Gunakan kata sandi yang lebih pendek.';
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
    });
    try {
      await _logic.resetPassword(_delivery, p1);
    } catch (_) {
      if (mounted) {
        // Submitting uses the proof once, even if the response is inconclusive.
        _returnToRequest(
          message: 'Perubahan kata sandi belum dikonfirmasi. Minta kode baru untuk mencoba lagi.',
        );
      }
      return;
    }
    if (!mounted) return;
    _returnToRequest();
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final api = CustomerApiService();
    final generation = api.sessionGeneration;
    await showForgotSuccessDialog(context);
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        api.sessionGeneration != generation) {
      return;
    }
    Navigator.of(context).pushAndRemoveUntil<void>(
      MaterialPageRoute(
        builder: (_) => LoginScreen(initialIdentifier: _delivery.target),
      ),
      (_) => false,
    );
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
                child: AbsorbPointer(
                  absorbing: _isLoading,
                  child: _buildCurrentStepCard(),
                ),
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
          target: _delivery.target,
          isEmail: _delivery.channel == 'EMAIL',
          hasOtpError: _hasOtpError,
          errorMessage: _errorMessage,
          otpControllers: _otpControllers,
          otpFocusNodes: _otpFocusNodes,
          resendCountdown: _resendCountdown,
          isLoading: _isLoading,
          onVerifyOtp: _verifyOtp,
          onResendOtp: () => _sendOtp(isResend: true),
          onChangeContact: _returnToRequest,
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
          onToggleNewPassword: () =>
              setState(() => _obscureNewPassword = !_obscureNewPassword),
          onToggleConfirmPassword: () => setState(
            () => _obscureConfirmPassword = !_obscureConfirmPassword,
          ),
          onSaveNewPassword: _saveNewPassword,
          onBackToLogin: () => Navigator.of(context).pop(),
        );
    }
  }
}
