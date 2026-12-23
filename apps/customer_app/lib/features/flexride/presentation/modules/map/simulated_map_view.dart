import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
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
  final List<latlong.LatLng>? routePoints;
  final bool useLiveOsm;
  final bool showMapTiles;
  final String? driverLabel;
  final void Function(double lat, double lng)? onMapMoved;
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
    this.routePoints,
    this.useLiveOsm = false,
    this.showMapTiles = true,
    this.driverLabel,
    this.onMapMoved,
    this.cameraMoveTick = 0,
  });

  @override
  State<SimulatedMapView> createState() => _SimulatedMapViewState();
}

class _SimulatedMapViewState extends State<SimulatedMapView> {
  final MapController _mapController = MapController();

  bool _hasValidCoord(double? lat, double? lng) =>
      OrderLocation.validPoint(lat, lng);

  latlong.LatLng? _point(double? lat, double? lng) =>
      _hasValidCoord(lat, lng) ? latlong.LatLng(lat!, lng!) : null;

  CameraFit? _trackingFit() {
    final points = {
      _point(widget.pickupLat, widget.pickupLng),
      _point(widget.dropoffLat, widget.dropoffLng),
      if (widget.showDriver) _point(widget.driverLat, widget.driverLng),
    }.nonNulls.toList();
    return points.length < 2
        ? null
        : CameraFit.coordinates(
            coordinates: points,
            padding: const EdgeInsets.fromLTRB(45, 95, 45, 155),
            maxZoom: 15,
          );
  }

  @override
  void didUpdateWidget(covariant SimulatedMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.useLiveOsm) return;

    final pickupChanged =
        widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng;
    final dropoffChanged =
        widget.dropoffLat != oldWidget.dropoffLat ||
        widget.dropoffLng != oldWidget.dropoffLng;
    final tickChanged = widget.cameraMoveTick != oldWidget.cameraMoveTick;
    final driverAppeared =
        widget.showDriver &&
        _hasValidCoord(widget.driverLat, widget.driverLng) &&
        (!oldWidget.showDriver ||
            !_hasValidCoord(oldWidget.driverLat, oldWidget.driverLng));
    if (!widget.showMapTiles &&
        (pickupChanged || dropoffChanged || driverAppeared)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.useLiveOsm || widget.showMapTiles) return;
        final fit = _trackingFit();
        if (fit != null) {
          _mapController.fitCamera(fit);
        } else {
          final point =
              _point(widget.pickupLat, widget.pickupLng) ??
              _point(widget.dropoffLat, widget.dropoffLng) ??
              (widget.showDriver
                  ? _point(widget.driverLat, widget.driverLng)
                  : null);
          if (point != null) _mapController.move(point, 15);
        }
      });
      return;
    }

    if ((tickChanged || pickupChanged || dropoffChanged) &&
        (_hasValidCoord(widget.pickupLat, widget.pickupLng) ||
            _hasValidCoord(widget.dropoffLat, widget.dropoffLng))) {
      final newCenter = _hasValidCoord(widget.pickupLat, widget.pickupLng)
          ? latlong.LatLng(widget.pickupLat!, widget.pickupLng!)
          : latlong.LatLng(widget.dropoffLat!, widget.dropoffLng!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(newCenter, 15.0);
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
      final pickup = hasPickup
          ? _point(widget.pickupLat, widget.pickupLng)
          : null;
      final dropoff = hasDropoff
          ? _point(widget.dropoffLat, widget.dropoffLng)
          : null;
      final driver = hasDriver && widget.showDriver
          ? _point(widget.driverLat, widget.driverLng)
          : null;
      final center = pickup ?? dropoff ?? driver;
      final polyline =
          (widget.routePoints != null && widget.routePoints!.isNotEmpty)
          ? widget.routePoints!
          : (pickup != null && dropoff != null
                ? [pickup, dropoff]
                : const <latlong.LatLng>[]);

      return FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: center ?? OrderLocation.mapCenter,
          initialZoom: center != null ? 14.5 : 5.0,
          initialCameraFit: widget.showMapTiles ? null : _trackingFit(),
          backgroundColor: const Color(0xFFE5EDEB),
          onPositionChanged: (camera, hasGesture) {
            if (hasGesture) {
              widget.onMapMoved?.call(
                camera.center.latitude,
                camera.center.longitude,
              );
            }
          },
        ),
        children: [
          // Live order positions must not trigger tile requests.
          if (widget.showMapTiles && CustomerEnvironment.tiles.isNotEmpty)
            TileLayer(
              urlTemplate: '${CustomerEnvironment.tiles}/{z}/{x}/{y}.png',
              userAgentPackageName: 'app.rideons.customer',
            ),
          if (widget.showRoute && polyline.length >= 2)
            PolylineLayer(
              polylines: [
                Polyline(
                  points: polyline,
                  strokeWidth: 4.5,
                  color: const Color(0xFF6B48FC),
                ),
              ],
            ),
          MarkerLayer(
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
              if (widget.showDriver && driver != null)
                Marker(
                  point: driver,
                  width: 36,
                  height: 36,
                  child: Semantics(
                    label: widget.driverLabel ?? 'Mitra Driver',
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFF17152B),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.two_wheeler_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return Container(
      color: const Color(0xFFE5EDEB),
      child: Stack(
        children: [
          // Road Grid
          CustomPaint(size: Size.infinite, painter: _MapPainter()),

          // Origin Marker
          const Positioned(
            left: 95,
            top: 200,
            child: Column(
              children: [
                Icon(
                  Icons.location_on_rounded,
                  color: Color(0xFF27AE60),
                  size: 28,
                ),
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
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF17152B),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.navigation_rounded,
                      color: Colors.white,
                      size: 12,
                    ),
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
