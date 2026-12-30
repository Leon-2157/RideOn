import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'constants/app_colors.dart';
import 'screens/splash_screen_login.dart';
import 'services/driver_api_service.dart';
import 'services/driver_call_manager.dart';
import 'services/driver_push_service.dart';
import 'services/theme_service.dart';

@pragma('vm:entry-point')
Future<void> rideonDriverBackgroundMessageHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  final data = message.data;
  if ((data['type'] ?? '').toString().toUpperCase() != 'INCOMING_CALL') return;
  final action = (data['action'] ?? 'RING').toString().toUpperCase();
  if (action == 'END' || action == 'REJECTED') {
    await FlutterCallkitIncoming.endAllCalls();
    return;
  }
  final orderId = (data['order_id'] ?? data['room_id'] ?? '').toString().trim();
  final callerRole =
      (data['caller_role'] ?? 'CUSTOMER').toString().trim().toUpperCase();
  final isStore = callerRole == 'STORE' || callerRole == 'MERCHANT';
  final fallbackName = isStore ? 'Mitra Toko RideOn' : 'Pelanggan RideOn';
  final rawName = (data['caller_name'] ?? '').toString().trim();
  final callerName = rawName.isNotEmpty ? rawName : fallbackName;
  final params = CallKitParams(
    id: orderId.isNotEmpty ? orderId : DateTime.now().millisecondsSinceEpoch.toString(),
    nameCaller: callerName,
    appName: 'RideOn Driver',
    handle: isStore ? 'Panggilan Toko RideOn' : 'Panggilan Pesanan RideOn',
    type: 0,
    duration: 30000,
    extra: <String, dynamic>{
      'order_id': orderId,
      'caller_name': callerName,
      'caller_role': callerRole,
    },
  );
  await FlutterCallkitIncoming.showCallkitIncoming(params);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Graceful fallback: app works without google-services.json (unit/widget tests, local dev).
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(rideonDriverBackgroundMessageHandler);
  } catch (_) {}
  try {
    await DriverApiService().restoreSession();
    if (DriverApiService().hasSession) {
      unawaited(DriverPushService().initAndRegister());
    }
  } catch (_) {}
  try {
    DriverCallManager.instance.init();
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
          navigatorKey: DriverCallManager.navigatorKey,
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
