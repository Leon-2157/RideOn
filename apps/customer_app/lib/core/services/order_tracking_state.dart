import '../models/customer_models.dart';

class DriverFix {
  const DriverFix(this.lat, this.lng, this.observedAt);

  final double lat;
  final double lng;
  final DateTime observedAt;
}

/// A scoped cache for presentation only. It cannot change business state.
class OrderTrackingState {
  CustomerOrder? _order;
  DateTime? _serverTime;
  DateTime? _hintTime;
  DriverFix? fix;
  bool unreachable = false;
  bool expired = false;

  bool get assigned => _order?.driverId.isNotEmpty == true;

  static bool locationAllowed(CustomerOrder order) => const {
    'DRIVER_ASSIGNED',
    'DRIVER_AT_PICKUP',
    'IN_TRANSIT',
  }.contains(order.status);

  void bind(CustomerOrder? order) {
    final previous = _order;
    if (previous?.id != order?.id ||
        previous?.customerId != order?.customerId ||
        previous?.driverId != order?.driverId ||
        previous?.orderVersion != order?.orderVersion ||
        previous?.status != order?.status) {
      fix = null;
      expired = false;
      _serverTime = null;
      _hintTime = null;
    }
    _order = order;
  }

  bool wakeFor(Object? raw, String account, String orderId, DateTime now) {
    if (raw is! Map ||
        raw['customer_id'] != account ||
        raw['order_id'] != orderId ||
        raw['driver_id'] is! String ||
        raw['order_version'] is! int ||
        raw['emitted_at'] is! int) {
      return false;
    }
    final version = raw['order_version'] as int;
    final stamp = raw['emitted_at'] as int;
    if (stamp < now.millisecondsSinceEpoch - 120000 ||
        stamp > now.millisecondsSinceEpoch + 10000) {
      return false;
    }
    final emitted = DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true);
    final order = _order;
    if (version < 1 ||
        (order != null &&
            (version < order.orderVersion ||
                (version == order.orderVersion &&
                    raw['driver_id'] != order.driverId))) ||
        (_hintTime != null && !emitted.isAfter(_hintTime!))) {
      return false;
    }
    _hintTime = emitted;
    return true;
  }

  /// `null` means obsolete/mismatched; zero means a valid response without a live fix.
  Duration? accept(Map<String, dynamic> data, String owner, Duration elapsed) {
    final order = _order;
    final time = _stamp(data['server_time']);
    if (order == null ||
        !locationAllowed(order) ||
        order.customerId != owner ||
        !assigned ||
        order.orderVersion < 1 ||
        data['order_id'] != order.id ||
        data['customer_id'] != owner ||
        data['driver_id'] != order.driverId ||
        data['order_version'] != order.orderVersion ||
        data['status'] != order.status ||
        time == null ||
        (_serverTime != null && time.isBefore(_serverTime!))) {
      return null;
    }
    _serverTime = time;
    expired = data['location_status'] == 'STALE';
    final location = data['location'];
    final presenceExpiry = _stamp(data['presence_expires_at']);
    final observed = location is Map ? _stamp(location['observed_at']) : null;
    final expires = location is Map ? _stamp(location['expires_at']) : null;
    final lat = location is Map ? location['lat'] : null;
    final lng = location is Map ? location['lng'] : null;
    unreachable = false;
    if (data['presence'] != 'ONLINE' ||
        presenceExpiry == null ||
        observed == null ||
        expires == null ||
        observed.isAfter(time) ||
        time.difference(observed) >= const Duration(minutes: 2) ||
        lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        (lat == 0 && lng == 0)) {
      fix = null;
      return Duration.zero;
    }
    final gpsExpiry = observed.add(const Duration(minutes: 2));
    final deadline = [
      presenceExpiry,
      expires,
      gpsExpiry,
    ].reduce((a, b) => a.isBefore(b) ? a : b);
    final remaining = deadline.difference(time) - elapsed;
    fix = remaining > Duration.zero
        ? DriverFix(lat.toDouble(), lng.toDouble(), observed)
        : null;
    expired = fix == null;
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  static DateTime? _stamp(Object? value) {
    final date = value is String ? DateTime.tryParse(value) : null;
    return date?.isUtc == true ? date : null;
  }
}
