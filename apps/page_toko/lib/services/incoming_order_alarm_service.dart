import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Pure-Dart continuous incoming order alert loop for Mitra Toko.
/// Repeats system alert sound & heavy haptic vibration until orders are
/// accepted/rejected or muted by the merchant.
class IncomingOrderAlarmService {
  IncomingOrderAlarmService._();
  static final IncomingOrderAlarmService instance = IncomingOrderAlarmService._();

  final ValueNotifier<bool> isRinging = ValueNotifier<bool>(false);
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);
  Timer? _loopTimer;
  Set<String> _mutedOrderIds = <String>{};

  void syncPendingOrders(Iterable<String> pendingOrderIds) {
    final ids = pendingOrderIds.where((e) => e.trim().isNotEmpty).toSet();
    pendingCount.value = ids.length;
    if (ids.isEmpty) {
      _mutedOrderIds.clear();
      _stopLoop();
      return;
    }

    // Prune muted IDs that are no longer pending.
    _mutedOrderIds = _mutedOrderIds.intersection(ids);
    final hasUnmuted = ids.any((id) => !_mutedOrderIds.contains(id));
    if (hasUnmuted) {
      _startLoop();
    } else {
      _stopLoop();
    }
  }

  void muteCurrentBatch(Iterable<String> currentOrderIds) {
    _mutedOrderIds.addAll(currentOrderIds.where((e) => e.trim().isNotEmpty));
    _stopLoop();
  }

  void _startLoop() {
    if (_loopTimer != null) return;
    isRinging.value = true;
    unawaited(_pulseOnce());
    _loopTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      unawaited(_pulseOnce());
    });
  }

  Future<void> _pulseOnce() async {
    try {
      await SystemSound.play(SystemSoundType.alert);
    } catch (_) {}
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  void _stopLoop() {
    _loopTimer?.cancel();
    _loopTimer = null;
    if (isRinging.value) {
      isRinging.value = false;
    }
  }

  void dispose() {
    _stopLoop();
  }
}
