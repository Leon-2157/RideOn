import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/app_colors.dart';
import '../services/driver_api_service.dart';
import 'login_screen.dart';
import 'radar/radar_screen.dart';

/// [SplashScreenLogin]
/// Implementasi SplashScreen flow menuju Halaman Login (Figma Node: 28:2085 -> 28:2089)
///
/// Transisi:
/// - State 1: Layar putih dengan logo RideOn ungu.
/// - State 2: Transisi halus (800ms, easeOut) ke background gradien ungu (#6B48FC -> #C6BCFF)
///   dengan logo RideOn putih.
class SplashScreenLogin extends StatefulWidget {
  final VoidCallback? onCompleted;
  final Duration initialDelay;
  final Duration transitionDuration;
  final Duration endDuration;

  const SplashScreenLogin({
    super.key,
    this.onCompleted,
    this.initialDelay = const Duration(milliseconds: 600),
    this.transitionDuration = const Duration(milliseconds: 800),
    this.endDuration = const Duration(milliseconds: 1250),
  });

  @override
  State<SplashScreenLogin> createState() => _SplashScreenLoginState();
}

class _SplashScreenLoginState extends State<SplashScreenLogin>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  Timer? _initialTimer;
  Timer? _completeTimer;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.transitionDuration,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );

    // Jalankan alur animasi splash sesuai spek Figma
    _initialTimer = Timer(widget.initialDelay, () {
      if (mounted) {
        _controller.forward();
      }
    });

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _completeTimer = Timer(widget.endDuration, () {
          _navigateToLogin();
        });
      }
    });
  }

  void _navigateToLogin() {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;
    _initialTimer?.cancel();
    _completeTimer?.cancel();

    if (widget.onCompleted != null) {
      widget.onCompleted!();
    } else if (DriverApiService().hasSession) {
      final api = DriverApiService();
      final status = api.cachedUserStatus ?? 'ACTIVE';
      if (status == 'REJECTED' || status == 'SUSPENDED') {
        unawaited(api.logout());
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => const LoginScreen(),
          ),
        );
        return;
      }
      final name = api.cachedUserName;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => RadarScreen(
            driverId: api.cachedDriverId,
            driverName:
                (name != null && name.isNotEmpty) ? name : 'Mitra Driver',
            userStatus: status,
            initialIsOnline: false,
            initialOrderState: RadarOrderState.dashboard,
          ),
        ),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => const LoginScreen(),
        ),
      );
    }
  }

  @override
  void dispose() {
    _initialTimer?.cancel();
    _completeTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: AppColors.white,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _navigateToLogin,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Layer 1: Splash Screen Awal (Putih + Logo Ungu bersih tanpa status bar palsu)
              ColoredBox(
                color: AppColors.white,
                child: Center(
                  child: Image.asset(
                    'assets/images/logo_purple.png',
                    width: 220,
                    fit: BoxFit.contain,
                  ),
                ),
              ),

              // Layer 2: Splash Screen Akhir (Gradien Ungu + Logo Putih) - Fade In
              FadeTransition(
                opacity: _fadeAnimation,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFF6B48FC),
                        Color(0xFF9F8CFF),
                        Color(0xFFE7E3FF),
                      ],
                    ),
                  ),
                  child: Center(
                    child: Image.asset(
                      'assets/images/logo_white_clean.png',
                      width: 220,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
