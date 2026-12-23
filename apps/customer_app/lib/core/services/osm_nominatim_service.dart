import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/order_location.dart';
import 'customer_api_service.dart';
import 'customer_environment.dart';

/// Model hasil pencarian lokasi dari OpenStreetMap Nominatim API.
class OsmPlaceResult {
  final String placeId;
  final String title;
  final String subtitle;
  final String displayName;
  final double lat;
  final double lng;
  final String? category;
  final double? distanceKm;

  const OsmPlaceResult({
    required this.placeId,
    required this.title,
    required this.subtitle,
    required this.displayName,
    required this.lat,
    required this.lng,
    this.category,
    this.distanceKm,
  });

  /// String alamat ringkas yang nyaman dimasukkan ke form jemput / tujuan.
  String get formattedAddress {
    if (subtitle.isEmpty || title.toLowerCase() == subtitle.toLowerCase()) {
      return title;
    }
    return '$title, $subtitle';
  }

  String? get formattedDistance {
    if (distanceKm == null) return null;
    if (distanceKm! < 1.0) {
      return '${(distanceKm! * 1000).round()} m';
    }
    return '${distanceKm!.toStringAsFixed(1)} km';
  }
}

/// Service bersama untuk pencarian alamat & tempat via OpenStreetMap Nominatim
/// serta pembacaan alamat tersimpan pengguna dari REST API.
class OsmNominatimService {
  static final OsmNominatimService instance = OsmNominatimService._shared();

  static const String _userAgent =
      'RideOnCustomerApp/1.0 (https://github.com/Leon-2157/RideOn)';
  static const int _maxCacheEntries = 60;

  static const double defaultLat = -2.5;
  static const double defaultLng = 118.0;

  final Future<String> Function(Uri uri)? httpGetOverride;
  final HttpClient Function()? _createClient;
  final _cache = <(String, int), List<OsmPlaceResult>>{};
  (int, bool)? _cacheSession;

  OsmNominatimService({this.httpGetOverride}) : _createClient = null;

  OsmNominatimService._shared() : httpGetOverride = null, _createClient = null {
    CustomerApiService().sessionChanges.addListener(_cache.clear);
  }

  @visibleForTesting
  OsmNominatimService.withClient(HttpClient Function() createClient)
    : _createClient = createClient,
      httpGetOverride = null;

  bool get available => _host.isNotEmpty;
  String get _host => httpGetOverride != null || _createClient != null
      ? 'places.test.invalid'
      : CustomerEnvironment.places;

  // Restoring a signed-in session can change ownership without a new generation.
  static (int, bool) get _session {
    final api = CustomerApiService();
    return (api.sessionGeneration, api.hasSession);
  }

  /// Mencari tempat/jalan di Indonesia via OpenStreetMap Nominatim API.
  Future<List<OsmPlaceResult>> searchPlaces(
    String query, {
    double? nearLat,
    double? nearLng,
    int limit = 8,
  }) async {
    final session = _session;
    if (session != _cacheSession) {
      _cache.clear();
      _cacheSession = session;
    }
    final normalized = query.trim();
    if (normalized.length < 2 || !available) return const [];

    // Neither the request nor the cache should contain the user's origin.
    final cacheKey = (normalized.toLowerCase(), limit);
    final cached = _cache[cacheKey];
    if (cached != null) return withDistances(cached, nearLat, nearLng);
    final uri = Uri.https(_host, '/search', {
      'q': normalized,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': limit.toString(),
      'countrycodes': 'id',
      'accept-language': 'id',
    });

    try {
      final rawBody = await _performGet(uri);
      if (session != _session) return const [];
      final decoded = jsonDecode(rawBody);
      if (decoded is! List) {
        throw const FormatException('Respons pencarian tempat tidak valid');
      }

      final results = <OsmPlaceResult>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final lat = double.tryParse(item['lat']?.toString() ?? '');
        final lng = double.tryParse(item['lon']?.toString() ?? '');
        final displayName = (item['display_name'] as String? ?? '').trim();
        if (lat == null ||
            lng == null ||
            !OrderLocation.validPoint(lat, lng) ||
            displayName.isEmpty) {
          continue;
        }

        final parsed = _parseTitleAndSubtitle(item, displayName);

        results.add(
          OsmPlaceResult(
            placeId: item['place_id']?.toString() ?? displayName,
            title: parsed.$1,
            subtitle: parsed.$2,
            displayName: displayName,
            lat: lat,
            lng: lng,
            category: item['type'] as String? ?? item['category'] as String?,
          ),
        );
      }

      if (results.isEmpty) return const [];
      if (_cache.length >= _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      final places = List<OsmPlaceResult>.unmodifiable(results);
      _cache[cacheKey] = places;
      return withDistances(places, nearLat, nearLng);
    } catch (_) {
      if (session != _session) return const [];
      throw CustomerApiException('Pencarian tempat tidak tersedia.');
    }
  }

  static List<OsmPlaceResult> withDistances(
    List<OsmPlaceResult> places,
    double? lat,
    double? lng,
  ) {
    if (!OrderLocation.validPoint(lat, lng)) return places;
    return [
      for (final place in places)
        OsmPlaceResult(
          placeId: place.placeId,
          title: place.title,
          subtitle: place.subtitle,
          displayName: place.displayName,
          lat: place.lat,
          lng: place.lng,
          category: place.category,
          distanceKm:
              Geolocator.distanceBetween(lat!, lng!, place.lat, place.lng) /
              1000,
        ),
    ];
  }

