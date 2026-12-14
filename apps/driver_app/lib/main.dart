import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'constants/app_colors.dart';
import 'screens/splash_screen_login.dart';
import 'services/driver_api_service.dart';
import 'services/driver_push_service.dart';
import 'services/theme_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Graceful fallback: app works without google-services.json (unit/widget tests, local dev).
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  try {
    await DriverApiService().restoreSession();
    if (DriverApiService().hasSession) {
      unawaited(DriverPushService().initAndRegister());
    }
  } catch (_) {}
  runApp(const RideOnDriverApp());
}

class RideOnDriverApp extends StatelessWidget {
  const RideOnDriverApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeService(),
      builder: (context, _) {
        return MaterialApp(
          title: 'RideOn Driver',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeService().themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            scaffoldBackgroundColor: AppColors.background,
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              primary: AppColors.primary,
              secondary: AppColors.secondary,
              surface: AppColors.white,
              brightness: Brightness.light,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF17152B),
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              primary: AppColors.primary,
              secondary: AppColors.secondary,
              surface: const Color(0xFF28234B),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
          home: const SplashScreenLogin(),
        );
      },
    );
  }
}
