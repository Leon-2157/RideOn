import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import '../screens/chat/call_screen.dart';
import '../widgets/incoming_call_dialog.dart';
import 'driver_push_service.dart';
import 'webrtc_call_service.dart';

/// Coordinates incoming VoIP calls for Mitra Driver across:
/// 1. Foreground FCM push messages (`INCOMING_CALL` from Store or Customer)
/// 2. Background / lock-screen CallKit actions (`FlutterCallkitIncoming.onEvent` & `activeCalls`)
/// 3. Active-order Firebase RTDB listeners (preventing duplicate dialogs)
class DriverCallManager {
  DriverCallManager._();
  static final DriverCallManager instance = DriverCallManager._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  StreamSubscription<RemoteMessage>? _fcmForegroundSub;
  StreamSubscription<CallEvent?>? _callkitEventSub;
  bool _initialized = false;
  String? _activeDialogOrderId;
  String? _activeCallScreenOrderId;

  /// Resolves display caller name based on role and available metadata.
  static String resolveCallerName({
    required String callerRole,
    String? rawCallerName,
    String? storeName,
    String? customerName,
  }) {
    final trimmedRaw = (rawCallerName ?? '').trim();
    if (trimmedRaw.isNotEmpty) return trimmedRaw;
    final role = callerRole.trim().toUpperCase();
    if (role == 'STORE' || role == 'MERCHANT') {
      final st = (storeName ?? '').trim();
      return st.isNotEmpty ? st : 'Mitra Toko RideOn';
    }
    final cust = (customerName ?? '').trim();
    return cust.isNotEmpty ? cust : 'Pelanggan RideOn';
  }

  /// Extracts normalized initials for avatars from a caller name.
  static String computeInitials(String name, {String callerRole = 'CUSTOMER'}) {
    final words =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    if (words.isNotEmpty) {
      final w = words.first;
      return w.substring(0, w.length.clamp(1, 2)).toUpperCase();
    }
    final role = callerRole.trim().toUpperCase();
    return (role == 'STORE' || role == 'MERCHANT') ? 'TK' : 'PL';
  }

