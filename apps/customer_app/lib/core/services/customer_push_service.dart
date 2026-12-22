import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'customer_api_service.dart';

class CustomerPushService {
  CustomerPushService._internal();
  static final CustomerPushService instance = CustomerPushService._internal();
  factory CustomerPushService() => instance;

  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;

  Stream<Map<String, dynamic>> get events => _events.stream;

  Future<String?> initAndRegister({CustomerApiService? api}) =>
      initAndSync(api: api);

  Future<String?> initAndSync({CustomerApiService? api}) async {
    final service = api ?? CustomerApiService();
    if (!service.hasSession) return null;

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await service.updateFcmToken(token.trim());
      }

      _tokenRefreshSub ??= messaging.onTokenRefresh.listen((newToken) {
        if (newToken.trim().isNotEmpty) {
          service.updateFcmToken(newToken.trim());
        }
      });

      _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
        final payload = Map<String, dynamic>.from(message.data);
        if (message.notification?.title != null) {
          payload.putIfAbsent('title', () => message.notification!.title);
        }
        if (message.notification?.body != null) {
          payload.putIfAbsent('body', () => message.notification!.body);
        }
        handleForegroundPayload(payload);
      });

      return token;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void handleForegroundPayload(Map<String, dynamic> payload) {
    if (!_events.isClosed) {
      _events.add(payload);
    }
  }
}

