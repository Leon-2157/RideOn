import 'package:flutter/material.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/features/flexride/presentation/modules/map/simulated_map_view.dart';

/// Map overlays from the accepted order snapshot and its current REST fix.
class FlexSendTrackingMap extends StatelessWidget {
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final String? driverLabel;
  final bool isArrived;

  const FlexSendTrackingMap({
    super.key,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.driverLat,
    this.driverLng,
    this.driverLabel,
    this.isArrived = false,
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
        isArrived: isArrived,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: dropoffLat,
        dropoffLng: dropoffLng,
        driverLat: driverLat,
        driverLng: driverLng,
        driverLabel: driverLabel,
      );
    }

    return const ColoredBox(color: Color(0xFFE5EDEB));
  }
}
