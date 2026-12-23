import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/customer_models.dart';
import 'customer_api_service.dart';
import 'customer_environment.dart';

typedef CallIdentity = ({
  String orderId,
  String? customerId,
  String driverId,
  String localRole,
});

enum CallPhase {
  preparing,
  ringing,
  answering,
  answered,
  rejected,
  ended,
  expired;

  bool get terminal => index >= rejected.index;
}

class OrderCallAttempt {
  final CallIdentity identity;
  final String id;
  final String callerRole;
  final CallPhase phase;
  final int createdAtMs;
  final int serverTimeMs;
  final DateTime expiresAt;
  final String? sdp;

  const OrderCallAttempt._({
    required this.identity,
    required this.id,
    required this.callerRole,
    required this.phase,
    required this.createdAtMs,
    required this.serverTimeMs,
    required this.expiresAt,
    this.sdp,
  });

  factory OrderCallAttempt.fromJson(
    Map<String, dynamic> data, {
    required CallIdentity expected,
    required DateTime receivedAt,
    Duration requestTime = Duration.zero,
    String? callId,
  }) {
    final customer = data['customer_id'];
    final id = data['call_id'];
    final caller = data['caller_role'];
    final created = data['created_at_ms'];
    final server = data['server_time_ms'];
    final expires = data['expires_at_ms'];
    final phase = CallPhase.values
        .where((value) => value.name.toUpperCase() == data['status'])
        .firstOrNull;
    if (data['order_id'] != expected.orderId ||
        data['driver_id'] != expected.driverId ||
        customer is! String ||
        customer.isEmpty ||
        (expected.customerId != null && customer != expected.customerId) ||
        id is! String ||
        !_attemptId.hasMatch(id) ||
        (callId != null && id != callId) ||
        (caller != 'CUSTOMER' && caller != 'DRIVER') ||
        phase == null ||
        created is! int ||
        server is! int ||
        expires is! int ||
        created <= 0 ||
        server < created ||
        expires <= server ||
        expires - created > const Duration(minutes: 7).inMilliseconds ||
        expires - server <= requestTime.inMilliseconds) {
      throw const FormatException('Invalid or stale call attempt');
    }
    final type = switch (phase) {
      CallPhase.answering when caller != expected.localRole => 'offer',
      CallPhase.answered when caller == expected.localRole => 'answer',
      _ => null,
    };
    final desc = data['description'];
    final sdp = desc is Map ? desc['sdp'] : null;
    if (type == null
        ? desc != null
        : (desc is! Map ||
              desc['type'] != type ||
              sdp is! String ||
              sdp.trim().isEmpty)) {
      throw const FormatException('Invalid call description');
    }
    return OrderCallAttempt._(
      identity: (
        orderId: expected.orderId,
        customerId: customer,
        driverId: expected.driverId,
        localRole: expected.localRole,
      ),
      id: id,
      callerRole: caller as String,
      phase: phase,
      createdAtMs: created,
      serverTimeMs: server,
      expiresAt: receivedAt.add(
        Duration(milliseconds: expires - server) - requestTime,
      ),
      sdp: sdp as String?,
    );
  }

  static final _attemptId = RegExp(r'^[a-f0-9]{32}$');
  static final orderId = RegExp(r'^[A-Za-z0-9_-]{1,36}$');

  bool matches(CallIdentity scope) =>
      identity.orderId == scope.orderId &&
      identity.driverId == scope.driverId &&
      identity.localRole == scope.localRole &&
      (scope.customerId == null || identity.customerId == scope.customerId);

  bool sameAttempt(OrderCallAttempt other) =>
      id == other.id &&
      identity == other.identity &&
      createdAtMs == other.createdAtMs &&
      callerRole == other.callerRole;

  bool get fresh => expiresAt.isAfter(DateTime.now());

  bool incomingFor(CallIdentity scope) =>
      matches(scope) &&
      fresh &&
      phase == CallPhase.ringing &&
      callerRole != scope.localRole;
}

abstract interface class CallSignaling {
  CallIdentity get identity;
  bool get isCurrent;
  Future<OrderCallAttempt?> read({String? callId});
  Future<OrderCallAttempt> write(String action, {String? callId, String? sdp});
}

class CustomerCallApi implements CallSignaling {
  CustomerCallApi._(this._api, this.identity)
    : _generation = _api.sessionGeneration;

  final CustomerApiService _api;
  final int _generation;
  @override
  final CallIdentity identity;

  static bool get configured =>
      CustomerEnvironment.qa && CustomerEnvironment.api.isNotEmpty;

  static bool _callable(CustomerOrder order) =>
      const {
        'FLEX_FOOD',
        'RIDE_MOTOR',
        'RIDE_MOBIL',
        'FLEX_SEND',
      }.contains(order.serviceType) &&
      const {
        'DRIVER_ASSIGNED',
        'DRIVER_AT_PICKUP',
        'IN_TRANSIT',
        'DELIVERED',
      }.contains(order.status);

