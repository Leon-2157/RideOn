import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/services/customer_environment.dart';
import 'core/services/customer_api_service.dart';
import 'core/services/customer_push_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/pages/login_screen.dart';
import 'features/chat/presentation/modules/call/customer_call_foreground_host.dart';
import 'features/main/presentation/pages/main_screen.dart';
import 'features/splash/presentation/pages/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final file in ['Poppins-OFL', 'Roboto-Apache-2.0']) {
      final text = await rootBundle.loadString('assets/fonts/$file.txt');
      yield LicenseEntryWithLineBreaks([file.split('-').first], text);
    }
  });
  var firebaseReady = false;
  if (CustomerEnvironment.firebase) {
    try {
      await Firebase.initializeApp();
      firebaseReady = true;
    } catch (_) {}
  }
  try {
    await CustomerApiService().restoreSession();
  } catch (_) {}
  runApp(const RideOnApp());
  if (firebaseReady) CustomerPushService.instance.start();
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

  static final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RideOn',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      navigatorKey: _navigator,
      navigatorObservers: [_GlobalKeyboardDismissObserver()],
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // Strip stale Android keyboard viewInsets whenever no input is focused.
        final hasTextFocus = FocusManager.instance.primaryFocus != null;
        return CustomerCallForegroundHost(
          navigatorKey: _navigator,
          child: hasTextFocus
              ? child
              : MediaQuery.removeViewInsets(
                  context: context,
                  removeBottom: true,
                  child: child,
                ),
        );
      },
      home: Builder(
        builder: (context) {
          return SplashScreen(
            onAnimationComplete: () {
              final bool isLoggedIn = CustomerApiService().hasSession;
              final Widget targetScreen = isLoggedIn
                  ? const MainScreen()
                  : const LoginScreen();

              Navigator.of(context).pushReplacement(
                PageRouteBuilder(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      targetScreen,
                  transitionsBuilder:
                      (context, animation, secondaryAnimation, child) {
                        return FadeTransition(opacity: animation, child: child);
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
