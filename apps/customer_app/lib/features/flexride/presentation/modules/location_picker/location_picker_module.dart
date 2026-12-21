import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'location_picker_inputs_card.dart';
import 'location_picker_results_list.dart';

class LocationPickerModule extends StatefulWidget {
  final TextEditingController pickupController;
  final TextEditingController destinationController;
  final Function(String address) onSelectSavedAddress;
  final VoidCallback onPickViaMap;
  final VoidCallback onProceedToVehicles;
  final OsmNominatimService? nominatimService;
  final void Function({
    bool isPickup,
    required String address,
    double? lat,
    double? lng,
  })? onPlaceCoordinatesSelected;

  const LocationPickerModule({
    super.key,
    required this.pickupController,
    required this.destinationController,
    required this.onSelectSavedAddress,
    required this.onPickViaMap,
    required this.onProceedToVehicles,
    this.nominatimService,
    this.onPlaceCoordinatesSelected,
  });

  @override
  State<LocationPickerModule> createState() => _LocationPickerModuleState();
}

class _LocationPickerModuleState extends State<LocationPickerModule> {
  final FocusNode _pickupFocusNode = FocusNode();
  final FocusNode _destinationFocusNode = FocusNode();
  bool _isSearchingPickup = false;
  bool _isSearchingDestination = false;

  late final OsmNominatimService _nominatim =
      widget.nominatimService ?? OsmNominatimService.instance;
  Timer? _debounceTimer;
  int _searchGeneration = 0;
  bool _isLoadingOsm = false;
  bool _isLoadingGps = false;
  String _lastOsmQuery = '';
  List<OsmPlaceResult> _osmResults = const [];
  List<Map<String, dynamic>> _savedApiAddresses = const [];
  LatLng? _userLatLng;

  static const List<Map<String, dynamic>> savedAddresses = [
    {
      'label': 'Rumah',
      'dist': '0 km',
      'addr': 'Alamat Rumah Belum Diatur',
      'asset': 'assets/icons/places/ic_place_rumah.png',
      'icon': Icons.home_rounded,
    },
    {
      'label': 'Kantor',
      'dist': '8,9 km',
      'addr': 'Alamat Kantor Belum Diatur',
      'asset': 'assets/icons/places/ic_place_kantor.png',
      'icon': Icons.business_center_rounded,
    },
    {
      'label': 'Pusat Belanja',
      'dist': '5,7 km',
      'addr': 'Lokasi Pusat Perbelanjaan',
      'asset': 'assets/icons/places/ic_place_mall.png',
      'icon': Icons.shopping_bag_rounded,
    },
  ];

  @override
  void initState() {
    super.initState();
    _pickupFocusNode.addListener(_onFocusChanged);
    _destinationFocusNode.addListener(_onFocusChanged);
    widget.pickupController.addListener(_onTextChanged);
    widget.destinationController.addListener(_onTextChanged);
    _loadInitialContext();
  }

  Future<void> _loadInitialContext() async {
    OsmNominatimService.loadSavedAddresses().then((saved) {
      if (!mounted) return;
      setState(() => _savedApiAddresses = saved);
    });
    final pos = await OsmNominatimService.requestAndGetUserPosition();
    if (!mounted || pos == null) return;
    setState(() => _userLatLng = pos);
  }

  void _onFocusChanged() {
    if (!mounted) return;
    setState(() {
      _isSearchingPickup = _pickupFocusNode.hasFocus;
      _isSearchingDestination = _destinationFocusNode.hasFocus;
    });
    final activeQuery = _activeQuery;
    if (activeQuery.length >= 2 && activeQuery != _lastOsmQuery) {
      _scheduleOsmSearch(activeQuery);
    }
  }

  void _onTextChanged() {
    if (!mounted) return;
    setState(() {});
    final activeQuery = _activeQuery;
    if (activeQuery != _lastOsmQuery) {
      _scheduleOsmSearch(activeQuery);
    }
  }

