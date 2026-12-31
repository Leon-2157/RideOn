import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../data/toko_state.dart';
import '../../theme/app_colors.dart';

bool canTrackDriver(Map<String, dynamic> order) =>
    order['serviceType'] == 'FLEX_FOOD' &&
    (order['apiId'] as String? ?? '').trim().isNotEmpty &&
    (order['driverId'] as String? ?? '').trim().isNotEmpty &&
    const {
      'DRIVER_ASSIGNED',
      'DRIVER_AT_PICKUP',
      'IN_TRANSIT',
    }.contains(order['rawStatus']);

String _phase(Map<String, dynamic> order) => switch (order['rawStatus']) {
  'IN_TRANSIT' => 'Menuju pelanggan',
  'DRIVER_AT_PICKUP' => 'Driver tiba di toko',
  _ => 'Menuju toko',
};

LatLng? _point(Object? lat, Object? lng) {
  if (lat is! num ||
      lng is! num ||
      !lat.isFinite ||
      !lng.isFinite ||
      lat.abs() > 90 ||
      lng.abs() > 180 ||
      (lat == 0 && lng == 0)) {
    return null;
  }
  return LatLng(lat.toDouble(), lng.toDouble());
}

class DriverFix {
  final LatLng point;
  final DateTime time;
  const DriverFix(this.point, this.time);

  static DriverFix? parse(Object? data, String driver, DateTime now) {
    if (data is! Map ||
        data['driver_id'] != driver ||
        data['is_online'] == false ||
        data['is_online'] == 0) {
      return null;
    }
    final point = _point(data['lat'], data['lng']);
    final stamp = data['updated_at'];
    final time = stamp is int && stamp > 0 && stamp < 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(stamp)
        : stamp is String
        ? DateTime.tryParse(stamp)
        : null;
    if (point == null ||
        time == null ||
        time.isAfter(now.add(const Duration(seconds: 30))) ||
        now.difference(time) >= const Duration(minutes: 5)) {
      return null;
    }
    return DriverFix(point, time);
  }
}

class DriverTrackingButton extends StatelessWidget {
  final Map<String, dynamic> order;
  final bool showOrder;
  const DriverTrackingButton({
    super.key,
    required this.order,
    this.showOrder = false,
  });

  @override
  Widget build(BuildContext context) {
    final name = order['driverName'] ?? 'Driver';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  StoreDriverTracking(orderId: order['apiId'] as String),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primary,
                  child: Icon(
                    Icons.delivery_dining_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        showOrder ? '${order['id']} · $name' : 'Lacak driver',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.dark,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        _phase(order),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showOrder)
                  const Text(
                    'Lacak',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryDark,
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StoreDriverTracking extends StatefulWidget {
  final String orderId;
  final Stream<Object?> Function(String)? locations;
  final Widget? tileLayer;
  const StoreDriverTracking({
    super.key,
    required this.orderId,
    this.locations,
    this.tileLayer,
  });
  @override
  State<StoreDriverTracking> createState() => _StoreDriverTrackingState();
}

class _StoreDriverTrackingState extends State<StoreDriverTracking>
    with WidgetsBindingObserver {
  final _map = MapController();
  StreamSubscription<Object?>? _sub;
  late final Timer _clock;
  Map<String, dynamic>? _order;
  DriverFix? _fix;
  String? _driver;
  bool _ready = false, _follow = true, _foreground = true, _expired = false;
  int _generation = 0;
  bool get _outdated {
    final checked = _order?['trackingCheckedAt'] as int?;
    return checked == null ||
        DateTime.now().millisecondsSinceEpoch - checked >= 35000;
  }

  LatLng? get _store =>
      _point(TokoState.storeLat.value, TokoState.storeLng.value);
  bool get _delivering => _order?['rawStatus'] == 'IN_TRANSIT';
  LatLng? get _target => _delivering
      ? _point(_order?['dropoffLat'], _order?['dropoffLng'])
      : _store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TokoState.orders.addListener(_sync);
    _sync();
    _clock = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_foreground || _order == null || _expired) return;
      if (_outdated) {
        _stop();
        _expired = true;
      }
      if (_fix != null &&
          DateTime.now().difference(_fix!.time) >= const Duration(minutes: 5)) {
        _fix = null;
      }
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _stop();
      setState(() => _expired = true);
    } else if (state == AppLifecycleState.resumed && !_foreground) {
      _foreground = true;
      if (!_outdated) {
        _sync();
      } else {
        setState(() {});
      }
    }
  }

  void _stop() {
    _generation++;
    _sub?.cancel();
    _sub = null;
    _driver = null;
    _fix = null;
  }

