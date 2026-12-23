import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/order_tracking_state.dart';
import 'package:rideon/core/widgets/order_account_guard.dart';

/// Scope a screen's requests to the session that opened it, even on re-login.
class OrderSession {
  final _generation = CustomerApiService().sessionGeneration;

  bool get current => CustomerApiService().sessionGeneration == _generation;
  bool get signedIn => current && CustomerApiService().hasSession;

  static bool validId(String? id) =>
      id != null && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id);

  bool accepts(CustomerOrder order) =>
      signedIn &&
      validId(order.id) &&
      (order.customerId.isEmpty ||
          order.customerId == CustomerApiService().cachedUserId);
}

/// The persistent intent belongs to the API. This lock also covers the account
/// dialog and the time before the first create response supplies an ID.
mixin OrderFlow<T extends StatefulWidget> on State<T> {
  final orderSession = OrderSession();
  String? activeOrderId;
  bool orderBusy = false;
  int orderGeneration = 0;
  int _read = 0;
  late final AppLifecycleListener _lifecycle;
  final tracking = OrderTrackingState();
  Timer? _trackingPoll;
  Timer? _gpsExpiry;
  StreamSubscription<DatabaseEvent>? _trackingHints;
  int? _pendingPoll;
  bool _trackingForeground = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _trackingForeground = true;
        final id = activeOrderId;
        if (id != null && !orderBusy) refreshOrder(id);
      },
      onPause: () {
        _trackingForeground = false;
        _gpsExpiry?.cancel();
        if (mounted) setState(() => tracking.fix = null);
      },
    );
    CustomerApiService().sessionChanges.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_onSessionChanged);
    stopOrderTracking();
    _lifecycle.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (orderSession.current) return;
    orderGeneration++;
    stopOrderTracking();
    if (mounted) setState(() {});
  }

  void stopOrderTracking() {
    _trackingPoll?.cancel();
    _trackingPoll = null;
    unawaited(_trackingHints?.cancel());
    _trackingHints = null;
    _gpsExpiry?.cancel();
    tracking.bind(null);
    tracking.fix = null;
    tracking.unreachable = false;
  }

  void watchLiveOrder(String id) {
    stopOrderTracking();
    final generation = orderGeneration;
    final customer = CustomerApiService().cachedUserId;
    Future<void> poll() async {
      if (!_trackingForeground ||
          !watching(id, generation) ||
          orderBusy ||
          _pendingPoll == generation) {
        return;
      }
      _pendingPoll = generation;
      try {
        await refreshOrder(id);
      } finally {
        if (_pendingPoll == generation) _pendingPoll = null;
      }
    }

    // The first read also covers tracking started while the create action is busy.
    unawaited(refreshOrder(id));
    _trackingPoll = Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(poll()),
    );
    if (!CustomerEnvironment.firebase ||
        !const bool.fromEnvironment('ENABLE_SCOPED_ORDER_HINTS') ||
        customer == null ||
        Firebase.apps.isEmpty) {
      return;
    }
    try {
      // Requires scoped RTDB rules and verified mapping to the REST account.
      if (FirebaseAuth.instance.currentUser?.uid != customer) return;
      _trackingHints = FirebaseDatabase.instance
          .ref('order_tracking_hints/$customer/$id')
          .onValue
          .listen((event) {
            if (watching(id, generation) &&
                tracking.wakeFor(
                  event.snapshot.value,
                  customer,
                  id,
                  DateTime.now(),
                )) {
              unawaited(poll());
            }
          }, onError: (Object _) {});
    } catch (_) {
      // An unavailable hint channel leaves authenticated polling in place.
    }
  }

  Future<void> _refreshDriverFix(
    CustomerOrder order,
    int generation,
    int read,
  ) async {
    if (_trackingPoll == null ||
        !_trackingForeground ||
        !OrderTrackingState.locationAllowed(order) ||
        order.driverId.isEmpty ||
        order.orderVersion < 1) {
      return;
    }
    bool current() =>
        _trackingPoll != null &&
        _trackingForeground &&
        watching(order.id, generation) &&
        read == _read;
    final api = CustomerApiService();
    final owner = api.cachedUserId;
    if (owner == null || order.customerId != owner || !current()) return;
    final clock = Stopwatch()..start();
    try {
      final data = await api.getOrderTracking(order.id);
      if (!current()) return;
      final remaining = tracking.accept(data, owner, clock.elapsed);
      if (remaining == null) {
        // Driver, status or version can change between the two REST reads.
        setState(() => tracking.fix = null);
        return;
      }
      _gpsExpiry?.cancel();
      if (remaining > Duration.zero) {
        _gpsExpiry = Timer(remaining, () {
          if (watching(order.id, generation)) {
            setState(() {
              tracking.fix = null;
              tracking.expired = true;
            });
          }
        });
      }
      setState(() {});
    } catch (_) {
      if (current()) {
        setState(() {
          tracking.fix = null;
          tracking.unreachable = true;
        });
      }
    }
  }

  bool get orderScreenActive =>
      mounted &&
      orderSession.current &&
      (ModalRoute.of(context)?.isActive ?? true);

  bool watching(String id, int generation) =>
      orderScreenActive &&
      orderSession.signedIn &&
      activeOrderId == id &&
      generation == orderGeneration;

  void invalidateReads() => _read++;

  void clearOrder() {
    orderGeneration++;
    activeOrderId = null;
  }

  void showOrderMessage(String text, {VoidCallback? retry}) {
    if (!orderScreenActive) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: retry == null
              ? null
              : SnackBarAction(label: 'Cek ulang', onPressed: retry),
        ),
      );
  }

  Future<void> submitOrder(Future<void> Function() submit) async {
    if (orderBusy || !orderScreenActive) return;
    setState(() => orderBusy = true);
    try {
      if (!await ensureAccountReadyForOrder(context) ||
          !orderScreenActive ||
          !orderSession.signedIn) {
        return;
      }
      await submit();
    } catch (e) {
      if (!orderScreenActive) return;
      final generation = orderGeneration;
      final message = e is CustomerApiException
          ? e.message
          : 'Periksa koneksi dan status di Aktivitas.';
      showOrderMessage(
        'Pesanan belum terkonfirmasi. $message',
        retry: () async {
          if (!orderScreenActive ||
              !orderSession.signedIn ||
              orderBusy ||
              generation != orderGeneration) {
            return;
          }
          // Recovery is account-wide. Never attach a different order to this cart.
          try {
            final existing = await CustomerApiService().recoverActiveOrder();
            if (!orderScreenActive ||
                generation != orderGeneration ||
                orderBusy) {
              return;
            }
            showOrderMessage(
              existing != null && orderSession.accepts(existing)
                  ? 'Pesanan ${existing.orderCode.isEmpty ? existing.id : existing.orderCode} masih aktif. Buka Aktivitas untuk melanjutkan.'
                  : 'Belum ada pesanan aktif. Periksa Aktivitas sebelum memesan lagi.',
            );
          } catch (_) {
            if (generation == orderGeneration) {
              showOrderMessage('Status belum diketahui. Periksa Aktivitas.');
            }
          }
        },
      );
    } finally {
      if (mounted) setState(() => orderBusy = false);
    }
  }

  bool bindOrder(CustomerOrder order) {
    if (!orderScreenActive) return false;
    if (!orderSession.accepts(order) || !order.isActive) {
      throw CustomerApiException('Pesanan tidak valid. Periksa Aktivitas.');
    }
    orderGeneration++;
    activeOrderId = order.id;
    return true;
  }

  void applyOrderSnapshot(CustomerOrder order);
  void onOrderCancelled();

  Future<void> refreshOrder(String id, {bool afterCancel = false}) async {
    final generation = orderGeneration;
    if (!watching(id, generation)) return;
    final read = ++_read;
    CustomerOrder? order;
    try {
      order = await CustomerApiService().getOrder(id);
    } catch (_) {
      // A failed read is not evidence that the order has gone away.
    }
    if (!watching(id, generation) || read != _read) return;
    if (order != null && orderSession.accepts(order) && order.id == id) {
      tracking.bind(order);
      tracking.unreachable = false;
      if (order.status.toUpperCase() == 'CANCELLED') {
        onOrderCancelled();
        return;
      }
      applyOrderSnapshot(order);
      if (order.isTerminal) stopOrderTracking();
      if (!afterCancel) await _refreshDriverFix(order, generation, read);
    } else if (_trackingPoll != null) {
      setState(() {
        tracking.fix = null;
        tracking.unreachable = true;
      });
    }
    if (afterCancel) _offerRecheck(id, generation);
  }

  void _offerRecheck(String id, int generation) {
    showOrderMessage(
      'Pembatalan belum dikonfirmasi. Periksa status pesanan.',
      retry: () {
        if (watching(id, generation)) refreshOrder(id, afterCancel: true);
      },
    );
  }

  Future<void> cancelActiveOrder(String reason) async {
    final id = activeOrderId;
    final generation = orderGeneration;
    if (orderBusy || id == null || !watching(id, generation)) return;
    setState(() => orderBusy = true);
    invalidateReads();
    final api = CustomerApiService();
    try {
      await api.cancelOrder(id, reason: reason);
      if (watching(id, generation)) onOrderCancelled();
    } catch (_) {
      if (!watching(id, generation)) return;
      // cancelOrder already reconciles an ambiguous PATCH with a detail GET.
      final latest = api.latestOrder(id);
      if (latest != null && orderSession.accepts(latest)) {
        applyOrderSnapshot(latest);
      }
      _offerRecheck(id, generation);
    } finally {
      if (mounted) setState(() => orderBusy = false);
    }
  }
}
