import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../../auth/data/auth_service.dart';
import '../../../auth/data/wa_gateway_service.dart';
import '../modules/nomor_wa/nomor_wa_country_picker_sheet.dart';
import '../modules/nomor_wa/nomor_wa_otp_section.dart';
import '../modules/shared/country_code_selector.dart';
import '../modules/shared/sub_header_widget.dart';

class NomorWaScreen extends StatefulWidget {
  final String currentPhone;
  final bool? hasPasswordOverride;

  const NomorWaScreen({
    super.key,
    this.currentPhone = '',
    this.hasPasswordOverride,
  });

  @override
  State<NomorWaScreen> createState() => _NomorWaScreenState();
}

class _NomorWaScreenState extends State<NomorWaScreen> {
  final _passwordController = TextEditingController();
  final _oldPhoneController = TextEditingController();
  final _newPhoneController = TextEditingController();

  final List<TextEditingController> _otpControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocusNodes =
      List.generate(6, (_) => FocusNode());

  final AuthService _authService = AuthService();
  final WaGatewayService _waGatewayService = WaGatewayService();

  CountryCode _selectedOldCountry = supportedCountries[0];
  CountryCode _selectedNewCountry = supportedCountries[0];

  bool _hasPassword = true;
  bool _obscurePassword = true;
  bool _isOtpSent = false;
  bool _isLoading = false;
  bool _hasError = false;
  String? _errorMessage;

  String get _effectiveCurrentPhone {
    final p = widget.currentPhone.trim();
    if (p.isNotEmpty) return p;
    return (CustomerApiService().cachedUserPhone ?? '').trim();
  }

  bool get _hasCurrentPhone =>
      _effectiveCurrentPhone.isNotEmpty &&
      _effectiveCurrentPhone != 'Belum ditambahkan' &&
      _effectiveCurrentPhone != '0812-3456-7890';

