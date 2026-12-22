import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'toko_api_service.dart';

/// Manages FCM permission, token registration (`PATCH /v1/auth/me`), and foreground alerts
/// for Mitra Toko with graceful fallback when Firebase is absent in local/test runs.
class TokoPushService {
  static final TokoPushService _instance = TokoPushService._internal();
  static TokoPushService get instance => _instance;
  factory TokoPushService() => _instance;
  TokoPushService._internal();

  final StreamController<RemoteMessage> _foregroundController =
      StreamController<RemoteMessage>.broadcast();
  Stream<RemoteMessage> get foregroundMessages => _foregroundController.stream;
  Stream<Map<String, dynamic>> get events => foregroundMessages.map(
        (m) => {
          'title': m.notification?.title ?? '',
          'body': m.notification?.body ?? '',
          ...m.data,
        },
      );

  Future<String?> initAndSync() => initAndRegister();

  final StreamController<Map<String, dynamic>> _eventsController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _eventsController.stream;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  bool _initialized = false;

  Future<String?> initAndRegister({TokoApiService? api}) => initAndSync(api: api);

  Future<String?> initAndSync({TokoApiService? api}) async {
    if (Firebase.apps.isEmpty) return null;
    final clientApi = api ?? TokoApiService();
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendTokenSafely(clientApi, token);
      }

      if (!_initialized) {
        _initialized = true;
        _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
          if (newToken.isNotEmpty) {
            unawaited(_sendTokenSafely(clientApi, newToken));
          }
        });
        _onMessageSub = FirebaseMessaging.onMessage.listen((msg) {
          _foregroundController.add(msg);
          handleForegroundPayload(<String, dynamic>{
            ...msg.data,
            if (msg.notification?.title != null) 'title': msg.notification!.title,
            if (msg.notification?.body != null) 'body': msg.notification!.body,
          });
        });
      }
      return token;
    } catch (e) {
      debugPrint('[TokoPushService] graceful fallback: $e');
      return null;
    }
  }

  void handleForegroundPayload(Map<String, dynamic> payload) {
    _eventsController.add(payload);
  }

  Future<void> _sendTokenSafely(TokoApiService api, String token) async {
    try {
      await api.updateFcmToken(token);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    await _onMessageSub?.cancel();
  }
}
