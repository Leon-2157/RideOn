import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/customer_models.dart';
import 'customer_api_service.dart';
import 'customer_environment.dart';

abstract interface class CustomerPushPlatform {
  Stream<String> get tokenChanges;
  Stream<Map<String, dynamic>> get foregroundMessages;
  Stream<Map<String, dynamic>> get openedMessages;
  Future<Map<String, dynamic>?> initialMessage();
  Future<bool> permission({required bool prompt});
  Future<String?> token();
}

class _FirebasePushPlatform implements CustomerPushPlatform {
  @override
  Stream<String> get tokenChanges => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Stream<Map<String, dynamic>> get foregroundMessages =>
      FirebaseMessaging.onMessage.map((message) => message.data);

  @override
  Stream<Map<String, dynamic>> get openedMessages =>
      FirebaseMessaging.onMessageOpenedApp.map((message) => message.data);

  @override
  Future<Map<String, dynamic>?> initialMessage() async =>
      (await FirebaseMessaging.instance.getInitialMessage())?.data;

  @override
  Future<bool> permission({required bool prompt}) async {
    final messaging = FirebaseMessaging.instance;
    final settings = prompt
        ? await messaging.requestPermission()
        : await messaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> token() => FirebaseMessaging.instance.getToken();
}

enum CustomerPushRegistration {
  inactive,
  permissionDenied,
  awaitingToken,
  awaitingServer,
  registered,
}

typedef CustomerPushRoute = ({String orderId, int generation});
typedef _Presenter = ({
  ValueChanged<CustomerPushRoute> foreground,
  ValueChanged<CustomerOrder> open,
});

class CustomerPushService with WidgetsBindingObserver {
  CustomerPushService._(this._platform, this._retryDelays);
  factory CustomerPushService() => instance;

  @visibleForTesting
  CustomerPushService.forTest(
    CustomerPushPlatform platform, {
    List<Duration> retryDelays = _defaultRetryDelays,
  }) : this._(platform, retryDelays);