  bool get _requiresPassword => _hasPassword && _hasCurrentPhone;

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
      if (api.hasSession && !CustomerApiService.enableLocalFallback) {
        api.getMe().then((me) {
          if (mounted) {
            setState(() => _hasPassword = me.hasPassword);
          }
        }).catchError((_) {});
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
    final password = _passwordController.text.trim();
    final rawOldPhone = _oldPhoneController.text.trim();
    final rawNewPhone = _newPhoneController.text.trim();

    if (_requiresPassword && password.isEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Masukkan kata sandi akun untuk konfirmasi keamanan.';
      });
      return;
    }

    if (_hasCurrentPhone) {
      if (rawOldPhone.isEmpty) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Masukkan nomor WhatsApp lama akun Anda.';
        });
        return;
      }

      final cleanOldDigits = rawOldPhone.replaceAll(RegExp(r'\D'), '');
      final fullOldPhone = _authService.normalizePhoneNumber(
          '${_selectedOldCountry.dialCode}$cleanOldDigits');
      final currentRegistered =
          _authService.normalizePhoneNumber(_effectiveCurrentPhone);

      if (fullOldPhone != currentRegistered) {
        setState(() {
          _hasError = true;
          _errorMessage =
              'Nomor WhatsApp lama yang Anda masukkan tidak sesuai dengan nomor terdaftar di akun.';
        });
        return;
      }
    }

    if (rawNewPhone.isEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Masukkan nomor WhatsApp baru Anda.';
      });
      return;
    }

    final cleanNewDigits = rawNewPhone.replaceAll(RegExp(r'\D'), '');
    final fullNewPhone = _authService.normalizePhoneNumber(
        '${_selectedNewCountry.dialCode}$cleanNewDigits');

    if (_hasCurrentPhone) {
      final cleanOldDigits = rawOldPhone.replaceAll(RegExp(r'\D'), '');
      final fullOldPhone = _authService.normalizePhoneNumber(
          '${_selectedOldCountry.dialCode}$cleanOldDigits');
      if (fullNewPhone == fullOldPhone) {
        setState(() {
          _hasError = true;
          _errorMessage =
              'Nomor WhatsApp baru tidak boleh sama dengan nomor lama.';
        });
        return;
      }
    }

    if (cleanNewDigits.length < 8) {
      setState(() {
        _hasError = true;
        _errorMessage =
            'Nomor WhatsApp baru tidak valid (minimal 8 digit setelah kode negara).';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      final api = CustomerApiService();
      if (_requiresPassword &&
          api.hasSession &&
          !CustomerApiService.enableLocalFallback) {
        final verified = await api.verifyPassword(password);
        if (!verified) {
          throw 'Kata sandi akun yang Anda masukkan salah.';
        }
      } else if (_requiresPassword && !api.hasSession) {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          throw 'Sesi login tidak aktif. Silakan masuk kembali.';
        }

        String authEmail = user.email ?? api.cachedUserEmail ?? '';
        if (authEmail.isEmpty) {
          final registeredPhone =
              _authService.normalizePhoneNumber(_effectiveCurrentPhone);
          final cleanDigits = registeredPhone.replaceAll('+', '');
          authEmail = '$cleanDigits@rideon.id';
        }

        final credential = EmailAuthProvider.credential(
          email: authEmail,
          password: password,
        );

        try {
          await user.reauthenticateWithCredential(credential);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
            throw 'Kata sandi akun yang Anda masukkan salah.';
          } else if (e.code == 'too-many-requests') {
            throw 'Terlalu banyak percobaan. Silakan coba lagi beberapa saat.';
          } else {
            throw e.message ?? 'Verifikasi kata sandi gagal.';
          }
        }
      }

      final isUsed = await _authService.isPhoneRegistered(fullNewPhone);
      if (isUsed) {
        throw 'Nomor WhatsApp $fullNewPhone sudah terdaftar pada akun lain.';
      }

      _targetNormalizedPhone = fullNewPhone;
      final waResult = await _waGatewayService.sendOtp(_targetNormalizedPhone);

      if (!waResult.success) {
        throw waResult.error ?? 'Gagal mengirimkan kode OTP ke WhatsApp.';
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isOtpSent = true;
      });
      _startCountdown();

      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted && _otpFocusNodes[0].canRequestFocus) {
          _otpFocusNodes[0].requestFocus();
        }
      });

      if (waResult.simulated && waResult.simulatedCode != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Kode OTP Simulasi: [${waResult.simulatedCode}]'),
            backgroundColor: const Color(0xFF6B48FC),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _handleResendOtp() async {
    if (_countdownSeconds > 0 || _isLoading) return;

    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      final waResult = await _waGatewayService.sendOtp(_targetNormalizedPhone);
      if (!waResult.success) {
        throw waResult.error ?? 'Gagal mengirim ulang kode OTP.';
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      _startCountdown();

      if (waResult.simulated && waResult.simulatedCode != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Kode OTP Simulasi: [${waResult.simulatedCode}]'),
            backgroundColor: const Color(0xFF6B48FC),
            duration: const Duration(seconds: 8),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kode OTP baru telah dikirimkan via WhatsApp!'),
            backgroundColor: Color(0xFF6B48FC),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _handleVerifyAndSave() async {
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
      final isValid =
          await _waGatewayService.verifyOtp(_targetNormalizedPhone, code);
      if (!isValid) {
        throw 'Kode OTP WhatsApp salah atau telah kedaluwarsa.';
      }

      final api = CustomerApiService();
      if (api.hasSession && !CustomerApiService.enableLocalFallback) {
        await api.updateProfile(
          phone: _targetNormalizedPhone,
          currentPassword: _requiresPassword ? _passwordController.text : null,
        );
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('customer_user_phone', _targetNormalizedPhone);
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Nomor WhatsApp berhasil diperbarui ke $_targetNormalizedPhone!'),
          backgroundColor: const Color(0xFF6B48FC),
        ),
      );

      Navigator.of(context).pop(_targetNormalizedPhone);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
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
                              ? _requiresPassword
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
                          horizontal: 14, vertical: 10),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline_rounded,
                              size: 18, color: Colors.red.shade700),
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
                          if (_requiresPassword) ...[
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
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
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
                                                vertical: 14),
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
