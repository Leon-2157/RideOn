import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'driver_api_service.dart';

/// Manages FCM permission, token sync (`PATCH /v1/auth/me`), and foreground notifications
/// for Mitra Driver with graceful fallback when Firebase is absent in local/test runs.
class DriverPushService {
  static final DriverPushService _instance = DriverPushService._();
  static DriverPushService get instance => _instance;
  factory DriverPushService() => _instance;
  DriverPushService._();

  final StreamController<RemoteMessage> _foregroundController =
      StreamController<RemoteMessage>.broadcast();
  Stream<RemoteMessage> get foregroundMessages => _foregroundController.stream;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  bool _initialized = false;

  Future<String?> initAndSync({DriverApiService? api}) => initAndRegister();

  Future<String?> initAndRegister() async {
    if (Firebase.apps.isEmpty) return null;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendTokenSafely(token);
      }

      if (!_initialized) {
        _initialized = true;
        _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
          if (newToken.isNotEmpty) {
            unawaited(_sendTokenSafely(newToken));
          }
        });
        _onMessageSub = FirebaseMessaging.onMessage.listen((msg) {
          _foregroundController.add(msg);
        });
      }
      return token;
    } catch (e) {
      debugPrint('[DriverPushService] graceful fallback: $e');
      return null;
    }
  }

  Future<void> _sendTokenSafely(String token) async {
    try {
      await DriverApiService().updateFcmToken(token);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    await _onMessageSub?.cancel();
  }
}
