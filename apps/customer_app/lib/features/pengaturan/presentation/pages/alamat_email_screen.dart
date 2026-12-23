import 'dart:async';

import '../../../../core/services/customer_environment.dart';
import '../modules/shared/settings_session.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/customer_api_service.dart';
import '../../../auth/data/email_otp_service.dart';
import '../modules/alamat_email/alamat_email_logic.dart';
import '../modules/alamat_email/alamat_email_otp_section.dart';
import '../modules/shared/sub_header_widget.dart';

class AlamatEmailScreen extends StatefulWidget {
  final String currentEmail;
  final String userPhone;
  final bool isEmailVerified;
  final bool? hasPasswordOverride;
  final EmailOtpService? emailOtpService;

  const AlamatEmailScreen({
    super.key,
    this.currentEmail = '',
    this.userPhone = '',
    this.isEmailVerified = false,
    this.hasPasswordOverride,
    this.emailOtpService,
  });

  @override
  State<AlamatEmailScreen> createState() => _AlamatEmailScreenState();
}

class _AlamatEmailScreenState extends State<AlamatEmailScreen> {
  final _session = SettingsSession();
  final _passwordController = TextEditingController();
  final _oldEmailController = TextEditingController();
  final _newEmailController = TextEditingController();

  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  late final AlamatEmailLogic _logic;

  bool _hasPassword = true;
  bool _obscurePassword = true;
  bool _isOtpSent = false;
  bool _isLoading = false;
  bool _hasError = false;
  String? _errorMessage;
  String _pendingEmail = '';
  int _countdownSeconds = 60;
  Timer? _countdownTimer;

  bool get _hasCurrentEmail =>
      widget.currentEmail.trim().isNotEmpty &&
      widget.currentEmail.trim() != 'Belum ditambahkan' &&
      widget.isEmailVerified;

  @override
  void initState() {
    super.initState();
    _logic = AlamatEmailLogic(
      _session,
      widget.emailOtpService ?? EmailOtpService(),
    );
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
    _oldEmailController.dispose();
    _newEmailController.dispose();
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
    setState(() => _countdownSeconds = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds > 0) {
        if (mounted) {
          setState(() => _countdownSeconds--);
        }
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _handleVerifyEmail() async {
    if (_isLoading) return;
    final password = _hasPassword ? _passwordController.text : null;
    final String target;
    try {
      target = _logic.validate(
        password: password,
        oldEmail: _oldEmailController.text,
        newEmail: _newEmailController.text,
        currentEmail: _hasCurrentEmail ? widget.currentEmail : null,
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

  Future<void> _handleResendEmailOtp() async {
    if (_countdownSeconds > 0 || _isLoading || _pendingEmail.isEmpty) return;
    await _sendContactOtp(_pendingEmail, isResend: true);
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
      final simulatedCode = res.devOtp;
      if (!CustomerEnvironment.qa && (simulatedCode != null)) {
        throw 'Layanan OTP belum tersedia. Coba lagi nanti.';
      }
      if (!res.success) {
        throw 'Gagal mengirim kode OTP. Silakan coba lagi.';
      }
      for (final controller in _otpControllers) {
        controller.clear();
      }
      setState(() {
        _pendingEmail = target;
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

  Future<void> _handleConfirmEmailOtp() async {
    if (_isLoading || !_isOtpSent) return;
    final code = _otpControllers.map((c) => c.text.trim()).join();
    if (code.length < 6) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Masukkan 6 digit kode OTP email verifikasi.';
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
        target: _pendingEmail,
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
          content: Text('Alamat email berhasil diperbarui ke ${user.email}!'),
          backgroundColor: const Color(0xFF6B48FC),
        ),
      );
      Navigator.of(context).pop(user.email);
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
          buildSubHeader(context, 'Alamat Email'),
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
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD6CEFF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.shield_outlined,
                            size: 20,
                            color: Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isOtpSent
                                    ? 'Verifikasi Kode OTP Email'
                                    : _hasCurrentEmail
                                    ? 'Perbarui Alamat Email'
                                    : 'Hubungkan Email Anda',
                                style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _isOtpSent
                                    ? 'Masukkan 6 digit kode OTP yang telah kami kirimkan ke $_pendingEmail untuk menyimpan alamat email baru Anda.'
                                    : _hasCurrentEmail
                                    ? 'Email terdaftar saat ini: ${widget.currentEmail}\nKami akan mengirimkan 6 digit kode OTP ke alamat email baru untuk verifikasi.'
                                    : 'Tambahkan alamat email aktif untuk menerima bukti transaksi. Kami akan mengirimkan 6 digit kode OTP ke email Anda.',
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF17152B),
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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
                                      key: const Key('field_email_password'),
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
                          if (_hasCurrentEmail) ...[
                            Text(
                              'Alamat Email Lama',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 8),
                            buildInputField(
                              controller: _oldEmailController,
                              hintText: 'Contoh: ${widget.currentEmail}',
                              icon: Icons.mail_outline_rounded,
                              keyboardType: TextInputType.emailAddress,
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            _hasCurrentEmail
                                ? 'Alamat Email Baru'
                                : 'Alamat Email Aktif',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 8),
                          buildInputField(
                            controller: _newEmailController,
                            hintText: 'nama@gmail.com',
                            icon: Icons.mail_outline_rounded,
                            keyboardType: TextInputType.emailAddress,
                          ),
                          const SizedBox(height: 24),
                          GestureDetector(
                            onTap: _isLoading ? null : _handleVerifyEmail,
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
                                        'VERIFIKASI EMAIL',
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
                    AlamatEmailOtpSection(
                      otpControllers: _otpControllers,
                      otpFocusNodes: _otpFocusNodes,
                      hasError: _hasError,
                      countdownSeconds: _countdownSeconds,
                      isLoading: _isLoading,
                      onOtpDigitChanged: () => setState(() {}),
                      onResendOtp: _handleResendEmailOtp,
                      onConfirmOtp: _handleConfirmEmailOtp,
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
