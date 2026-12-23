import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_call_api.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';

import 'voice_call_overlay.dart';

/// Mount once in the authenticated app shell (outside individual tabs).
/// Use the same navigator key as MaterialApp to present over any foreground tab.
class CustomerCallForegroundHost extends StatefulWidget {
  const CustomerCallForegroundHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  }) : _testOrders = null,
       _testSignaling = null;

  @visibleForTesting
  const CustomerCallForegroundHost.forTest({
    super.key,
    required this.navigatorKey,
    required this.child,
    required ValueListenable<CustomerOrder?> activeOrder,
    required CallSignaling? Function(CustomerOrder) signalingForOrder,
  }) : _testOrders = activeOrder,
       _testSignaling = signalingForOrder;

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final ValueListenable<CustomerOrder?>? _testOrders;
  final CallSignaling? Function(CustomerOrder)? _testSignaling;

  @override
  State<CustomerCallForegroundHost> createState() =>
      _CustomerCallForegroundHostState();
}

class _CustomerCallForegroundHostState extends State<CustomerCallForegroundHost>
    with WidgetsBindingObserver {
  final _api = CustomerApiService();
  late final ValueListenable<CustomerOrder?> _orders;
  bool get _test => kDebugMode && widget._testOrders != null;
  bool get _enabled => _test || WebRtcCallService.available;
  bool _foreground = false;
  bool _refreshing = false;
  Timer? _refreshTimer;
  CallSignaling? _signaling;
  CallRingWatcher? _watch;
  OrderCallAttempt? _promptAttempt;
  DialogRoute<bool>? _prompt;
  String? _lastShown;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    _orders = _test ? widget._testOrders! : _api.activeOrder;
    _orders.addListener(_syncScope);
    if (!_test) _api.privateMediaContext.addListener(_syncScope);
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _foreground) _resume();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_foreground == resumed) return;
    _foreground = resumed;
    if (resumed) {
      _resume();
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _stopWatching();
    }
  }

  void _resume() {
    _syncScope();
    if (_test || _refreshTimer != null) return;
    unawaited(_refreshOrder());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => unawaited(_refreshOrder()),
    );
  }

  Future<void> _refreshOrder() async {
    if (!_foreground || _refreshing || !_api.hasSession) return;
    _refreshing = true;
    try {
      // Tracking tabs may be unmounted while the order is being assigned.
      final active = _orders.value;
      if (active == null) {
        await _api.recoverActiveOrder();
      } else {
        await _api.getOrder(active.id);
      }
    } catch (_) {
      // Neither a transport failure nor old order details can authorize a ring.
    } finally {
      _refreshing = false;
    }
  }

  void _syncScope() {
    if (!_foreground) return;
    final order = _orders.value;
    final current = _signaling;
    if (current?.isCurrent == true &&
        order?.isActive == true &&
        current!.identity.orderId == order!.id &&
        current.identity.driverId == order.driverId &&
        current.identity.customerId == order.customerId) {
      return;
    }
    _stopWatching();
    if (order == null || !order.isActive) return;
    final signaling = _test
        ? widget._testSignaling!(order)
        : CustomerCallApi.forOrder(order.id);
    if (signaling == null) return;
    _signaling = signaling;
    _watch = CallRingWatcher(
      signaling,
      (attempt) => unawaited(_onRing(signaling, attempt)),
    );
  }

  Future<void> _onRing(
    CallSignaling signaling,
    OrderCallAttempt? attempt,
  ) async {
    if (_signaling != signaling) return;
    if (!_current(signaling)) return _clearPrompt();
    final showing = _promptAttempt;
    if (showing != null && attempt?.sameAttempt(showing) == true) return;
    _clearPrompt();
    if (attempt == null ||
        attempt.id == _lastShown ||
        !attempt.incomingFor(signaling.identity)) {
      return;
    }
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null || !navigator.mounted) return;
    final order = _orders.value!;
    final name = order.driverName.isEmpty ? 'Driver Anda' : order.driverName;
    final route = DialogRoute<bool>(
      context: navigator.context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Panggilan suara masuk'),
        content: Text('$name memanggil melalui aplikasi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Terima'),
          ),
        ],
      ),
    );
    _lastShown = attempt.id;
    _prompt = route;
    _promptAttempt = attempt;
    final accepted = await navigator.push(route);
    if (_prompt != route) return;
    _prompt = null;
    _promptAttempt = null;
    if (!_current(signaling) ||
        !attempt.incomingFor(signaling.identity) ||
        accepted == null) {
      return;
    }
    if (!accepted) {
      try {
        await signaling.write('reject', callId: attempt.id);
      } catch (_) {
        // The prompt closes immediately; the server may already have ended it.
      }
      return;
    }
    if (navigator.mounted) {
      await navigator.push<void>(
        RawDialogRoute<void>(
          barrierDismissible: true,
          barrierLabel: 'Panggilan suara',
          pageBuilder: (_, _, _) => VoiceCallOverlay(
            orderId: order.id,
            peerName: name,
            peerAvatarUrl: order.driverAvatarUrl,
            isIncoming: true,
            incomingAttempt: attempt,
            signaling: signaling,
          ),
        ),
      );
    }
  }

  bool _current(CallSignaling signaling) =>
      mounted && _foreground && _signaling == signaling && signaling.isCurrent;

  void _clearPrompt() {
    final route = _prompt;
    _prompt = null;
    _promptAttempt = null;
    if (route == null || !route.isActive) return;
    // Do not pop whichever screen happens to be on top or mutate a navigator
    // while its parent is rebuilding/disposal.
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (route.isActive && route.navigator?.mounted == true) {
        route.navigator!.removeRoute(route);
      }
    });
    binding.ensureVisualUpdate();
  }

  void _stopWatching() {
    _signaling = null;
    _watch?.close();
    _watch = null;
    _clearPrompt();
  }

  @override
  void dispose() {
    if (_enabled) {
      WidgetsBinding.instance.removeObserver(this);
      _orders.removeListener(_syncScope);
      if (!_test) _api.privateMediaContext.removeListener(_syncScope);
      _refreshTimer?.cancel();
      _stopWatching();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