  static CustomerCallApi? forOrder(String orderId) {
    final api = CustomerApiService();
    final order = api.activeOrder.value;
    if (!configured ||
        !api.hasSession ||
        order == null ||
        order.id != orderId ||
        !OrderCallAttempt.orderId.hasMatch(orderId) ||
        !_callable(order) ||
        order.customerId != api.cachedUserId ||
        order.driverId.isEmpty) {
      return null;
    }
    return CustomerCallApi._(api, (
      orderId: order.id,
      customerId: order.customerId,
      driverId: order.driverId,
      localRole: 'CUSTOMER',
    ));
  }

  @override
  bool get isCurrent {
    final order = _api.activeOrder.value;
    return _api.sessionGeneration == _generation &&
        _api.hasSession &&
        _api.cachedUserId == identity.customerId &&
        order != null &&
        order.id == identity.orderId &&
        order.customerId == identity.customerId &&
        order.driverId == identity.driverId &&
        _callable(order);
  }

  @override
  Future<OrderCallAttempt?> read({String? callId}) =>
      _request('GET', callId: callId);

  @override
  Future<OrderCallAttempt> write(
    String action, {
    String? callId,
    String? sdp,
  }) async {
    final attempt = await _request(
      'POST',
      callId: callId,
      body: {
        'action': action,
        'call_id': ?callId,
        if (sdp != null) 'description': {'type': action, 'sdp': sdp},
      },
    );
    if (attempt == null) throw const FormatException('Missing call attempt');
    return attempt;
  }

  Future<OrderCallAttempt?> _request(
    String method, {
    String? callId,
    Map<String, dynamic>? body,
  }) async {
    _checkScope();
    final watch = Stopwatch()..start();
    final override = _api.clientOverride;
    final client = override ?? http.Client();
    const base = CustomerEnvironment.api;
    Future<Map<String, dynamic>> send(http.Request request) => _sendJson(
      client,
      request,
    ).timeout(const Duration(seconds: 4) - watch.elapsed);
    try {
      // Verify the explicitly configured QA API before handing it a bearer token.
      final health = await send(
        http.Request('GET', Uri.parse('$base/v1/health')),
      );
      if (health['service'] != 'rideon-api' ||
          health['environment'] != 'qa' ||
          health['customer_auth_contract'] != 1 ||
          health['database'] != 'connected') {
        throw const FormatException('Call QA API not available');
      }
      _checkScope();
      final token = await _api.getToken();
      _checkScope();
      if (token == null || token.isEmpty) throw StateError('No call session');
      final uri = Uri.parse('$base/v1/orders/${identity.orderId}/call');
      final request = http.Request(
        method,
        method == 'GET' && callId != null
            ? uri.replace(queryParameters: {'call_id': callId})
            : uri,
      )..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }
      final data = await send(request);
      _checkScope();
      final raw = data['call'];
      if (raw == null &&
          data.containsKey('call') &&
          callId == null &&
          method == 'GET') {
        return null;
      }
      return OrderCallAttempt.fromJson(
        raw as Map<String, dynamic>,
        expected: identity,
        callId: callId,
        receivedAt: DateTime.now(),
        requestTime: watch.elapsed,
      );
    } finally {
      if (override == null) client.close();
    }
  }

  void _checkScope() {
    if (!isCurrent) throw StateError('Call order or session changed');
  }
}

Future<Map<String, dynamic>> _sendJson(
  http.Client client,
  http.Request request,
) async {
  final response = await client.send(request..followRedirects = false);
  if (response.statusCode != 200) {
    throw StateError('Call API HTTP ${response.statusCode}');
  }
  final bytes = <int>[];
  await for (final chunk in response.stream) {
    if (bytes.length + chunk.length > 32 * 1024) {
      throw const FormatException('Call response too large');
    }
    bytes.addAll(chunk);
  }
  return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

/// Foreground discovery only. Closing the watcher invalidates in-flight reads.
class CallRingWatcher {
  CallRingWatcher(this._signaling, this._onRing) {
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_poll()),
    );
    unawaited(_poll());
  }

  final CallSignaling _signaling;
  final void Function(OrderCallAttempt?) _onRing;
  late final Timer _timer;
  bool _closed = false;
  bool _reading = false;
  OrderCallAttempt? _ring;

  Future<void> _poll() async {
    if (_closed) return;
    if (!_signaling.isCurrent) {
      close();
      _publish(null);
      return;
    }
    if (_ring?.fresh == false) _publish(null);
    if (_reading) return;
    _reading = true;
    OrderCallAttempt? attempt;
    try {
      attempt = await _signaling.read();
    } catch (_) {
      // Close the prompt when the server can no longer confirm the ring.
    } finally {
      _reading = false;
    }
    if (_closed) return;
    _publish(
      _signaling.isCurrent && attempt?.incomingFor(_signaling.identity) == true
          ? attempt
          : null,
    );
  }

  void _publish(OrderCallAttempt? ring) {
    _ring = ring;
    _onRing(ring);
  }

  void close() {
    _closed = true;
    _timer.cancel();
  }
}
