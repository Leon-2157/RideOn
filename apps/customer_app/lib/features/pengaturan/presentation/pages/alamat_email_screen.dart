import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/customer_api_service.dart';
import '../../../auth/data/email_otp_service.dart';
import '../modules/alamat_email/alamat_email_otp_section.dart';
import '../modules/alamat_email/email_verification_dialog.dart';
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
    this.isEmailVerified = true,
    this.hasPasswordOverride,
    this.emailOtpService,
  });

  @override
  State<AlamatEmailScreen> createState() => _AlamatEmailScreenState();
}

class _AlamatEmailScreenState extends State<AlamatEmailScreen> {
  final _passwordController = TextEditingController();
  final _oldEmailController = TextEditingController();
  final _newEmailController = TextEditingController();

  final List<TextEditingController> _otpControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  late final EmailOtpService _emailOtpService;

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
      !widget.currentEmail.endsWith('@rideon.id') &&
      widget.isEmailVerified;

  @override
  void initState() {
    super.initState();
    _emailOtpService = widget.emailOtpService ?? EmailOtpService();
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
    final password = _passwordController.text.trim();
    final rawOldEmail = _oldEmailController.text.trim().toLowerCase();
    final rawNewEmail = _newEmailController.text.trim().toLowerCase();

    if (_hasPassword && password.isEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Masukkan kata sandi akun untuk konfirmasi keamanan.';
      });
      return;
    }

    if (_hasCurrentEmail) {
      if (rawOldEmail.isEmpty) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Masukkan alamat email lama akun Anda.';
        });
        return;
      }

      final registeredClean = widget.currentEmail.trim().toLowerCase();
      if (rawOldEmail != registeredClean) {
        setState(() {
          _hasError = true;
          _errorMessage =
              'Alamat email lama yang Anda masukkan tidak sesuai dengan akun ini.';
        });
        return;
      }

      if (rawNewEmail.isEmpty) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Masukkan alamat email baru Anda.';
        });
        return;
      }

      if (rawNewEmail == rawOldEmail) {
        setState(() {
          _hasError = true;
          _errorMessage =
              'Alamat email baru tidak boleh sama dengan email lama.';
        });
        return;
      }
    } else {
      if (rawNewEmail.isEmpty) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Masukkan alamat email aktif Anda.';
        });
        return;
      }
    }

    final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,6}$');
    if (!emailRegex.hasMatch(rawNewEmail)) {
      setState(() {
        _hasError = true;
        _errorMessage =
            'Format alamat email tidak valid (contoh: user@gmail.com).';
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
      if (api.hasSession && !CustomerApiService.enableLocalFallback) {
        if (_hasPassword) {
          final verified = await api.verifyPassword(password);
          if (!verified) {
            throw 'Kata sandi akun yang Anda masukkan salah.';
          }
        }
        final sendRes = await _emailOtpService.sendOtp(rawNewEmail);
        if (!sendRes.success) {
          throw sendRes.error ?? 'Gagal mengirim kode OTP verifikasi ke email.';
        }
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _isOtpSent = true;
          _pendingEmail = rawNewEmail;
        });
        _startCountdown();
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted && _otpFocusNodes[0].canRequestFocus) {
            _otpFocusNodes[0].requestFocus();
          }
        });
        if (sendRes.devOtp != null && sendRes.devOtp!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Kode OTP Email Simulasi: [${sendRes.devOtp}]'),
              backgroundColor: const Color(0xFF6B48FC),
              duration: const Duration(seconds: 8),
            ),
          );
        }
        return;
      }

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw 'Sesi login tidak aktif. Silakan masuk kembali.';
      }

      if (_hasPassword) {
        String authEmail = user.email ?? api.cachedUserEmail ?? '';
        if (authEmail.isEmpty) {
          final cleanDigits = widget.userPhone.replaceAll(RegExp(r'\D'), '');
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
            throw e.message ?? 'Verifikasi kata sandi akun gagal.';
          }
        }
      }

      await user.verifyBeforeUpdateEmail(rawNewEmail);

      if (!mounted) return;
      setState(() => _isLoading = false);

      final verified = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => EmailVerificationDialog(
          newEmail: rawNewEmail,
          password: password,
        ),
      );

      if (verified == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Alamat email $rawNewEmail berhasil diverifikasi!'),
            backgroundColor: const Color(0xFF6B48FC),
          ),
        );
        Navigator.of(context).pop(rawNewEmail);
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      String msg;
      switch (e.code) {
        case 'email-already-in-use':
          msg = 'Alamat email sudah terdaftar pada akun lain.';
          break;
        case 'invalid-email':
          msg = 'Format alamat email tidak valid.';
          break;
        case 'requires-recent-login':
          msg = 'Sesi Anda telah berakhir. Silakan masuk kembali.';
          break;
        case 'too-many-requests':
          msg = 'Terlalu banyak percobaan. Silakan tunggu beberapa saat.';
          break;
        default:
          msg = e.message ?? 'Gagal mengirim tautan verifikasi email.';
      }
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = msg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _handleResendEmailOtp() async {
    if (_countdownSeconds > 0 || _isLoading || _pendingEmail.isEmpty) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });
    try {
      final res = await _emailOtpService.sendOtp(_pendingEmail);
      if (!res.success) {
        throw res.error ?? 'Gagal mengirim ulang kode OTP email.';
      }
      if (!mounted) return;
      setState(() => _isLoading = false);
      _startCountdown();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.devOtp != null && res.devOtp!.isNotEmpty
                ? 'Kode OTP Email Simulasi: [${res.devOtp}]'
                : 'Kode OTP baru telah dikirimkan ke $_pendingEmail',
          ),
          backgroundColor: const Color(0xFF6B48FC),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _handleConfirmEmailOtp() async {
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
      final verifyRes = await _emailOtpService.verifyOtp(_pendingEmail, code);
      if (!verifyRes.success) {
        throw verifyRes.error ?? 'Kode OTP email salah atau kedaluwarsa.';
      }

      final api = CustomerApiService();
      if (api.hasSession && !CustomerApiService.enableLocalFallback) {
        await api.updateProfile(
          email: _pendingEmail,
          currentPassword: _hasPassword ? _passwordController.text : null,
        );
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('customer_user_email', _pendingEmail);
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Alamat email berhasil diperbarui ke $_pendingEmail!'),
          backgroundColor: const Color(0xFF6B48FC),
        ),
      );
      Navigator.of(context).pop(_pendingEmail);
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
