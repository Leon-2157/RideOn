import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' as latlong;

/// Reusable live OpenStreetMap widget for Driver Radar & Order Tracking.
class DriverLiveMap extends StatefulWidget {
  final double? driverLat;
  final double? driverLng;
  final double? driverHeading;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final bool showRoute;
  final IconData pickupIcon;
  final Color pickupColor;
  final latlong.LatLng? focusPoint;
  final int focusTick;

  const DriverLiveMap({
    super.key,
    this.driverLat,
    this.driverLng,
    this.driverHeading,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.showRoute = true,
    this.pickupIcon = Icons.person_pin_circle_rounded,
    this.pickupColor = const Color(0xFF00B14F),
    this.focusPoint,
    this.focusTick = 0,
  });

  @override
  State<DriverLiveMap> createState() => _DriverLiveMapState();
}

class _DriverLiveMapState extends State<DriverLiveMap>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  List<latlong.LatLng> _osrmRoutePoints = const [];
  String _lastRouteKey = '';

  late final AnimationController _driverAnimController;
  latlong.LatLng? _animFromDriver;
  latlong.LatLng? _animToDriver;
  double _animFromHeading = 0.0;
  double _animToHeading = 0.0;

  double _normalizeHeading(double deg) {
    final m = deg % 360.0;
    return m < 0 ? m + 360.0 : m;
  }

  double _shortestAngleDelta(double fromDeg, double toDeg) {
    double diff = (toDeg - fromDeg) % 360.0;
    if (diff > 180.0) diff -= 360.0;
    if (diff < -180.0) diff += 360.0;
    return diff;
  }

  latlong.LatLng? _interpolatedDriverPoint() {
    if (_animToDriver == null) return null;
    if (_animFromDriver == null) return _animToDriver;
    final t = Curves.easeInOut.transform(_driverAnimController.value);
    final lat = _animFromDriver!.latitude +
        (_animToDriver!.latitude - _animFromDriver!.latitude) * t;
    final lng = _animFromDriver!.longitude +
        (_animToDriver!.longitude - _animFromDriver!.longitude) * t;
    return latlong.LatLng(lat, lng);
  }

  double _interpolatedHeading() {
    final t = Curves.easeInOut.transform(_driverAnimController.value);
    final delta = _shortestAngleDelta(_animFromHeading, _animToHeading);
    return _animFromHeading + delta * t;
  }

  void _syncDriverAnimation({bool animate = true}) {
    if (!_isValidCoord(widget.driverLat, widget.driverLng)) return;
    final target = latlong.LatLng(widget.driverLat!, widget.driverLng!);
    final targetHeading = widget.driverHeading != null &&
            widget.driverHeading!.isFinite &&
            widget.driverHeading! >= 0
        ? _normalizeHeading(widget.driverHeading!)
        : _animToHeading;

    if (!animate || _animToDriver == null) {
      _animFromDriver = target;
      _animToDriver = target;
      _animFromHeading = targetHeading;
      _animToHeading = targetHeading;
      _driverAnimController.value = 1.0;
      return;
    }

    _animFromDriver = _interpolatedDriverPoint() ?? _animToDriver;
    _animToDriver = target;
    _animFromHeading = _interpolatedHeading();
    _animToHeading = targetHeading;
    _driverAnimController.forward(from: 0.0);
  }

  @override
  void initState() {
    super.initState();
    _driverAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _syncDriverAnimation(animate: false);
    _maybeFetchOsrmRoute();
  }

  @override
  void dispose() {
    _driverAnimController.dispose();
    super.dispose();
  }

  bool _isValidCoord(double? lat, double? lng) =>
      lat != null && lng != null && (lat != 0.0 || lng != 0.0);

  Future<void> _maybeFetchOsrmRoute() async {
    if (!widget.showRoute) return;
    final waypoints = <latlong.LatLng>[];
    if (_isValidCoord(widget.driverLat, widget.driverLng) &&
        (_isValidCoord(widget.pickupLat, widget.pickupLng) ||
            _isValidCoord(widget.dropoffLat, widget.dropoffLng))) {
      waypoints.add(latlong.LatLng(widget.driverLat!, widget.driverLng!));
    }
    if (_isValidCoord(widget.pickupLat, widget.pickupLng)) {
      waypoints.add(latlong.LatLng(widget.pickupLat!, widget.pickupLng!));
    }
    if (_isValidCoord(widget.dropoffLat, widget.dropoffLng)) {
      waypoints.add(latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!));
    }
    if (waypoints.length < 2) return;

    final key = waypoints
        .map((p) =>
            '${p.longitude.toStringAsFixed(4)},${p.latitude.toStringAsFixed(4)}')
        .join(';');
    if (key == _lastRouteKey) return;
    _lastRouteKey = key;

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$key?overview=full&geometries=geojson',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = decoded['routes'] as List? ?? [];
        if (routes.isNotEmpty) {
          final coords =
              ((routes.first as Map)['geometry'] as Map)['coordinates']
                      as List? ??
                  [];
          final pts = coords
              .whereType<List>()
              .where((c) => c.length >= 2)
              .map(
                (c) => latlong.LatLng(
                  (c[1] as num).toDouble(),
                  (c[0] as num).toDouble(),
                ),
              )
              .toList();
          if (pts.length >= 2 && mounted && key == _lastRouteKey) {
            setState(() => _osrmRoutePoints = pts);
          }
        }
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant DriverLiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final driverChanged = widget.driverLat != oldWidget.driverLat ||
        widget.driverLng != oldWidget.driverLng ||
        widget.driverHeading != oldWidget.driverHeading;
    final pickupChanged = widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng;
    final dropoffChanged = widget.dropoffLat != oldWidget.dropoffLat ||
        widget.dropoffLng != oldWidget.dropoffLng;

    if (driverChanged) {
      _syncDriverAnimation(animate: true);
    }

    if (driverChanged || pickupChanged || dropoffChanged) {
      if (pickupChanged || dropoffChanged) {
        _lastRouteKey = '';
        _osrmRoutePoints = const [];
      }
      _maybeFetchOsrmRoute();
    }

    if (widget.focusTick != oldWidget.focusTick && widget.focusPoint != null) {
      final fp = widget.focusPoint!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          final currentZoom = _mapController.camera.zoom;
          _mapController.move(fp, currentZoom < 16.0 ? 16.0 : currentZoom);
        } catch (_) {}
      });
    } else if ((driverChanged || pickupChanged) &&
        _isValidCoord(widget.driverLat, widget.driverLng)) {
      final target = latlong.LatLng(widget.driverLat!, widget.driverLng!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(target, _mapController.camera.zoom);
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDriver = _isValidCoord(widget.driverLat, widget.driverLng);
    final hasPickup = _isValidCoord(widget.pickupLat, widget.pickupLng);
    final hasDropoff = _isValidCoord(widget.dropoffLat, widget.dropoffLng);

    final driverPoint =
        hasDriver ? latlong.LatLng(widget.driverLat!, widget.driverLng!) : null;
    final pickupPoint =
        hasPickup ? latlong.LatLng(widget.pickupLat!, widget.pickupLng!) : null;
    final dropoffPoint = hasDropoff
        ? latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!)
        : null;

    final center = driverPoint ??
        pickupPoint ??
        dropoffPoint ??
        const latlong.LatLng(-2.5, 118.0);
    final initialZoom =
        (driverPoint != null || pickupPoint != null || dropoffPoint != null)
            ? 15.0
            : 5.0;

    final fallbackRoute = <latlong.LatLng>[
      if (driverPoint != null && (hasPickup || hasDropoff)) driverPoint,
      ?pickupPoint,
      ?dropoffPoint,
    ];
    final routePoints =
        _osrmRoutePoints.length >= 2 ? _osrmRoutePoints : fallbackRoute;

    double? distanceToTargetKm;
    final target = pickupPoint ?? dropoffPoint;
    if (driverPoint != null && target != null) {
      distanceToTargetKm = Geolocator.distanceBetween(
            driverPoint.latitude,
            driverPoint.longitude,
            target.latitude,
            target.longitude,
          ) /
          1000.0;
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: initialZoom,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'app.rideons.driver',
            ),
            if (widget.showRoute && routePoints.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: routePoints,
                    strokeWidth: 7.5,
                    color: Colors.white.withValues(alpha: 0.92),
                    strokeCap: StrokeCap.round,
                    strokeJoin: StrokeJoin.round,
                  ),
                  Polyline(
                    points: routePoints,
                    strokeWidth: 4.5,
                    color: const Color(0xFF6B48FC),
                    strokeCap: StrokeCap.round,
                    strokeJoin: StrokeJoin.round,
                  ),
                ],
              ),
            AnimatedBuilder(
              animation: _driverAnimController,
              builder: (context, _) {
                final animatedDriver =
                    _interpolatedDriverPoint() ?? driverPoint;
                final headingDeg = _interpolatedHeading();
                return MarkerLayer(
                  markers: [
                    if (pickupPoint != null)
                      Marker(
                        point: pickupPoint,
                        width: 40,
                        height: 40,
                        child: _buildPin(
                          icon: widget.pickupIcon,
                          color: widget.pickupColor,
                        ),
                      ),
                    if (dropoffPoint != null)
                      Marker(
                        point: dropoffPoint,
                        width: 40,
                        height: 40,
                        child: _buildPin(
                          icon: Icons.location_on_rounded,
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                    if (animatedDriver != null)
                      Marker(
                        point: animatedDriver,
                        width: 44,
                        height: 44,
                        child: _buildPin(
                          icon: widget.driverHeading != null
                              ? Icons.navigation_rounded
                              : Icons.two_wheeler_rounded,
                          color: const Color(0xFF6B48FC),
                          angleRad: widget.driverHeading != null
                              ? headingDeg * math.pi / 180.0
                              : 0.0,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
        if (distanceToTargetKm != null)
          Positioned(
            top: MediaQuery.of(context).padding.top + 68,
            left: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                'Jarak ke titik ${hasPickup ? 'jemput' : 'antar'}: ${distanceToTargetKm < 1 ? '${(distanceToTargetKm * 1000).round()} m' : '${distanceToTargetKm.toStringAsFixed(1)} km'}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E1E2C),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPin({
    required IconData icon,
    required Color color,
    double angleRad = 0.0,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Transform.rotate(
        angle: angleRad,
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}
