import 'package:flutter/material.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/features/flexride/presentation/modules/map/simulated_map_view.dart';

/// Shared live OSM map background for all FlexSend tracking stages,
/// with graceful fallback to the static asset when coordinates are absent.
class FlexSendTrackingMap extends StatelessWidget {
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final double? driverHeading;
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
    this.driverHeading,
    this.driverLabel,
    this.isArrived = false,
  });

  bool _hasValidCoord(double? lat, double? lng) =>
      lat != null && lng != null && (lat != 0.0 || lng != 0.0);

  @override
  Widget build(BuildContext context) {
    final hasPickup = _hasValidCoord(pickupLat, pickupLng);
    final hasDropoff = _hasValidCoord(dropoffLat, dropoffLng);
    final hasDriver = _hasValidCoord(driverLat, driverLng);

    if (hasPickup || hasDropoff || hasDriver) {
      return SimulatedMapView(
        useLiveOsm: true,
        showRoute: hasPickup && hasDropoff,
        showDriver: hasDriver,
        isArrived: isArrived,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: dropoffLat,
        dropoffLng: dropoffLng,
        driverLat: driverLat,
        driverLng: driverLng,
        driverHeading: driverHeading,
        driverLabel: driverLabel,
      );
    }

    return Image.asset(
      AppAssets.mapFlexSend,
      fit: BoxFit.cover,
    );
  }
}
