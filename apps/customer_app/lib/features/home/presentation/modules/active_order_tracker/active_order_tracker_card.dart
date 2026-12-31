import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart' as latlong;
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import 'active_order_tracker_logic.dart';

class ActiveOrderTrackerCard extends StatelessWidget {
  final CustomerOrder order;
  final DriverLiveCoordinate? driverCoord;
  final bool useLiveOsm;
  final VoidCallback? onTap;

  const ActiveOrderTrackerCard({
    super.key,
    required this.order,
    this.driverCoord,
    this.useLiveOsm = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasDriver =
        order.driverId.trim().isNotEmpty || order.driverName.trim().isNotEmpty;
    final serviceName = ActiveOrderTrackerLogic.serviceLabel(order.serviceType);
    final serviceIcon =
        ActiveOrderTrackerLogic.serviceWhiteIconAsset(order.serviceType);
    final badgeText = ActiveOrderTrackerLogic.statusBadgeLabel(
      order.serviceType,
      order.status,
      hasDriver: hasDriver,
    );
    final step = ActiveOrderTrackerLogic.progressStep(
      order.status,
      hasDriver: hasDriver,
    );
    final primaryText = ActiveOrderTrackerLogic.driverPrimaryText(order);
    final secondaryText = ActiveOrderTrackerLogic.orderSecondaryText(order);
    final Color statusDotColor =
        hasDriver ? const Color(0xFF22C55E) : const Color(0xFFF59E0B);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('active_order_card_${order.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: context.trackerSurfaceCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.trackerBorderSubtle, width: 1),
            boxShadow: [
              BoxShadow(
                color: context.trackerIsDark
                    ? Colors.black.withValues(alpha: 0.28)
                    : const Color(0xFF6B48FC).withValues(alpha: 0.10),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Live Mini Map + Status Overlays
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(17),
                ),
                child: SizedBox(
                  height: 122,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      HomeMiniLiveMap(
                        pickupLat: order.pickupLat,
                        pickupLng: order.pickupLng,
                        dropoffLat: order.dropoffLat,
                        dropoffLng: order.dropoffLng,
                        driverLat: driverCoord?.lat,
                        driverLng: driverCoord?.lng,
                        driverHeading: driverCoord?.heading,
                        progressStep: step,
                        hasDriver: hasDriver,
                        driverLabel: order.driverPlate.trim().isNotEmpty
                            ? order.driverPlate.trim()
                            : (order.driverName.trim().isNotEmpty
                                ? order.driverName.trim().split(' ').first
                                : 'Driver'),
                        useLiveOsm: useLiveOsm,
                      ),
                      // Subtle top scrim so overlay pills always stay sharp
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 44,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.32),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Top Row Overlays: Service Pill & Status Pill
                      Positioned(
                        top: 8,
                        left: 10,
                        right: 10,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xE617152B),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Image.asset(
                                    serviceIcon,
                                    width: 13,
                                    height: 13,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => const Icon(
                                      Icons.two_wheeler_rounded,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    serviceName,
                                    style: GoogleFonts.poppins(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xEB17152B),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: statusDotColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          badgeText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. 3-Stage Segmented Progress Indicator
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: List.generate(3, (i) {
                    final active = i < step;
                    return Expanded(
                      child: Container(
                        height: 3.5,
                        margin: EdgeInsets.only(right: i < 2 ? 5 : 0),
                        decoration: BoxDecoration(
                          color: active
                              ? AppColors.primary
                              : (context.trackerIsDark
                                  ? const Color(0xFF393460)
                                  : const Color(0xFFE7E2FE)),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    );
                  }),
                ),
              ),

              // 3. Driver Info & Action CTA
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                child: Row(
                  children: [
                    if (hasDriver)
                      UserAvatar(
                        photoUrl: order.driverAvatarUrl,
                        name: primaryText,
                        size: 38,
                        borderWidth: 1.5,
                        borderColor: context.trackerBorderSubtle,
                      )
                    else
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: context.trackerSurfacePill,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.trackerBorderSubtle,
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          order.serviceType.toUpperCase() == 'FLEX_FOOD'
                              ? Icons.storefront_rounded
                              : Icons.sports_motorsports_rounded,
                          size: 19,
                          color: context.trackerAccentText,
                        ),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            primaryText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: context.trackerTextPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            secondaryText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: context.trackerTextSecondary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      key: Key('btn_track_order_${order.id}'),
                      constraints: const BoxConstraints(
                        minHeight: 40,
                        minWidth: 74,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Lacak',
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Non-interactive mini map showing real-time moving driver pin, pickup, and dropoff.
class HomeMiniLiveMap extends StatefulWidget {
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final double? driverHeading;
  final int progressStep;
  final bool hasDriver;
  final String driverLabel;
  final bool useLiveOsm;

  const HomeMiniLiveMap({
    super.key,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    this.driverLat,
    this.driverLng,
    this.driverHeading,
    required this.progressStep,
    required this.hasDriver,
    required this.driverLabel,
    this.useLiveOsm = true,
  });

  @override
  State<HomeMiniLiveMap> createState() => _HomeMiniLiveMapState();
}

class _HomeMiniLiveMapState extends State<HomeMiniLiveMap>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final AnimationController _moveController;
  latlong.LatLng? _fromDriver;
  latlong.LatLng? _toDriver;
  double _fromHeading = 0.0;
  double _toHeading = 0.0;
  bool _mapReady = false;

  bool _valid(double? lat, double? lng) =>
      lat != null && lng != null && (lat != 0.0 || lng != 0.0);

  @override
  void initState() {
    super.initState();
    _moveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _syncDriverTarget(animate: false);
  }

  @override
  void didUpdateWidget(covariant HomeMiniLiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.driverLat != oldWidget.driverLat ||
        widget.driverLng != oldWidget.driverLng ||
        widget.driverHeading != oldWidget.driverHeading) {
      _syncDriverTarget(animate: true);
      if (_mapReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitCameraBounds();
        });
      }
    }
  }

  @override
  void dispose() {
    _moveController.dispose();
    super.dispose();
  }

  latlong.LatLng? _currentDriverPoint() {
    if (_toDriver == null) return null;
    if (_fromDriver == null) return _toDriver;
    final t = Curves.easeInOut.transform(_moveController.value);
    return latlong.LatLng(
      _fromDriver!.latitude +
          (_toDriver!.latitude - _fromDriver!.latitude) * t,
      _fromDriver!.longitude +
          (_toDriver!.longitude - _fromDriver!.longitude) * t,
    );
  }

  double _currentHeadingRad() {
    final t = Curves.easeInOut.transform(_moveController.value);
    double diff = (_toHeading - _fromHeading) % 360.0;
    if (diff > 180.0) diff -= 360.0;
    if (diff < -180.0) diff += 360.0;
    return (_fromHeading + diff * t) * (math.pi / 180.0);
  }

  void _syncDriverTarget({required bool animate}) {
    if (!_valid(widget.driverLat, widget.driverLng)) return;
    final next = latlong.LatLng(widget.driverLat!, widget.driverLng!);
    final nextHeading =
        (widget.driverHeading != null && widget.driverHeading!.isFinite)
            ? (widget.driverHeading! % 360.0)
            : _toHeading;
    if (!animate || _toDriver == null) {
      _fromDriver = next;
      _toDriver = next;
      _fromHeading = nextHeading;
      _toHeading = nextHeading;
      _moveController.value = 1.0;
      return;
    }
    _fromDriver = _currentDriverPoint() ?? _toDriver;
    _toDriver = next;
    _fromHeading = _toHeading;
    _toHeading = nextHeading;
    _moveController.forward(from: 0.0);
  }

  List<latlong.LatLng> _activeCoordinates() {
    final pts = <latlong.LatLng>[];
    if (_valid(widget.pickupLat, widget.pickupLng)) {
      pts.add(latlong.LatLng(widget.pickupLat, widget.pickupLng));
    }
    if (_valid(widget.driverLat, widget.driverLng)) {
      pts.add(latlong.LatLng(widget.driverLat!, widget.driverLng!));
    }
    if (_valid(widget.dropoffLat, widget.dropoffLng)) {
      pts.add(latlong.LatLng(widget.dropoffLat, widget.dropoffLng));
    }
    return pts;
  }

  void _fitCameraBounds() {
    if (!_mapReady) return;
    final pts = _activeCoordinates();
    if (pts.isEmpty) return;
    try {
      if (pts.length == 1) {
        _mapController.move(pts.first, 15.2);
        return;
      }
      final sameSpot = pts.every(
        (p) =>
            (p.latitude - pts.first.latitude).abs() < 0.0003 &&
            (p.longitude - pts.first.longitude).abs() < 0.0003,
      );
      if (sameSpot) {
        _mapController.move(pts.first, 15.5);
        return;
      }
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(28, 36, 28, 20),
          maxZoom: 16.0,
        ),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final hasPickup = _valid(widget.pickupLat, widget.pickupLng);
    final hasDropoff = _valid(widget.dropoffLat, widget.dropoffLng);
    final hasDriverCoord = _valid(widget.driverLat, widget.driverLng);
    final canRenderOsm =
        widget.useLiveOsm && (hasPickup || hasDropoff || hasDriverCoord);

    if (canRenderOsm) {
      final pts = _activeCoordinates();
      final center = hasDriverCoord
          ? latlong.LatLng(widget.driverLat!, widget.driverLng!)
          : pts.first;
      return IgnorePointer(
        child: AnimatedBuilder(
          animation: _moveController,
          builder: (context, _) {
            final driverPt = _currentDriverPoint();
            final polyPoints = <latlong.LatLng>[
              if (hasPickup && widget.progressStep < 3)
                latlong.LatLng(widget.pickupLat, widget.pickupLng),
              ?driverPt,
              if (hasPickup && driverPt == null)
                latlong.LatLng(widget.pickupLat, widget.pickupLng),
              if (hasDropoff)
                latlong.LatLng(widget.dropoffLat, widget.dropoffLng),
            ];

            return FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 14.5,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
                onMapReady: () {
                  _mapReady = true;
                  _fitCameraBounds();
                },
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.rideon.customer',
                ),
                if (polyPoints.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: polyPoints,
                        strokeWidth: 3.5,
                        color: AppColors.primary,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (hasPickup)
                      Marker(
                        point:
                            latlong.LatLng(widget.pickupLat, widget.pickupLng),
                        width: 24,
                        height: 24,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.radio_button_checked_rounded,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    if (hasDropoff)
                      Marker(
                        point: latlong.LatLng(
                          widget.dropoffLat,
                          widget.dropoffLng,
                        ),
                        width: 26,
                        height: 26,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFE53935),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.location_on_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    if (driverPt != null)
                      Marker(
                        point: driverPt,
                        width: 96,
                        height: 36,
                        child: Center(
                          child: _DriverMovingPin(
                            label: widget.driverLabel,
                            headingRad: widget.driverHeading != null
                                ? _currentHeadingRad()
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      );
    }

    // Proportional vector mini-map fallback (offline / tests / unset coordinates)
    final double driverX = widget.progressStep >= 3
        ? 0.62
        : (widget.progressStep == 2 ? 0.42 : 0.24);
    final double driverY = widget.progressStep >= 3
        ? 0.44
        : (widget.progressStep == 2 ? 0.56 : 0.64);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return ColoredBox(
          color: context.trackerIsDark
              ? const Color(0xFF1F2A30)
              : const Color(0xFFE6EFEC),
          child: Stack(
            children: [
              CustomPaint(
                size: Size(w, h),
                painter: _MiniMapFallbackPainter(
                  isDark: context.trackerIsDark,
                ),
              ),
              Positioned(
                left: w * 0.16,
                top: h * 0.62,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
              Positioned(
                left: w * 0.78,
                top: h * 0.34,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE53935),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    Icons.location_on_rounded,
                    size: 11,
                    color: Colors.white,
                  ),
                ),
              ),
              if (widget.hasDriver)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut,
                  left: (w * driverX).clamp(8.0, math.max(8.0, w - 92.0)),
                  top: (h * driverY).clamp(36.0, math.max(36.0, h - 32.0)),
                  child: _DriverMovingPin(label: widget.driverLabel),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DriverMovingPin extends StatelessWidget {
  final String label;
  final double? headingRad;

  const _DriverMovingPin({
    required this.label,
    this.headingRad,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        color: const Color(0xFF17152B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (headingRad != null)
            Transform.rotate(
              angle: headingRad!,
              child: const Icon(
                Icons.navigation_rounded,
                size: 13,
                color: Color(0xFFFFD54F),
              ),
            )
          else
            const Icon(
              Icons.two_wheeler_rounded,
              size: 13,
              color: Color(0xFFFFD54F),
            ),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 58),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.roboto(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniMapFallbackPainter extends CustomPainter {
  final bool isDark;

  const _MiniMapFallbackPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : const Color(0xFFCBDAD5)
      ..strokeWidth = 9
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(0, size.height * 0.70),
      Offset(size.width, size.height * 0.70),
      roadPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.42),
      Offset(size.width, size.height * 0.42),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.50, 0),
      Offset(size.width * 0.50, size.height),
      roadPaint,
    );

    final routePaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..moveTo(size.width * 0.19, size.height * 0.70)
      ..lineTo(size.width * 0.50, size.height * 0.70)
      ..lineTo(size.width * 0.50, size.height * 0.42)
      ..lineTo(size.width * 0.81, size.height * 0.42);
    canvas.drawPath(path, routePaint);
  }

  @override
  bool shouldRepaint(covariant _MiniMapFallbackPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