  /// Initializes global listeners for foreground FCM and CallKit events.
  void init() {
    if (_initialized) return;
    _initialized = true;

    _fcmForegroundSub =
        DriverPushService.instance.foregroundMessages.listen((msg) {
      _handleForegroundPushData(msg.data);
    });

    try {
      _callkitEventSub = FlutterCallkitIncoming.onEvent.listen(
        (event) {
          if (event == null) return;
          _handleCallKitEvent(event);
        },
        onError: (_) {},
      );
    } catch (_) {}

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(checkPendingAcceptedCallKitCall());
    });
  }

  /// Checks if the app was launched/resumed by accepting a CallKit call while killed/backgrounded.
  Future<void> checkPendingAcceptedCallKitCall() async {
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final c in calls) {
        final extra = c.extra ?? const <String, dynamic>{};
        final orderId = (extra['order_id'] ?? c.id ?? '').toString().trim();
        if (orderId.isEmpty) continue;
        final accepted = extra['accepted'] == true;
        final callerName =
            (extra['caller_name'] ?? c.nameCaller ?? '').toString().trim();
        final callerRole =
            (extra['caller_role'] ?? 'CUSTOMER').toString().trim().toUpperCase();
        // On Android, an active CallKit entry when app opens from Accept or notification tap
        // can either be answered immediately if accepted, or shown as dialog if still ringing.
        if (accepted) {
          _openIncomingCallScreen(
            orderId: orderId,
            callerName: callerName,
            callerRole: callerRole,
          );
          return;
        }
        if (Firebase.apps.isNotEmpty) {
          _openIncomingCallFromRtdbIfStillRinging(
            orderId: orderId,
            fallbackName: callerName,
            fallbackRole: callerRole,
          );
          return;
        }
      }
    } catch (_) {}
  }

  Future<void> _openIncomingCallFromRtdbIfStillRinging({
    required String orderId,
    required String fallbackName,
    required String fallbackRole,
  }) async {
    try {
      // Wait briefly for NavigatorState on cold start.
      for (int i = 0; i < 10 && navigatorKey.currentContext == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      final ctx = navigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final name = resolveCallerName(
        callerRole: fallbackRole,
        rawCallerName: fallbackName,
      );
      await showIncomingCallDialogIfIdle(
        ctx,
        orderId: orderId,
        callerName: name,
        callerRole: fallbackRole,
      );
    } catch (_) {}
  }

  void _handleForegroundPushData(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString().toUpperCase();
    if (type != 'INCOMING_CALL') return;

    final action = (data['action'] ?? 'RING').toString().toUpperCase();
    final orderId = (data['order_id'] ?? data['room_id'] ?? '').toString().trim();
    if (orderId.isEmpty) return;

    if (action == 'END' || action == 'REJECTED') {
      try {
        unawaited(FlutterCallkitIncoming.endAllCalls());
      } catch (_) {}
      if (_activeDialogOrderId == orderId) {
        final nav = navigatorKey.currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
        }
        _activeDialogOrderId = null;
      }
      return;
    }

    final callerRole =
        (data['caller_role'] ?? 'CUSTOMER').toString().trim().toUpperCase();
    final callerName = resolveCallerName(
      callerRole: callerRole,
      rawCallerName: data['caller_name']?.toString(),
    );

    final ctx = navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      unawaited(
        showIncomingCallDialogIfIdle(
          ctx,
          orderId: orderId,
          callerName: callerName,
          callerRole: callerRole,
        ),
      );
    }
  }

  void _handleCallKitEvent(CallEvent event) {
    switch (event) {
      case CallEventActionCallAccept(callKitParams: final params):
        final orderId = _extractOrderId(params);
        if (orderId.isEmpty) return;
        final extra = params.extra ?? const <String, dynamic>{};
        final callerRole =
            (extra['caller_role'] ?? 'CUSTOMER').toString().trim().toUpperCase();
        final callerName = resolveCallerName(
          callerRole: callerRole,
          rawCallerName:
              (extra['caller_name'] ?? params.nameCaller ?? '').toString(),
        );
        _openIncomingCallScreen(
          orderId: orderId,
          callerName: callerName,
          callerRole: callerRole,
        );
        break;
      case CallEventActionCallDecline(callKitParams: final params):
        final orderId = _extractOrderId(params);
        if (orderId.isNotEmpty) {
          unawaited(WebRtcCallService().rejectCall(orderId: orderId));
        }
        break;
      case CallEventActionCallTimeout(id: final id):
        if (id.isNotEmpty) {
          unawaited(WebRtcCallService().rejectCall(orderId: id));
        }
        break;
      case CallEventActionCallEnded(callKitParams: final params):
        final orderId = _extractOrderId(params);
        if (orderId.isNotEmpty && _activeDialogOrderId == orderId) {
          final nav = navigatorKey.currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          }
          _activeDialogOrderId = null;
        }
        break;
      default:
        break;
    }
  }

  String _extractOrderId(CallKitParams params) {
    final extra = params.extra ?? const <String, dynamic>{};
    return (extra['order_id'] ?? params.id ?? '').toString().trim();
  }

  void _openIncomingCallScreen({
    required String orderId,
    required String callerName,
    required String callerRole,
  }) {
    if (_activeCallScreenOrderId == orderId) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    // Close incoming dialog if one was open.
    if (_activeDialogOrderId == orderId && nav.canPop()) {
      nav.pop();
      _activeDialogOrderId = null;
    }

    final resolvedName = resolveCallerName(
      callerRole: callerRole,
      rawCallerName: callerName,
    );
    final initials = computeInitials(resolvedName, callerRole: callerRole);

    nav.push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          customerName: resolvedName,
          avatarInitials: initials,
          orderId: orderId,
          isIncoming: true,
        ),
      ),
    );
  }

  /// Displays [showDriverIncomingCallDialog] unless a dialog or CallScreen is already open for [orderId].
  Future<void> showIncomingCallDialogIfIdle(
    BuildContext context, {
    required String orderId,
    required String callerName,
    String callerRole = 'CUSTOMER',
  }) async {
    if (!context.mounted || orderId.isEmpty) return;
    if (_activeDialogOrderId == orderId || _activeCallScreenOrderId == orderId) {
      return;
    }
    _activeDialogOrderId = orderId;
    try {
      await showDriverIncomingCallDialog(
        context,
        orderId: orderId,
        callerName: callerName,
        callerRole: callerRole,
      );
    } finally {
      if (_activeDialogOrderId == orderId) {
        _activeDialogOrderId = null;
      }
    }
  }

  void markCallScreenOpened(String? orderId) {
    final oid = (orderId ?? '').trim();
    if (oid.isNotEmpty) {
      _activeCallScreenOrderId = oid;
    }
  }

  void markCallScreenClosed(String? orderId) {
    final oid = (orderId ?? '').trim();
    if (oid.isEmpty || _activeCallScreenOrderId == oid) {
      _activeCallScreenOrderId = null;
    }
  }

  void dispose() {
    unawaited(_fcmForegroundSub?.cancel());
    unawaited(_callkitEventSub?.cancel());
    _initialized = false;
  }
}
