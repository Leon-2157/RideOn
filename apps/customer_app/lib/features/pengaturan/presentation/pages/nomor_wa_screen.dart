import 'dart:async';

import '../../../../core/services/customer_environment.dart';
import '../modules/shared/settings_session.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/customer_api_service.dart';
import '../modules/nomor_wa/nomor_wa_logic.dart';
import '../modules/nomor_wa/nomor_wa_country_picker_sheet.dart';
import '../modules/nomor_wa/nomor_wa_otp_section.dart';
import '../modules/shared/country_code_selector.dart';
import '../modules/shared/sub_header_widget.dart';

class NomorWaScreen extends StatefulWidget {
  final String currentPhone;
  final bool isPhoneVerified;
  final bool? hasPasswordOverride;

  const NomorWaScreen({
    super.key,
    this.currentPhone = '',
    this.isPhoneVerified = false,
    this.hasPasswordOverride,
  });

  @override
  State<NomorWaScreen> createState() => _NomorWaScreenState();
}

class _NomorWaScreenState extends State<NomorWaScreen> {
  final _session = SettingsSession();
  final _passwordController = TextEditingController();
  final _oldPhoneController = TextEditingController();
  final _newPhoneController = TextEditingController();

  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  late final _logic = NomorWaLogic(_session);

  CountryCode _selectedOldCountry = supportedCountries[0];
  CountryCode _selectedNewCountry = supportedCountries[0];

  bool _hasPassword = true;
  bool _obscurePassword = true;
  bool _isOtpSent = false;
  bool _isLoading = false;
  bool _hasError = false;
  String? _errorMessage;

  String get _effectiveCurrentPhone => widget.currentPhone.trim();
  bool get _hasCurrentPhone =>
      _effectiveCurrentPhone.isNotEmpty && widget.isPhoneVerified;

  int _countdownSeconds = 60;
  Timer? _countdownTimer;
  String _targetNormalizedPhone = '';

  @override
  void initState() {
    super.initState();
    _hasPassword =
        widget.hasPasswordOverride ?? CustomerApiService().cachedHasPassword;
    if (widget.hasPasswordOverride == null) {
      final api = CustomerApiService();
      if (api.hasSession) {
        api
            .getMe()
            .then((me) {
              if (mounted && _session.unchanged) {
                setState(() => _hasPassword = me.hasPassword);
              }
            })
            .catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _oldPhoneController.dispose();
    _newPhoneController.dispose();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() {
      _countdownSeconds = 60;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds > 0) {
        if (mounted) {
          setState(() {
            _countdownSeconds--;
          });
        }
      } else {
        timer.cancel();
      }
    });
  }

  void _showCountryPicker({required bool isForOld}) {
    showNomorWaCountryPicker(
      context,
      isForOld: isForOld,
      selectedCountry: isForOld ? _selectedOldCountry : _selectedNewCountry,
      onSelected: (item) {
        setState(() {
          if (isForOld) {
            _selectedOldCountry = item;
          } else {
            _selectedNewCountry = item;
          }
        });
      },
    );
  }

  Future<void> _handleSendOtp() async {
    if (_isLoading) return;
    final password = _hasPassword ? _passwordController.text : null;
    final String target;
    try {
      target = _logic.validate(
        password: password,
        oldPhone: _oldPhoneController.text,
        newPhone: _newPhoneController.text,
        oldDialCode: _selectedOldCountry.dialCode,
        newDialCode: _selectedNewCountry.dialCode,
        currentPhone: _hasCurrentPhone ? _effectiveCurrentPhone : null,
      );
    } on String catch (message) {
      setState(() {
        _hasError = true;
        _errorMessage = message;
      });
      return;
    }
    await _sendContactOtp(target, password: password, isResend: false);
  }

  Future<void> _handleResendOtp() async {
    if (_countdownSeconds > 0 || _isLoading || _targetNormalizedPhone.isEmpty) {
      return;
    }
    await _sendContactOtp(_targetNormalizedPhone, isResend: true);
  }

