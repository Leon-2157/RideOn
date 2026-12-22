import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as latlong;

/// Reusable live OpenStreetMap widget for Driver Radar & Order Tracking.
class DriverLiveMap extends StatefulWidget {
  final double? driverLat;
  final double? driverLng;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final bool showRoute;

  const DriverLiveMap({
    super.key,
    this.driverLat,
    this.driverLng,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.showRoute = true,
  });

  @override
  State<DriverLiveMap> createState() => _DriverLiveMapState();
}

class _DriverLiveMapState extends State<DriverLiveMap> {
  final MapController _mapController = MapController();

  bool _isValidCoord(double? lat, double? lng) =>
      lat != null && lng != null && (lat != 0.0 || lng != 0.0);

  @override
  void didUpdateWidget(covariant DriverLiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final driverChanged = widget.driverLat != oldWidget.driverLat ||
        widget.driverLng != oldWidget.driverLng;
    final pickupChanged = widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng;

    if ((driverChanged || pickupChanged) &&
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

    final routePoints = <latlong.LatLng>[
      if (driverPoint != null && pickupPoint != null) driverPoint,
      ?pickupPoint,
      ?dropoffPoint,
    ];

    double? distanceToTargetKm;
    if (driverPoint != null && pickupPoint != null) {
      distanceToTargetKm = Geolocator.distanceBetween(
            driverPoint.latitude,
            driverPoint.longitude,
            pickupPoint.latitude,
            pickupPoint.longitude,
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
                    strokeWidth: 4.5,
                    color: const Color(0xFF6B48FC),
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (pickupPoint != null)
                  Marker(
                    point: pickupPoint,
                    width: 40,
                    height: 40,
                    child: _buildPin(
                      icon: Icons.storefront_rounded,
                      color: const Color(0xFFFF6D00),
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
                if (driverPoint != null)
                  Marker(
                    point: driverPoint,
                    width: 44,
                    height: 44,
                    child: _buildPin(
                      icon: Icons.two_wheeler_rounded,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
              ],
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
                'Jarak ke titik jemput: ${distanceToTargetKm < 1 ? '${(distanceToTargetKm * 1000).round()} m' : '${distanceToTargetKm.toStringAsFixed(1)} km'}',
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

  Widget _buildPin({required IconData icon, required Color color}) {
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
      child: Icon(icon, color: Colors.white, size: 20),
    );
  }
}