  void _sync() {
    final order = TokoState.orders.value
        .where((o) => o['apiId'] == widget.orderId && canTrackDriver(o))
        .firstOrNull;
    final changed =
        _order?['rawStatus'] != order?['rawStatus'] ||
        _driver != order?['driverId'];
    _order = order;
    _expired = _outdated;
    if (order == null || !_foreground || _expired) {
      _stop();
    } else {
      final id = order['driverId'] as String;
      if (_driver != id) {
        _stop();
        _driver = id;
        _follow = true;
      }
      _accept(order['driverLocation'], id);
      if (_sub == null) {
        final generation = ++_generation;
        try {
          final stream =
              widget.locations?.call(id) ??
              FirebaseDatabase.instance
                  .ref('driver_locations/$id')
                  .onValue
                  .map((e) => e.snapshot.value);
          _sub = stream.listen(
            (raw) {
              if (!mounted || generation != _generation || _driver != id) {
                return;
              }
              if (_accept(raw, id)) {
                setState(() {});
                _center();
              }
            },
            onError: (_) {},
            onDone: () {
              if (generation == _generation) _sub = null;
            },
          );
        } catch (_) {
          // Store order polling also carries the latest server GPS fix.
        }
      }
    }
    if (changed) _follow = true;
    setState(() {});
    if (changed || _fix != null) _center();
  }

  bool _accept(Object? raw, String id) {
    final next = DriverFix.parse(raw, id, DateTime.now());
    if (next == null || (_fix != null && !next.time.isAfter(_fix!.time))) {
      return false;
    }
    _fix = next;
    return true;
  }

  void _center() {
    if (!_ready || !_follow || !_foreground || _expired || _order == null) {
      return;
    }
    final position = _fix?.point;
    final target = _target;
    if (position != null && target != null && position != target) {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds(position, target),
          padding: const EdgeInsets.all(56),
          maxZoom: 17,
        ),
      );
    } else {
      final center = position ?? target;
      if (center != null) _map.move(center, 16);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TokoState.orders.removeListener(_sync);
    _clock.cancel();
    _stop();
    _map.dispose();
    super.dispose();
  }

  Marker _marker(LatLng point, IconData icon, String label, Color color) =>
      Marker(
        point: point,
        width: 44,
        height: 44,
        child: Tooltip(
          message: label,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(blurRadius: 8, color: Colors.black26),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 23),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final target = _target;
    final position = _fix?.point;
    final center = position ?? target;
    if (center == null || order == null || _expired || !_foreground) {
      _ready = false;
    }
    final seconds = _fix == null
        ? 0
        : DateTime.now().difference(_fix!.time).inSeconds;
    final stale = seconds >= 60;
    final distance = position != null && target != null
        ? const Distance()(position, target)
        : null;
    final destination = _delivering ? 'pelanggan' : 'toko';
    final info = position == null
        ? 'Menunggu lokasi GPS driver'
        : seconds < 5
        ? 'Lokasi baru diperbarui'
        : stale
        ? 'Lokasi terakhir · ${seconds ~/ 60} menit lalu'
        : 'Diperbarui $seconds detik lalu';
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Lacak driver'),
        backgroundColor: Colors.white,
        centerTitle: true,
      ),
      body: order == null || _expired || !_foreground
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  order == null
                      ? 'Pelacakan pesanan ini sudah berakhir.'
                      : 'Menunggu konfirmasi status pesanan…',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        if (center != null)
                          FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter: center,
                              initialZoom: 16,
                              onMapReady: () {
                                _ready = true;
                                _center();
                              },
                              onPositionChanged: (_, gesture) {
                                if (gesture) _follow = false;
                              },
                            ),
                            children: [
                              widget.tileLayer ??
                                  TileLayer(
                                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName:
                                        'com.rideon.page_toko',
                                  ),
                              MarkerLayer(
                                markers: [
                                  if (target != null)
                                    _marker(
                                      target,
                                      _delivering
                                          ? Icons.home_rounded
                                          : Icons.storefront_rounded,
                                      destination,
                                      AppColors.primary,
                                    ),
                                  if (position != null)
                                    _marker(
                                      position,
                                      Icons.delivery_dining_rounded,
                                      'Driver',
                                      stale
                                          ? AppColors.textSecondary
                                          : AppColors.success,
                                    ),
                                ],
                              ),
                              const Align(
                                alignment: Alignment.bottomLeft,
                                child: ColoredBox(
                                  color: Colors.white,
                                  child: Text(
                                    ' © OpenStreetMap contributors ',
                                    style: TextStyle(fontSize: 10),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          const Center(
                            child: Icon(
                              Icons.gps_not_fixed,
                              size: 42,
                              color: AppColors.textMuted,
                            ),
                          ),
                        Positioned(
                          bottom: 22,
                          right: 12,
                          child: FloatingActionButton.small(
                            tooltip: 'Pusatkan peta',
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primary,
                            onPressed: () {
                              _follow = true;
                              _center();
                            },
                            child: const Icon(Icons.my_location),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    color: Colors.white,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${order['id']}  ·  ${_phase(order)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          [
                            order['driverName'] ?? 'Driver',
                            order['driverPlat'],
                          ].whereType<String>().join(' · '),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                            color: AppColors.dark,
                          ),
                        ),
                        if (distance != null)
                          Text(
                            'Jarak lurus ke $destination · ${distance < 1000 ? '${distance.round()} m' : '${(distance / 1000).toStringAsFixed(1)} km'}',
                          ),
                        const SizedBox(height: 6),
                        Text(
                          info,
                          style: TextStyle(
                            fontSize: 13,
                            color: stale || position == null
                                ? AppColors.textSecondary
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