  Future<void> _sendContactOtp(
    String target, {
    String? password,
    required bool isResend,
  }) async {
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });
    try {
      final res = await _logic.sendOtp(target, password: password);
      if (!mounted) return;
      final simulatedCode = res.simulatedCode;
      if (!CustomerEnvironment.qa && (res.simulated || simulatedCode != null)) {
        throw 'Layanan OTP belum tersedia. Coba lagi nanti.';
      }
      if (!res.success) {
        throw 'Gagal mengirim kode OTP. Silakan coba lagi.';
      }
      for (final controller in _otpControllers) {
        controller.clear();
      }
      setState(() {
        _targetNormalizedPhone = target;
        _isOtpSent = true;
        _isLoading = false;
      });
      _startCountdown();
      _otpFocusNodes.first.requestFocus();
      final showCode = CustomerEnvironment.qa && simulatedCode != null;
      if (showCode || isResend) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              showCode
                  ? 'Kode OTP Simulasi: [$simulatedCode]'
                  : 'Kode OTP baru telah dikirimkan ke $target',
            ),
            backgroundColor: const Color(0xFF6B48FC),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = !_session.unchanged
            ? 'Sesi login tidak aktif. Silakan masuk kembali.'
            : e is CustomerApiException
            ? e.message
            : e.toString();
      });
    }
  }

  Future<void> _handleVerifyAndSave() async {
    if (_isLoading || !_isOtpSent) return;
    final code = _otpControllers.map((c) => c.text.trim()).join();
    if (code.length < 6) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Masukkan 6 digit kode OTP verifikasi.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      final user = await _logic.verifyOtpAndSave(
        target: _targetNormalizedPhone,
        code: code,
        password: _hasPassword ? _passwordController.text : null,
        canSave: () => mounted && ModalRoute.of(context)?.isCurrent == true,
      );
      if (!mounted) return;
      if (user == null || ModalRoute.of(context)?.isCurrent != true) {
        setState(() => _isLoading = false);
        return;
      }
      _session.requireActive();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nomor WhatsApp berhasil diperbarui ke ${user.phone}!'),
          backgroundColor: const Color(0xFF6B48FC),
        ),
      );
      Navigator.of(context).pop(user.phone);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = !_session.unchanged
            ? 'Sesi login tidak aktif. Silakan masuk kembali.'
            : e is CustomerApiException
            ? e.message
            : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          buildSubHeader(context, 'Nomor WhatsApp'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFC7BCFE),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _isOtpSent
                          ? 'Kode OTP telah dikirimkan ke nomor WhatsApp $_targetNormalizedPhone. Silakan masukkan 6 digit kode untuk verifikasi.'
                          : _hasCurrentPhone
                          ? _hasPassword
                                ? 'Nomor WhatsApp terdaftar saat ini: $_effectiveCurrentPhone\n'
                                      'Untuk menggantinya, konfirmasi kata sandi akun, nomor lama, dan masukkan nomor baru Anda.'
                                : 'Nomor WhatsApp terdaftar saat ini: $_effectiveCurrentPhone\n'
                                      'Masukkan nomor lama dan nomor baru Anda untuk verifikasi kode OTP WhatsApp 6 digit.'
                          : 'Nomor WhatsApp belum terdaftar.\n'
                                'Masukkan nomor WhatsApp aktif Anda untuk langsung menerima kode OTP verifikasi 6 digit.',
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        color: const Color(0xFF17152B),
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_hasError && _errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: Colors.red.shade700,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: GoogleFonts.roboto(
                                fontSize: 11.5,
                                color: Colors.red.shade800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (!_isOtpSent)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFC7BCFE),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_hasPassword) ...[
                            Text(
                              'Konfirmasi Kata Sandi Akun',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCD7FF),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  width: 1.2,
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 20,
                                    color: Color(0xFF17152B),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _passwordController,
                                      obscureText: _obscurePassword,
                                      style: GoogleFonts.roboto(
                                        fontSize: 13,
                                        color: const Color(0xFF17152B),
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Masukkan kata sandi akun',
                                        hintStyle: GoogleFonts.roboto(
                                          fontSize: 13,
                                          color: const Color(0xFF17152B)
                                              .withValues(alpha: 0.45),
                                        ),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              vertical: 14,
                                            ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 20,
                                      color: const Color(0xFF17152B)
                                          .withValues(alpha: 0.7),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscurePassword = !_obscurePassword;
                                      });
                                    },
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          if (_hasCurrentPhone) ...[
                            Text(
                              'Nomor WhatsApp Lama',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 8),
                            NomorWaPhoneInputField(
                              controller: _oldPhoneController,
                              selectedCountry: _selectedOldCountry,
                              onCountryTap: () =>
                                  _showCountryPicker(isForOld: true),
                              hintText: '812 3456 7890',
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            'Nomor WhatsApp Baru',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 8),
                          NomorWaPhoneInputField(
                            controller: _newPhoneController,
                            selectedCountry: _selectedNewCountry,
                            onCountryTap: () =>
                                _showCountryPicker(isForOld: false),
                            hintText: '853 2344 1080',
                          ),
                          const SizedBox(height: 24),
                          GestureDetector(
                            onTap: _isLoading ? null : _handleSendOtp,
                            child: Container(
                              height: 44,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1B1832),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: _isLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        'KIRIM KODE OTP WHATSAPP',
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
                    )
                  else
                    NomorWaOtpSection(
                      targetNormalizedPhone: _targetNormalizedPhone,
                      otpControllers: _otpControllers,
                      otpFocusNodes: _otpFocusNodes,
                      hasError: _hasError,
                      countdownSeconds: _countdownSeconds,
                      isLoading: _isLoading,
                      onResendOtp: _handleResendOtp,
                      onVerifyAndSave: _handleVerifyAndSave,
                      onBackToForm: () {
                        if (_isLoading) return;
                        setState(() {
                          _isOtpSent = false;
                          _hasError = false;
                          _errorMessage = null;
                          for (final c in _otpControllers) {
                            c.clear();
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
