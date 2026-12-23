import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/features/flexride/presentation/modules/map/simulated_map_view.dart';

class FoodTrackingMap extends StatelessWidget {
  final int trackingStep;
  final String restaurantName;
  final String deliveryAddress;
  final String driverMarkerLabel;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final bool allowSimulation;

  const FoodTrackingMap({
    super.key,
    required this.trackingStep,
    required this.restaurantName,
    required this.deliveryAddress,
    required this.driverMarkerLabel,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.driverLat,
    this.driverLng,
    this.allowSimulation = true,
  });

  @override
  Widget build(BuildContext context) {
    final hasPickup = OrderLocation.validPoint(pickupLat, pickupLng);
    final hasDropoff = OrderLocation.validPoint(dropoffLat, dropoffLng);
    final hasDriver = OrderLocation.validPoint(driverLat, driverLng);

    if (hasPickup || hasDropoff || hasDriver) {
      return SimulatedMapView(
        useLiveOsm: true,
        showMapTiles: false,
        showRoute: hasPickup && hasDropoff,
        showDriver: hasDriver,
        isArrived: trackingStep >= 3,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: dropoffLat,
        dropoffLng: dropoffLng,
        driverLat: driverLat,
        driverLng: driverLng,
        driverLabel: driverMarkerLabel,
      );
    }
    if (!allowSimulation) {
      return const ColoredBox(color: Color(0xFFE5EDEB));
    }

    double driverLeftRatio = 0.32;
    double driverTopRatio = 0.50;

    if (trackingStep == 1) {
      driverLeftRatio = 0.22;
      driverTopRatio = 0.62;
    } else if (trackingStep == 2) {
      driverLeftRatio = 0.52;
      driverTopRatio = 0.38;
    } else if (trackingStep == 3) {
      driverLeftRatio = 0.76;
      driverTopRatio = 0.24;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;

        return Container(
          color: const Color(0xFFE5EDEB),
          child: Stack(
            children: [
              CustomPaint(size: Size(w, h), painter: _FoodMapPainter()),
              Positioned(
                left: w * 0.14,
                top: h * 0.60,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0xFF6B48FC),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.storefront_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [
                          BoxShadow(color: Colors.black12, blurRadius: 4),
                        ],
                      ),
                      child: Text(
                        restaurantName.length > 15
                            ? '${restaurantName.substring(0, 14)}...'
                            : restaurantName,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF17152B),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: w * 0.72,
                top: h * 0.16,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0xFFE83535),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.home_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [
                          BoxShadow(color: Colors.black12, blurRadius: 4),
                        ],
                      ),
                      child: Text(
                        deliveryAddress.length > 16
                            ? '${deliveryAddress.substring(0, 15)}...'
                            : deliveryAddress,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF17152B),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 1200),
                curve: Curves.easeInOutCubic,
                left: w * driverLeftRatio,
                top: h * driverTopRatio,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black38,
                        blurRadius: 6,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.delivery_dining_rounded,
                        color: Color(0xFFFFD700),
                        size: 15,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        driverMarkerLabel,
                        style: GoogleFonts.roboto(
                          fontSize: 9,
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
      },
    );
  }
}

class _FoodMapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..color = const Color(0xFF0F3D39).withValues(alpha: 0.85)
      ..strokeWidth = 12
      ..style = PaintingStyle.stroke;

    final riverPaint = Paint()
      ..color = const Color(0xFFBCE3F7)
      ..strokeWidth = 20
      ..style = PaintingStyle.stroke;

    final riverPath = Path()
      ..moveTo(0, size.height * 0.40)
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 0.45,
        size.width,
        size.height * 0.38,
      );
    canvas.drawPath(riverPath, riverPaint);

    canvas.drawLine(
      Offset(size.width * 0.22, 0),
      Offset(size.width * 0.22, size.height),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.55, 0),
      Offset(size.width * 0.55, size.height),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.78, 0),
      Offset(size.width * 0.78, size.height),
      roadPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.25),
      Offset(size.width, size.height * 0.25),
      roadPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.65),
      Offset(size.width, size.height * 0.65),
      roadPaint,
    );

    final routePaint = Paint()
      ..color = const Color(0xFF6B48FC)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final routePath = Path()
      ..moveTo(size.width * 0.22, size.height * 0.65)
      ..lineTo(size.width * 0.55, size.height * 0.65)
      ..lineTo(size.width * 0.55, size.height * 0.25)
      ..lineTo(size.width * 0.78, size.height * 0.25);

    canvas.drawPath(routePath, routePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
