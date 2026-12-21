import 'dart:convert';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../../core/services/customer_api_service.dart';
import '../../../../../core/services/osm_nominatim_service.dart';

/// Business logic for Lokasi Anda GPS & Saved Places backed by REST API + SharedPreferences.
class LokasiAndaLogic {
  static const String _kLocalSavedAddr = 'customer_primary_saved_address';

  LokasiAndaLogic();

  Future<Map<String, dynamic>?> loadSavedLocation() async {
    final api = CustomerApiService();
    if (api.hasSession && !CustomerApiService.enableLocalFallback) {
      try {
        final list = await api.getSavedAddresses();
        if (list.isNotEmpty) {
          final first = list.first;
          return {
            'id': first.id,
            'latitude': first.lat,
            'longitude': first.lng,
            'lat': first.lat,
            'lng': first.lng,
            'address': first.address,
            'label': first.label,
            'note': first.note,
          };
        }
      } catch (_) {}
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kLocalSavedAddr);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<Position> getCurrentPosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw 'Layanan GPS belum aktif. Silakan aktifkan lokasi perangkat Anda.';
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw 'Izin akses lokasi ditolak oleh pengguna.';
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw 'Izin akses lokasi diblokir permanen. Aktifkan lewat Pengaturan Aplikasi.';
    }

    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      ),
    );
  }

  Future<String?> reverseGeocode(double lat, double lng) async {
    try {
      final geocoding = Geocoding();
      List<Placemark> placemarks =
          await geocoding.placemarkFromCoordinates(lat, lng);
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final List<String> addressParts = [];

        if (p.street != null &&
            p.street!.isNotEmpty &&
            !p.street!.contains('+')) {
          addressParts.add(p.street!);
        } else if (p.name != null && p.name!.isNotEmpty) {
          addressParts.add(p.name!);
        }

        if (p.subLocality != null && p.subLocality!.isNotEmpty) {
          addressParts.add(p.subLocality!);
        }
        if (p.locality != null && p.locality!.isNotEmpty) {
          addressParts.add(p.locality!);
        }
        if (p.subAdministrativeArea != null &&
            p.subAdministrativeArea!.isNotEmpty) {
          addressParts.add(p.subAdministrativeArea!);
        }

        if (addressParts.isNotEmpty) {
          return addressParts.join(', ');
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveLocation({
    required LatLng position,
    required String address,
    required String label,
    required String note,
  }) async {
    final payload = {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'lat': position.latitude,
      'lng': position.longitude,
      'address': address,
      'label': label,
      'note': note,
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLocalSavedAddr, jsonEncode(payload));
      await OsmNominatimService.saveCachedAddresses([payload]);
    } catch (_) {}

    final api = CustomerApiService();
    if (api.hasSession && !CustomerApiService.enableLocalFallback) {
      await api.saveAddress(
        label: label,
        address: address,
        note: note,
        lat: position.latitude,
        lng: position.longitude,
        isDefault: true,
      );
    }
  }
}
