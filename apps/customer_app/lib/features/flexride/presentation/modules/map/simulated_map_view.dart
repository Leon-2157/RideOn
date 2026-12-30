import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' as latlong;

class SimulatedMapView extends StatefulWidget {
  final bool showRoute;
  final bool showDriver;
  final bool isArrived;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final double? driverHeading;
  final List<latlong.LatLng>? routePoints;
  final bool useLiveOsm;
  final String? driverLabel;
  final void Function(double lat, double lng)? onMapMoved;
  final void Function(double distanceKm, int durationMin)? onRouteInfo;
  final int cameraMoveTick;

  const SimulatedMapView({
    super.key,
    this.showRoute = false,
    this.showDriver = false,
    this.isArrived = false,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.driverLat,
    this.driverLng,
    this.driverHeading,
    this.routePoints,
    this.useLiveOsm = false,
    this.driverLabel,
    this.onMapMoved,
    this.onRouteInfo,
    this.cameraMoveTick = 0,
  });

  @override
  State<SimulatedMapView> createState() => _SimulatedMapViewState();
}

class _SimulatedMapViewState extends State<SimulatedMapView>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  List<latlong.LatLng> _autoRoutePoints = const [];
  String _lastRouteKey = '';
  double? _routeDistanceKm;
  int? _routeDurationMin;
  bool _hasInitialRouteFit = false;

  late final AnimationController _driverAnimController;
  latlong.LatLng? _animFromDriver;
  latlong.LatLng? _animToDriver;
  double _animFromHeading = 0.0;
  double _animToHeading = 0.0;

  bool _hasValidCoord(double? lat, double? lng) =>
      lat != null && lng != null && (lat != 0 || lng != 0);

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
    if (!_hasValidCoord(widget.driverLat, widget.driverLng)) return;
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

  Future<void> _maybeFetchOsrmRoute() async {
    if (!widget.useLiveOsm || !widget.showRoute) return;
    final hasDriver =
        widget.showDriver && _hasValidCoord(widget.driverLat, widget.driverLng);
    final hasPickup = _hasValidCoord(widget.pickupLat, widget.pickupLng);
    final hasDropoff = _hasValidCoord(widget.dropoffLat, widget.dropoffLng);

    final waypoints = <latlong.LatLng>[];
    if (hasDriver && hasPickup && !widget.isArrived) {
      waypoints.add(latlong.LatLng(widget.driverLat!, widget.driverLng!));
      waypoints.add(latlong.LatLng(widget.pickupLat!, widget.pickupLng!));
      if (hasDropoff) {
        waypoints.add(latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!));
      }
    } else if (hasDriver && widget.isArrived && hasDropoff) {
      waypoints.add(latlong.LatLng(widget.driverLat!, widget.driverLng!));
      waypoints.add(latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!));
    } else if (hasPickup && hasDropoff) {
      if (widget.routePoints != null && widget.routePoints!.isNotEmpty) return;
      waypoints.add(latlong.LatLng(widget.pickupLat!, widget.pickupLng!));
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
          final firstRoute = routes.first as Map;
          final coords =
              (firstRoute['geometry'] as Map)['coordinates'] as List? ?? [];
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
          final distM = (firstRoute['distance'] as num?)?.toDouble();
          final durS = (firstRoute['duration'] as num?)?.toDouble();
          if (pts.length >= 2 && mounted && key == _lastRouteKey) {
            setState(() {
              _autoRoutePoints = pts;
              if (distM != null && distM > 0) {
                _routeDistanceKm = distM / 1000.0;
              }
              if (durS != null && durS > 0) {
                _routeDurationMin = (durS / 60.0).ceil();
              }
            });
            if (_routeDistanceKm != null && _routeDurationMin != null) {
              widget.onRouteInfo?.call(_routeDistanceKm!, _routeDurationMin!);
            }
            if (!_hasInitialRouteFit) {
              _hasInitialRouteFit = true;
              _fitRouteBounds(pts);
            }
          }
        }
      }
    } catch (_) {}
  }

  EdgeInsets _routeFitPadding(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final bottomPad = (h * 0.50).clamp(160.0, 420.0);
    return EdgeInsets.fromLTRB(48, 120, 48, bottomPad);
  }

  void _fitRouteBounds(List<latlong.LatLng> pts) {
    if (pts.length < 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final bounds = LatLngBounds.fromPoints(pts);
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: _routeFitPadding(context),
          ),
        );
      } catch (_) {}
    });
  }

  @override
  void didUpdateWidget(covariant SimulatedMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.useLiveOsm) return;

    final driverChanged = widget.driverLat != oldWidget.driverLat ||
        widget.driverLng != oldWidget.driverLng ||
        widget.driverHeading != oldWidget.driverHeading;
    final pickupChanged = widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng;
    final dropoffChanged = widget.dropoffLat != oldWidget.dropoffLat ||
        widget.dropoffLng != oldWidget.dropoffLng;
    final routeFlagChanged = widget.showRoute != oldWidget.showRoute ||
        widget.isArrived != oldWidget.isArrived;
    final tickChanged = widget.cameraMoveTick != oldWidget.cameraMoveTick;

    if (driverChanged) {
      _syncDriverAnimation(animate: true);
    }

    if (pickupChanged || dropoffChanged || routeFlagChanged || driverChanged) {
      if (pickupChanged || dropoffChanged) {
        _autoRoutePoints = const [];
        _hasInitialRouteFit = false;
      }
      _maybeFetchOsrmRoute();
    }

    if ((tickChanged || pickupChanged || dropoffChanged) &&
        (_hasValidCoord(widget.pickupLat, widget.pickupLng) ||
            _hasValidCoord(widget.dropoffLat, widget.dropoffLng))) {
      final hasBoth = _hasValidCoord(widget.pickupLat, widget.pickupLng) &&
          _hasValidCoord(widget.dropoffLat, widget.dropoffLng);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          if (widget.showRoute && hasBoth) {
            final bounds = LatLngBounds.fromPoints([
              latlong.LatLng(widget.pickupLat!, widget.pickupLng!),
              latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!),
            ]);
            _mapController.fitCamera(
              CameraFit.bounds(
                bounds: bounds,
                padding: _routeFitPadding(context),
              ),
            );
          } else {
            final newCenter = _hasValidCoord(widget.pickupLat, widget.pickupLng)
                ? latlong.LatLng(widget.pickupLat!, widget.pickupLng!)
                : latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!);
            _mapController.move(newCenter, 15.0);
          }
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.useLiveOsm) {
      final hasPickup = _hasValidCoord(widget.pickupLat, widget.pickupLng);
      final hasDropoff = _hasValidCoord(widget.dropoffLat, widget.dropoffLng);
      final hasDriver = _hasValidCoord(widget.driverLat, widget.driverLng);
      final center = hasPickup
          ? latlong.LatLng(widget.pickupLat!, widget.pickupLng!)
          : (hasDropoff
              ? latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!)
              : const latlong.LatLng(-2.5, 118.0));
      final pickup =
          hasPickup ? latlong.LatLng(widget.pickupLat!, widget.pickupLng!) : null;
      final dropoff = hasDropoff
          ? latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!)
          : null;
      final staticDriver = hasDriver
          ? latlong.LatLng(widget.driverLat!, widget.driverLng!)
          : (widget.isArrived && pickup != null ? pickup : null);
      final polyline = _autoRoutePoints.length >= 2
          ? _autoRoutePoints
          : ((widget.routePoints != null && widget.routePoints!.isNotEmpty)
              ? widget.routePoints!
              : (pickup != null && dropoff != null
                  ? [pickup, dropoff]
                  : const <latlong.LatLng>[]));

      return Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: hasPickup || hasDropoff ? 14.5 : 5.0,
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  widget.onMapMoved
                      ?.call(camera.center.latitude, camera.center.longitude);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'app.rideons.customer',
              ),
              if (widget.showRoute && polyline.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: polyline,
                      strokeWidth: 7.5,
                      color: Colors.white.withValues(alpha: 0.92),
                      strokeCap: StrokeCap.round,
                      strokeJoin: StrokeJoin.round,
                    ),
                    Polyline(
                      points: polyline,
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
                      _interpolatedDriverPoint() ?? staticDriver;
                  final headingDeg = _interpolatedHeading();
                  return MarkerLayer(
                    markers: [
                      if (pickup != null)
                        Marker(
                          point: pickup,
                          width: 36,
                          height: 36,
                          child: const Icon(
                            Icons.location_on_rounded,
                            color: Color(0xFF27AE60),
                            size: 32,
                          ),
                        ),
                      if (dropoff != null)
                        Marker(
                          point: dropoff,
                          width: 36,
                          height: 36,
                          child: const Icon(
                            Icons.location_pin,
                            color: Color(0xFFEB5757),
                            size: 32,
                          ),
                        ),
                      if (widget.showDriver && animatedDriver != null)
                        Marker(
                          point: animatedDriver,
                          width: 40,
                          height: 40,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF17152B),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2.2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Transform.rotate(
                              angle: headingDeg * math.pi / 180.0,
                              child: Icon(
                                widget.driverHeading != null
                                    ? Icons.navigation_rounded
                                    : Icons.two_wheeler_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
          if (widget.showDriver &&
              hasDriver &&
              _routeDistanceKm != null &&
              _routeDurationMin != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 64,
              left: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.route_rounded,
                      size: 14,
                      color: Color(0xFF6B48FC),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${_routeDistanceKm! < 1 ? '${(_routeDistanceKm! * 1000).round()} m' : '${_routeDistanceKm!.toStringAsFixed(1)} km'} • ~$_routeDurationMin mnt',
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return Container(
      color: const Color(0xFFE5EDEB),
      child: Stack(
        children: [
          // Road Grid
          CustomPaint(
            size: Size.infinite,
            painter: _MapPainter(),
          ),

          // Origin Marker
          const Positioned(
            left: 95,
            top: 200,
            child: Column(
              children: [
                Icon(Icons.location_on_rounded,
                    color: Color(0xFF27AE60), size: 28),
                Text(
                  'Titik Jemput Kamu',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    backgroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),

          // Destination Marker
          const Positioned(
            right: 80,
            top: 80,
            child: Column(
              children: [
                Icon(Icons.location_pin, color: Color(0xFFEB5757), size: 28),
                Text(
                  'Tujuan Pengantaran',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    backgroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),

          // Driver Moving Marker
          if (widget.showDriver)
            Positioned(
              left: widget.isArrived ? 100 : 130,
              top: widget.isArrived ? 195 : 140,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF17152B),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.navigation_rounded,
                        color: Colors.white, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      widget.isArrived
                          ? 'Driver Sampai'
                          : (widget.driverLabel ?? 'Driver Menuju Lokasi'),
                      style: GoogleFonts.roboto(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..color = const Color(0xFF0F3D39)
      ..strokeWidth = 14
      ..style = PaintingStyle.stroke;

    final riverPaint = Paint()
      ..color = const Color(0xFFBCE3F7)
      ..strokeWidth = 24
      ..style = PaintingStyle.stroke;

    // Draw River
    final riverPath = Path()
      ..moveTo(0, size.height * 0.35)
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 0.38,
        size.width,
        size.height * 0.36,
      );
    canvas.drawPath(riverPath, riverPaint);

    // Draw Grid Roads
    canvas.drawLine(
      Offset(size.width * 0.25, 0),
      Offset(size.width * 0.25, size.height),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.5, 0),
      Offset(size.width * 0.5, size.height),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.75, 0),
      Offset(size.width * 0.75, size.height),
      roadPaint,
    );

    canvas.drawLine(
      Offset(0, size.height * 0.2),
      Offset(size.width, size.height * 0.2),
      roadPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      roadPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.7),
      Offset(size.width, size.height * 0.7),
      roadPaint,
    );

    // Purple Route Path
    final routePaint = Paint()
      ..color = const Color(0xFF6B48FC)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;

    final routePath = Path()
      ..moveTo(size.width * 0.3, size.height * 0.3)
      ..lineTo(size.width * 0.3, size.height * 0.2)
      ..lineTo(size.width * 0.75, size.height * 0.2)
      ..lineTo(size.width * 0.75, size.height * 0.12);
    canvas.drawPath(routePath, routePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
