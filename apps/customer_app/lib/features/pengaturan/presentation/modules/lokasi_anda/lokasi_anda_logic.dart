import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/order_location.dart';

import '../../../../../core/services/customer_api_service.dart';
import '../../../../../core/services/osm_nominatim_service.dart';

/// Business logic for Lokasi Anda GPS & Saved Places backed by REST API.
class LokasiAndaLogic {
  LokasiAndaLogic();

  Future<Map<String, dynamic>?> loadSavedLocation() async {
    final addresses = await OsmNominatimService.loadSavedAddresses();
    if (addresses.isEmpty) return null;
    final first = addresses.firstWhere(
      (a) => a['is_default'] == true,
      orElse: () => addresses.first,
    );
    return {...first, 'latitude': first['lat'], 'longitude': first['lng']};
  }

  Future<Position?> getCurrentPosition() => OsmNominatimService.positionFix(
    requestPermission: true,
    currentOnly: true,
  );

  Future<String?> reverseGeocode(double lat, double lng) =>
      OsmNominatimService.instance.reverseGeocode(lat, lng);

  Future<void> saveLocation({
    required LatLng position,
    required String address,
    required String label,
    required String note,
  }) async {
    final api = CustomerApiService();
    if (!api.hasSession) {
      throw CustomerApiException('Masuk untuk menyimpan alamat');
    }
    if (address.trim().isEmpty ||
        !OrderLocation.validPoint(position.latitude, position.longitude)) {
      throw CustomerApiException('Konfirmasi pin alamat terlebih dahulu.');
    }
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