  /// A pin is not an address. Only a successful lookup can supply one.
  Future<String?> reverseGeocode(double lat, double lng) async {
    if (!available || !OrderLocation.validCoordinates(lat, lng)) return null;
    final session = _session;
    final uri = Uri.https(_host, '/reverse', {
      'lat': lat.toString(),
      'lon': lng.toString(),
      'format': 'jsonv2',
      'addressdetails': '1',
      'accept-language': 'id',
    });
    try {
      final rawBody = await _performGet(uri);
      if (session != _session) return null;
      final decoded = jsonDecode(rawBody);
      if (decoded is Map<String, dynamic> && !decoded.containsKey('error')) {
        final displayName = (decoded['display_name'] as String? ?? '').trim();
        if (displayName.isNotEmpty) {
          final parsed = _parseTitleAndSubtitle(decoded, displayName);
          if (parsed.$2.isNotEmpty &&
              parsed.$1.toLowerCase() != parsed.$2.toLowerCase()) {
            return '${parsed.$1}, ${parsed.$2}';
          }
          return parsed.$1;
        }
      }
    } catch (_) {
      // Provider errors can include the full URI, including coordinates.
    }
    return null;
  }

  Future<String> _performGet(Uri uri) async {
    if (httpGetOverride != null) {
      return httpGetOverride!(uri);
    }

    final client = (_createClient?.call() ?? HttpClient())
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 6));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      if (response.statusCode != 200) {
        throw HttpException('Nominatim HTTP ${response.statusCode}');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
    } finally {
      client.close(force: true);
    }
  }

  (String, String) _parseTitleAndSubtitle(
    Map<String, dynamic> item,
    String displayName,
  ) {
    final explicitName = (item['name'] as String? ?? '').trim();
    final parts = displayName
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final address = item['address'];
    String title = explicitName;
    if (title.isEmpty && address is Map<String, dynamic>) {
      title =
          (address['road'] ??
                  address['amenity'] ??
                  address['shop'] ??
                  address['tourism'] ??
                  address['village'] ??
                  address['suburb'] ??
                  '')
              .toString()
              .trim();
    }
    if (title.isEmpty) {
      title = parts.isNotEmpty ? parts.first : displayName;
    }

    final subtitleParts = <String>[];
    if (address is Map<String, dynamic>) {
      for (final key in [
        'road',
        'village',
        'suburb',
        'city_district',
        'city',
        'town',
        'county',
        'state',
      ]) {
        final val = (address[key] as String? ?? '').trim();
        if (val.isNotEmpty &&
            val.toLowerCase() != title.toLowerCase() &&
            !subtitleParts.contains(val)) {
          subtitleParts.add(val);
        }
        if (subtitleParts.length >= 3) break;
      }
    }

    if (subtitleParts.isEmpty && parts.length > 1) {
      subtitleParts.addAll(
        parts.where((p) => p.toLowerCase() != title.toLowerCase()).take(3),
      );
    }

    return (title, subtitleParts.join(', '));
  }

  static (int, bool)? _requestedSession;

  static Future<bool> hasGpsAccess({bool requestPermission = false}) async {
    final session = _session;
    try {
      if (!await Geolocator.isLocationServiceEnabled() || session != _session) {
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (requestPermission &&
          permission == LocationPermission.denied &&
          _requestedSession != session &&
          session == _session) {
        _requestedSession = session;
        permission = await Geolocator.requestPermission();
      }
      return session == _session &&
          (permission == LocationPermission.whileInUse ||
              permission == LocationPermission.always);
    } catch (_) {
      return false;
    }
  }

  static Future<Position?> positionFix({
    bool requestPermission = false,
    bool currentOnly = false,
  }) async {
    final session = _session;
    if (!await hasGpsAccess(requestPermission: requestPermission) ||
        session != _session) {
      return null;
    }
    if (!currentOnly) {
      Position? last;
      try {
        last = await Geolocator.getLastKnownPosition();
      } catch (_) {
        // Last-known fixes are not supported on every platform.
      }
      // Permission or the active account may change while the OS locates us.
      if (session != _session || !await hasGpsAccess()) return null;
      if (last != null && OrderLocation.usableFix(last)) return last;
    }
    try {
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: currentOnly ? 10 : 5),
        ),
      );
      if (session != _session || !await hasGpsAccess()) return null;
      return OrderLocation.usableFix(fix) ? fix : null;
    } catch (_) {
      return null;
    }
  }

  static Future<LatLng?> tryGetKnownUserPosition() async {
    final fix = await positionFix();
    return fix == null ? null : LatLng(fix.latitude, fix.longitude);
  }

  static Future<LatLng?> requestAndGetUserPosition() async {
    final fix = await positionFix(requestPermission: true);
    return fix == null ? null : LatLng(fix.latitude, fix.longitude);
  }

  static Future<List<Map<String, dynamic>>> loadSavedAddresses() async {
    final api = CustomerApiService();
    if (!api.hasSession) return [];
    final generation = api.sessionGeneration;
    try {
      final addresses = await api.getSavedAddresses();
      if (generation != api.sessionGeneration) return [];
      return addresses.map((a) => a.toJson()).toList();
    } catch (_) {
      return [];
    }
  }
}
