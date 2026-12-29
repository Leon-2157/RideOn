import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'core/services/customer_api_service.dart';
import 'core/services/customer_push_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/pages/login_screen.dart';
import 'features/main/presentation/pages/main_screen.dart';
import 'features/splash/presentation/pages/splash_screen.dart';

@pragma('vm:entry-point')
Future<void> rideonCustomerBackgroundMessageHandler(
    RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  final data = message.data;
  if ((data['type'] ?? '').toString().toUpperCase() != 'INCOMING_CALL') return;
  final action = (data['action'] ?? 'RING').toString().toUpperCase();
  if (action == 'END') {
    await FlutterCallkitIncoming.endAllCalls();
    return;
  }
  final orderId = (data['order_id'] ?? '').toString();
  final callerName = (data['caller_name'] ?? 'Mitra Driver RideOn').toString();
  final params = CallKitParams(
    id: orderId.isNotEmpty
        ? orderId
        : DateTime.now().millisecondsSinceEpoch.toString(),
    nameCaller: callerName,
    appName: 'RideOn',
    handle: 'Panggilan Pesanan RideOn',
    type: 0,
    duration: 30000,
    extra: <String, dynamic>{'order_id': orderId, 'caller_name': callerName},
  );
  await FlutterCallkitIncoming.showCallkitIncoming(params);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(
        rideonCustomerBackgroundMessageHandler);
  } catch (_) {}
  try {
    final api = CustomerApiService();
    await Future.wait([
      api.restoreSession(),
      api.restoreCatalogCache(),
    ]);
    unawaited(api.prefetchHomeCatalog());
    if (api.hasSession) {
      CustomerPushService.instance.initAndSync(api: api);
    }
  } catch (_) {}
  runApp(const RideOnApp());
}

bool _hasFirebaseUser() {
  try {
    return FirebaseAuth.instance.currentUser != null;
  } catch (_) {
    return false;
  }
}

class _GlobalKeyboardDismissObserver extends NavigatorObserver {
  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _dismissKeyboard();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _dismissKeyboard();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _dismissKeyboard();
  }
}

class RideOnApp extends StatelessWidget {
  const RideOnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RideOn',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      navigatorObservers: [_GlobalKeyboardDismissObserver()],
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // Strip stale Android keyboard viewInsets whenever no input is focused.
        final hasTextFocus = FocusManager.instance.primaryFocus != null;
        return hasTextFocus
            ? child
            : MediaQuery.removeViewInsets(
                context: context,
                removeBottom: true,
                child: child,
              );
      },
      home: Builder(
        builder: (context) {
          return SplashScreen(
            onAnimationComplete: () {
              final bool isLoggedIn = CustomerApiService().hasSession ||
                  (CustomerApiService.enableLocalFallback && _hasFirebaseUser());
              final Widget targetScreen =
                  isLoggedIn ? const MainScreen() : const LoginScreen();

              Navigator.of(context).pushReplacement(
                PageRouteBuilder(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      targetScreen,
                  transitionsBuilder:
                      (context, animation, secondaryAnimation, child) {
                    return FadeTransition(
                      opacity: animation,
                      child: child,
                    );
                  },
                  transitionDuration: const Duration(milliseconds: 400),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
