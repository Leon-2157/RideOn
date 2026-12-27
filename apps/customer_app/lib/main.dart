import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'core/services/customer_api_service.dart';
import 'core/services/customer_push_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/pages/login_screen.dart';
import 'features/main/presentation/pages/main_screen.dart';
import 'features/splash/presentation/pages/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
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