  String get _activeQuery {
    if (_isSearchingPickup) return widget.pickupController.text.trim();
    if (_isSearchingDestination) {
      return widget.destinationController.text.trim();
    }
    return '';
  }

  void _scheduleOsmSearch(String query) {
    _debounceTimer?.cancel();
    final gen = ++_searchGeneration;

    if (query.length < 2) {
      setState(() {
        _lastOsmQuery = query;
        _isLoadingOsm = false;
        _osmResults = const [];
      });
      return;
    }

    setState(() {
      _lastOsmQuery = query;
      _isLoadingOsm = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 450), () async {
      final results = await _nominatim.searchPlaces(
        query,
        nearLat: _userLatLng?.latitude,
        nearLng: _userLatLng?.longitude,
        limit: 6,
      );
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _isLoadingOsm = false;
        _osmResults = results;
      });
    });
  }

  Future<void> _fillPickupFromGps() async {
    setState(() => _isLoadingGps = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Layanan GPS perangkat belum aktif.')),
        );
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Izin akses lokasi ditolak.')),
        );
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      _userLatLng = LatLng(position.latitude, position.longitude);

      String detectedAddress =
          'Koordinat ${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}';
      try {
        final placemarks = await Geocoding().placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = <String>[
            if ((p.street ?? '').isNotEmpty && !p.street!.contains('+'))
              p.street!,
            if ((p.subLocality ?? '').isNotEmpty) p.subLocality!,
            if ((p.locality ?? '').isNotEmpty) p.locality!,
            if ((p.subAdministrativeArea ?? '').isNotEmpty)
              p.subAdministrativeArea!,
          ];
          if (parts.isNotEmpty) {
            detectedAddress = parts.toSet().join(', ');
          }
        }
      } catch (_) {}

      if (!mounted) return;
      widget.pickupController.text = detectedAddress;
      widget.onPlaceCoordinatesSelected?.call(
        isPickup: true,
        address: detectedAddress,
        lat: position.latitude,
        lng: position.longitude,
      );
      _pickupFocusNode.unfocus();
      setState(() => _isSearchingPickup = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membaca GPS: $e')),
      );
    } finally {
      if (mounted) setState(() => _isLoadingGps = false);
    }
  }

  List<Map<String, dynamic>> _matchingSavedAddresses(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final source = _savedApiAddresses.isNotEmpty
        ? _savedApiAddresses
        : (CustomerApiService.enableLocalFallback ? savedAddresses : const []);

    bool matchesPrefix(String text) {
      if (text.isEmpty) return false;
      final words = text.toLowerCase().split(RegExp(r'[\s,\.-]+'));
      return words.any((w) => w.startsWith(q));
    }

    final matches = <Map<String, dynamic>>[];
    for (final item in source) {
      final label = (item['label'] as String? ?? '').trim();
      final address =
          (item['address'] as String? ?? item['addr'] as String? ?? '').trim();
      if (matchesPrefix(label) || matchesPrefix(address)) {
        matches.add({
          'label': label.isNotEmpty ? label : 'Alamat Tersimpan',
          'addr': address,
          'asset': item['asset'] ?? _assetForLabel(label),
          'icon': item['icon'] ?? _iconForLabel(label),
          'lat': item['lat'],
          'lng': item['lng'],
        });
      }
    }
    return matches;
  }

  List<Map<String, dynamic>> _buildDisplayAddresses() {
    if (CustomerApiService.enableLocalFallback) return savedAddresses;
    const distCalc = Distance();
    return _savedApiAddresses
        .where((a) => (a['address'] ?? '').toString().trim().isNotEmpty)
        .map((a) {
      final label = (a['label'] ?? 'Alamat Tersimpan').toString().trim();
      final address = (a['address'] ?? '').toString().trim();
      final lat = (a['lat'] as num?)?.toDouble();
      final lng = (a['lng'] as num?)?.toDouble();
      String distLabel = '';
      if (_userLatLng != null &&
          lat != null &&
          lng != null &&
          (lat != 0 || lng != 0)) {
        final km = distCalc.as(
          LengthUnit.Kilometer,
          _userLatLng!,
          LatLng(lat, lng),
        );
        distLabel = km < 1.0
            ? '${(km * 1000).round()} m'
            : '${km.toStringAsFixed(1)} km';
      }
      return <String, dynamic>{
        'label': label.isNotEmpty ? label : 'Alamat Tersimpan',
        'addr': address,
        'dist': distLabel,
        'lat': lat,
        'lng': lng,
        'asset': _assetForLabel(label),
        'icon': _iconForLabel(label),
      };
    }).toList();
  }

  String _assetForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'kantor':
        return 'assets/icons/places/ic_place_kantor.png';
      case 'mall centre':
        return 'assets/icons/places/ic_place_mall.png';
      default:
        return 'assets/icons/places/ic_place_rumah.png';
    }
  }

  IconData _iconForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'kantor':
        return Icons.business_center_rounded;
      case 'kost':
        return Icons.apartment_rounded;
      case 'mall centre':
        return Icons.shopping_bag_rounded;
      default:
        return Icons.home_rounded;
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _pickupFocusNode.removeListener(_onFocusChanged);
    _destinationFocusNode.removeListener(_onFocusChanged);
    widget.pickupController.removeListener(_onTextChanged);
    widget.destinationController.removeListener(_onTextChanged);
    _pickupFocusNode.dispose();
    _destinationFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isReady = widget.pickupController.text.trim().isNotEmpty &&
        widget.destinationController.text.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LocationPickerHeaderIllustration(),
          LocationPickerInputsCard(
            pickupController: widget.pickupController,
            destinationController: widget.destinationController,
            pickupFocusNode: _pickupFocusNode,
            destinationFocusNode: _destinationFocusNode,
            isLoadingGps: _isLoadingGps,
            isSearchingDestination: _isSearchingDestination,
            onFillPickupFromGps: _fillPickupFromGps,
            onPickViaMap: widget.onPickViaMap,
          ),
          const SizedBox(height: 16),
          if ((_isSearchingPickup || _isSearchingDestination) &&
              _activeQuery.isNotEmpty)
            LocationPickerSuggestionsList(
              query: _activeQuery,
              isPickup: _isSearchingPickup,
              isLoadingOsm: _isLoadingOsm,
              savedMatches: _matchingSavedAddresses(_activeQuery),
              osmResults: _osmResults,
              onApplyChoice: (value, {lat, lng}) {
                final isPickup = _isSearchingPickup;
                widget.onPlaceCoordinatesSelected?.call(
                  isPickup: isPickup,
                  address: value,
                  lat: lat,
                  lng: lng,
                );
                if (isPickup) {
                  widget.pickupController.text = value;
                  _pickupFocusNode.unfocus();
                  setState(() => _isSearchingPickup = false);
                } else {
                  widget.destinationController.text = value;
                  _destinationFocusNode.unfocus();
                  setState(() => _isSearchingDestination = false);
                }
              },
            )
          else ...[
            Text(
              'Alamat Favorit & Riwayat Cepat',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
            ),
            const SizedBox(height: 12),
            LocationPickerSavedAddressesList(
              displayAddresses: _buildDisplayAddresses(),
              onSelectAddress: (addrText, lat, lng) {
                widget.pickupController.text = addrText;
                widget.onSelectSavedAddress(addrText);
                widget.onPlaceCoordinatesSelected?.call(
                  isPickup: true,
                  address: addrText,
                  lat: lat,
                  lng: lng,
                );
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.center,
              child: GestureDetector(
                onTap: isReady ? widget.onProceedToVehicles : null,
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  decoration: BoxDecoration(
                    color: isReady
                        ? const Color(0xFF17152B)
                        : const Color(0xFFC4C2CF),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: isReady
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.15),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Lanjut Pilih Kendaraan',
                        style: GoogleFonts.roboto(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isReady
                              ? Colors.white
                              : const Color(0xFF7E7B8E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