  static const _defaultRetryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 10),
  ];
  static final instance = CustomerPushService._(
    CustomerEnvironment.firebase ? _FirebasePushPlatform() : null,
    _defaultRetryDelays,
  );
  static final _orderId = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  );
  static const _deviceStorageKey =
      'customer_push_device:${CustomerEnvironment.name}:${CustomerEnvironment.api}';

  final CustomerPushPlatform? _platform;
  final List<Duration> _retryDelays;
  final _api = CustomerApiService();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  bool _started = false;
  bool _askedPermission = false;
  bool? _allowed;
  bool _needsRevoke = true;
  bool _provisioned = false;
  String? _token;
  String? _registeredToken;
  int? _registrationRevision;
  bool _loadedDevice = false;
  _PushDevice? _device;

  bool _busy = false;
  bool _queued = false;
  int _epoch = 0;
  int _retryIndex = 0;
  Timer? _retry;
  VoidCallback? _interrupt;

  _Presenter? _presenter;
  CustomerPushRoute? _pendingTap;
  CustomerPushRoute? _opening;
  CustomerPushRoute? _pendingForeground;
  int _tapRead = 0;
  int _foregroundRead = 0;

  CustomerPushRegistration get registration {
    if (!_started || !_api.hasSession) return CustomerPushRegistration.inactive;
    if (_allowed == false) return CustomerPushRegistration.permissionDenied;
    if (_token == null) return CustomerPushRegistration.awaitingToken;
    return _registeredToken == _token
        ? CustomerPushRegistration.registered
        : CustomerPushRegistration.awaitingServer;
  }

  // Older entry points kick the same revisioned registration worker.
  // The return value is only an already-registered token, not a readiness signal.
  Future<String?> initAndSync({CustomerApiService? api}) async {
    if (api != null && !identical(api, _api)) return null;
    if (_started) {
      recover();
    } else {
      start();
    }
    return registration == CustomerPushRegistration.registered
        ? _registeredToken
        : null;
  }

  Future<String?> initAndRegister({CustomerApiService? api}) =>
      initAndSync(api: api);

  void start() {
    final platform = _platform;
    if (_started || platform == null) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _api.sessionChanges.addListener(_sessionChanged);
    // Stream subscriptions must survive a failed permission, getToken, or REST call.
    _subscriptions.addAll([
      platform.tokenChanges.listen(_tokenChanged, onError: (Object _) {}),
      platform.foregroundMessages.listen(
        (data) =>
            _receive(data, tap: false, generation: _api.sessionGeneration),
        onError: (Object _) {},
      ),
      platform.openedMessages.listen(
        (data) => _receive(data, tap: true, generation: _api.sessionGeneration),
        onError: (Object _) {},
      ),
    ]);
    _sessionChanged();
    unawaited(
      _readInitial(platform, _api.hasSession ? _api.sessionGeneration : null),
    );
  }

  @visibleForTesting
  void stop() {
    if (!_started) return;
    _started = false;
    _supersede();
    _queued = false;
    _retry?.cancel();
    _api.sessionChanges.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _clearRoutes();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) recover();
  }

  /// A resumed app (or a caller that knows connectivity recovered) re-arms a
  /// bounded burst; the timer never spins indefinitely while offline.
  void recover() {
    _retryIndex = 0;
    _schedule();
  }

  void _sessionChanged() {
    _supersede();
    _allowed = null;
    _needsRevoke = true;
    _token = null;
    _registeredToken = null;
    _registrationRevision = null;
    _clearRoutes();
    recover();
  }

  void _tokenChanged(String raw) {
    final next = raw.trim();
    if (!_api.hasSession ||
        _allowed == false ||
        next.isEmpty ||
        next == _token) {
      return;
    }
    // Keep a permission prompt in flight if Firebase emits its token first.
    if (_allowed != null) _supersede();
    _token = next;
    _registeredToken = null;
    _registrationRevision = null;
    recover();
  }

  bool _current(int epoch) => _started && epoch == _epoch;

  void _supersede() {
    _epoch++;
    _interrupt?.call();
    _interrupt = null;
  }

  // Detach from old platform/HTTP futures promptly. They may still complete;
  // storage writes remain serialized and the server fences late requests.
  Future<T> _interruptible<T>(Future<T> pending) async {
    final interruption = Completer<T>();
    _interrupt = () =>
        interruption.completeError(StateError('Push work superseded'));
    try {
      return await Future.any([pending, interruption.future]);
    } finally {
      _interrupt = null;
    }
  }

  void _schedule() {
    if (!_started) return;
    _retry?.cancel();
    _queued = true;
    if (!_busy) unawaited(_drain());
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (_started && _queued) {
        _queued = false;
        final epoch = _epoch;
        try {
          await _sync(epoch);
          if (_current(epoch)) _retryIndex = 0;
        } catch (error) {
          if (_current(epoch) &&
              !_queued &&
              _retryIndex < _retryDelays.length &&
              _isRetryable(error)) {
            _retry = Timer(_retryDelays[_retryIndex++], _schedule);
          }
        }
      }
    } finally {
      _busy = false;
    }
  }

  bool _isRetryable(Object error) {
    final status = error is CustomerApiException ? error.statusCode : null;
    return status == null || status == 408 || status == 429 || status >= 500;
  }

  Future<void> _sync(int epoch) async {
    try {
      if (_api.hasSession) {
        final prompt = !_askedPermission;
        _askedPermission = true;
        final allowed = await _interruptible(
          _platform!
              .permission(prompt: prompt)
              .timeout(const Duration(seconds: 30)),
        );
        if (!_current(epoch)) return;
        _allowed = allowed;
        if (allowed) {
          _deliverRoutes();
        } else {
          _clearRoutes();
          _token = null;
          _registeredToken = null;
          _registrationRevision = null;
          _needsRevoke = true;
        }
      }
    } finally {
      // Permission and token acquisition are not prerequisites for cleanup.
      if (_current(epoch) && _needsRevoke) {
        await _revoke(epoch);
        if (_current(epoch)) _needsRevoke = false;
      }
    }
    if (!_current(epoch) || !_api.hasSession || _allowed != true) return;

    if (_token == null) {
      final next = (await _interruptible(
        _platform!.token().timeout(const Duration(seconds: 10)),
      ))?.trim();
      if (!_current(epoch)) return;
      if (next == null || next.isEmpty) {
        throw StateError('Push token unavailable');
      }
      _token = next;
    }
    final token = _token!;
    if (_registeredToken == token) return;
    final device = _device ?? _PushDevice.create();
    if (!_provisioned) {
      // Only an authenticated POST can allocate a row. Revocation can safely
      // update that row without a bearer, even when a PUT is still in flight.
      if (_device == null) await _persistDevice(device);
      if (!_current(epoch)) return;
      await _interruptible(_api.provisionPushDevice(device.key));
      if (!_current(epoch)) return;
      _provisioned = true;
    }
    if (_registrationRevision == null) {
      final next = device.next(_PushPhase.binding);
      // Journal before sending the PUT: losing its response cannot lose its fence.
      await _persistDevice(next);
      if (!_current(epoch)) return;
      _registrationRevision = next.revision;
    }
    try {
      await _interruptible(
        _api.registerPushDevice(device.key, _registrationRevision!, token),
      );
    } on CustomerApiException catch (e) {
      if (_current(epoch) && e.statusCode == 404) {
        _provisioned = false;
        throw StateError('Push device needs provisioning');
      }
      rethrow;
    }
    if (_current(epoch)) _registeredToken = token;
  }

  Future<void> _revoke(int epoch) async {
    if (!_loadedDevice) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceStorageKey);
      _device = raw == null ? null : _PushDevice.decode(raw);
      _loadedDevice = true;
    }
    var device = _device;
    if (device == null || device.phase == _PushPhase.idle || !_current(epoch)) {
      return;
    }
    if (device.phase == _PushPhase.binding) {
      device = device.next(_PushPhase.revoking);
      await _persistDevice(device);
      if (!_current(epoch)) return;
    }
    await _interruptible(_api.revokePushDevice(device.key, device.revision));
    if (_current(epoch)) {
      await _persistDevice(
        _PushDevice(device.key, device.revision, _PushPhase.idle),
      );
    }
  }

  Future<void> _persistDevice(_PushDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_deviceStorageKey, device.encode())) {
      throw StateError('Push device state not saved');
    }
    _device = device;
  }

  /// The tap inbox retains only the latest route until MainScreen is mounted.
  VoidCallback attach({
    required ValueChanged<CustomerPushRoute> onForeground,
    required ValueChanged<CustomerOrder> onOpen,
  }) {
    final presenter = (foreground: onForeground, open: onOpen);
    _presenter = presenter;
    _deliverRoutes();
    return () {
      if (presenter == _presenter) _presenter = null;
    };
  }

  Future<void> _readInitial(
    CustomerPushPlatform platform,
    int? generation,
  ) async {
    try {
      final data = await platform.initialMessage();
      if (data != null && generation != null) {
        _receive(data, tap: true, generation: generation);
      }
    } catch (_) {
      // A missing launch message must not affect stream delivery or registration.
    }
  }

  void _clearRoutes() {
    _pendingTap = _opening = _pendingForeground = null;
    _tapRead++;
    _foregroundRead++;
  }

  void _receive(
    Map<String, dynamic> data, {
    required bool tap,
    required int generation,
  }) {
    final id = data['order_id'];
    if (data['type'] != 'order_update' ||
        id is! String ||
        id.length != 36 ||
        !_orderId.hasMatch(id)) {
      return;
    }
    final route = (orderId: id, generation: generation);
    if (!_canRead(route)) return;
    if (tap) {
      open(route);
    } else {
      _pendingForeground = route;
      _deliverRoutes();
    }
  }

  bool _canRead(CustomerPushRoute route) =>
      _started &&
      _allowed != false &&
      _api.hasSession &&
      route.generation == _api.sessionGeneration;

  /// A foreground action goes through the same fresh read as an OS tap.
  void open(CustomerPushRoute route) {
    if (!_canRead(route) || route == _opening) return;
    _pendingTap = route;
    _deliverRoutes();
  }

  void _deliverRoutes() {
    if (_presenter == null || _allowed != true) return;
    final tap = _pendingTap;
    final foreground = _pendingForeground;
    _pendingTap = _pendingForeground = null;
    if (tap != null) {
      _opening = tap;
      _foregroundRead++;
      unawaited(_readRoute(tap, ++_tapRead, tap: true));
    } else if (foreground != null) {
      unawaited(_readRoute(foreground, ++_foregroundRead, tap: false));
    }
  }

  Future<void> _readRoute(
    CustomerPushRoute route,
    int read, {
    required bool tap,
  }) async {
    if (!_canRead(route)) return;
    try {
      final order = await _api.readPushOrder(route.orderId);
      if (!_canRead(route) ||
          _allowed != true ||
          read != (tap ? _tapRead : _foregroundRead)) {
        return;
      }
      final presenter = _presenter;
      if (tap) {
        if (presenter == null) {
          _pendingTap ??= route;
        } else {
          presenter.open(order);
        }
      } else {
        presenter?.foreground(route);
      }
    } catch (_) {
      // No route for stale, unowned, missing or unverifiable orders.
    } finally {
      if (tap && read == _tapRead) _opening = null;
    }
  }
}

enum _PushPhase { idle, binding, revoking }

class _PushDevice {
  const _PushDevice(this.key, this.revision, this.phase);

  factory _PushDevice.create() {
    final random = Random.secure();
    final key = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return _PushDevice(key, 0, _PushPhase.idle);
  }

  factory _PushDevice.decode(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return _PushDevice(
      data['key'] as String,
      data['revision'] as int,
      _PushPhase.values.byName(data['phase'] as String),
    );
  }

  final String key;
  final int revision;
  final _PushPhase phase;

  _PushDevice next(_PushPhase phase) => _PushDevice(key, revision + 1, phase);

  String encode() =>
      jsonEncode({'key': key, 'revision': revision, 'phase': phase.name});
}
