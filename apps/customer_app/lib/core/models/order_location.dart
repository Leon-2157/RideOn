import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

enum PinSource { saved, search, destination, manual, gps }

/// A map's initial camera is never evidence of a chosen pin or user position.
class OrderLocation {
  static const mapCenter = LatLng(-2.5, 118);
  static const maxGpsAge = Duration(minutes: 2);
  static const maxAccuracyMeters = 50;

  final String label;
  final String address;
  final LatLng pin;
  final PinSource source;
  final DateTime updatedAt;
  final String notes;

  OrderLocation._(
    this.label,
    this.address,
    this.pin,
    this.source,
    this.updatedAt,
    this.notes,
  );

  static bool validCoordinates(double? lat, double? lng) =>
      lat != null &&
      lng != null &&
      lat.isFinite &&
      lng.isFinite &&
      lat.abs() <= 90 &&
      lng.abs() <= 180 &&
      (lat != 0 || lng != 0);

  static bool validPoint(double? lat, double? lng) =>
      validCoordinates(lat, lng) &&
      (lat != mapCenter.latitude || lng != mapCenter.longitude);

  static bool _fresh(DateTime time, DateTime now) =>
      !time.isAfter(now) && now.difference(time) < maxGpsAge;

  // Return null to ignore a stale event. An accepted offline event clears the pin
  // and still advances the timestamp so an older online event cannot revive it.
  static ({int timestamp, LatLng? pin})? driverUpdate(
    Map<dynamic, dynamic> raw,
    String driverId,
    int lastTimestamp, {
    DateTime? now,
  }) {
    final timestamp = raw['updated_at'];
    final time = now ?? DateTime.now();
    if (raw['driver_id'] != driverId ||
        timestamp is! int ||
        timestamp <= lastTimestamp ||
        timestamp > time.millisecondsSinceEpoch) {
      return null;
    }
    final lat = raw['lat'];
    final lng = raw['lng'];
    final visible =
        raw['is_online'] == true &&
        time.millisecondsSinceEpoch - timestamp < maxGpsAge.inMilliseconds &&
        lat is num &&
        lng is num &&
        validPoint(lat.toDouble(), lng.toDouble());
    return (
      timestamp: timestamp,
      pin: visible ? LatLng(lat.toDouble(), lng.toDouble()) : null,
    );
  }

  static bool usableFix(Position fix, {DateTime? now}) =>
      validPoint(fix.latitude, fix.longitude) &&
      _fresh(fix.timestamp, now ?? DateTime.now()) &&
      fix.accuracy.isFinite &&
      fix.accuracy > 0 &&
      fix.accuracy <= maxAccuracyMeters;

  static OrderLocation? select({
    required String label,
    required String address,
    required double? lat,
    required double? lng,
    required PinSource source,
    String notes = '',
    DateTime? updatedAt,
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    final text = address.trim();
    if (text.isEmpty ||
        text.toLowerCase().contains('belum diatur') ||
        !validPoint(lat, lng) ||
        (source == PinSource.gps &&
            (updatedAt == null || !_fresh(updatedAt, time)))) {
      return null;
    }
    return OrderLocation._(
      label.trim(),
      text,
      LatLng(lat!, lng!),
      source,
      updatedAt ?? time,
      notes.trim(),
    );
  }

  bool matches(String text, {DateTime? now}) =>
      address == text.trim() &&
      (source != PinSource.gps || _fresh(updatedAt, now ?? DateTime.now()));
}
