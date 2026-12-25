import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rideon/core/models/checkout_availability.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';
import "package:rideon/core/models/order_location.dart";
import "package:rideon/core/widgets/order_pin_sheet.dart";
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
  final VoidCallback? onPickViaMap;
  final OrderLocation? pickup;
  final OrderLocation? destination;
  final void Function(bool pickup, OrderLocation selection)? onPinSelected;
  final VoidCallback onProceedToVehicles;
  final OsmNominatimService? nominatimService;
  final void Function({
    bool isPickup,
    required String address,
    double? lat,
    double? lng,
  })?
  onPlaceCoordinatesSelected;

  const LocationPickerModule({
    super.key,
    required this.pickupController,
    required this.destinationController,
    required this.onSelectSavedAddress,
    this.onPickViaMap,
    this.pickup,
    this.destination,
    this.onPinSelected,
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
  OrderLocation? _gps;
  LatLng? get _userLatLng =>
      _gps?.matches(_gps!.address) == true ? _gps!.pin : null;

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
    CustomerApiService().sessionChanges.addListener(_onSessionChanged);
    _pickupFocusNode.addListener(_onFocusChanged);
    _destinationFocusNode.addListener(_onFocusChanged);
    widget.pickupController.addListener(_onTextChanged);
    widget.destinationController.addListener(_onTextChanged);
    _loadInitialContext();
  }

  void _onSessionChanged() {
    _gps = null;
    _savedApiAddresses = const [];
    _scheduleOsmSearch('');
    _loadInitialContext();
  }

  Future<void> _loadInitialContext() async {
    OsmNominatimService.loadSavedAddresses().then((saved) {
      if (!mounted) return;
      setState(() => _savedApiAddresses = saved);
    });
  }

  void _onFocusChanged() {
    if (!mounted) return;
    setState(() {
      _isSearchingPickup = _pickupFocusNode.hasFocus;
      _isSearchingDestination = _destinationFocusNode.hasFocus;
    });
    _scheduleOsmSearch('');
  }

  void _onTextChanged() {
    // Controllers also notify for saved pins, GPS labels and cursor movement.
    // Only a user edit (TextField.onChanged) should dispatch a place query.
    if (!mounted) return;
    if (_lastOsmQuery.isNotEmpty && _lastOsmQuery != _activeQuery) {
      _scheduleOsmSearch('');
    } else {
      setState(() {});
    }
  }

  String get _activeQuery {
    if (_isSearchingPickup) return widget.pickupController.text.trim();
    if (_isSearchingDestination) {
      return widget.destinationController.text.trim();
    }
    return '';
  }

  void _scheduleOsmSearch(String raw) {
    final query = raw.trim();
    _lastOsmQuery = query;
    _debounceTimer?.cancel();
    final gen = ++_searchGeneration;

    if (query.length < 2 || !_nominatim.available) {
      setState(() {
        _isLoadingOsm = false;
        _osmResults = const [];
      });
      return;
    }

    setState(() {
      _isLoadingOsm = true;
      _osmResults = const [];
    });

    _debounceTimer = Timer(const Duration(milliseconds: 450), () async {
      try {
        final results = await _nominatim.searchPlaces(query, limit: 6);
        if (!mounted || gen != _searchGeneration) return;
        final allowed =
            _gps != null && await OsmNominatimService.hasGpsAccess();
        if (!mounted || gen != _searchGeneration) return;
        setState(() {
          if (!allowed) _gps = null;
          final origin = _userLatLng;
          _isLoadingOsm = false;
          _osmResults = OsmNominatimService.withDistances(
            results,
            origin?.latitude,
            origin?.longitude,
          );
        });
      } catch (_) {
        if (!mounted || gen != _searchGeneration) return;
        setState(() {
          _isLoadingOsm = false;
          _osmResults = const [];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pencarian tempat gagal. Coba lagi atau tentukan pin.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _confirmPin(bool pickup, {bool locate = false}) async {
    if (_isLoadingGps) return;
    final controller = pickup
        ? widget.pickupController
        : widget.destinationController;
    final text = controller.text;
    FocusScope.of(context).unfocus();
    setState(() => _isLoadingGps = true);
    final selection = await showOrderPinSheet(
      context,
      title: pickup ? "Pin jemput" : "Pin tujuan",
      address: text,
      initial: pickup ? widget.pickup : widget.destination,
      locate: locate,
    );
    if (!mounted) return;
    setState(() => _isLoadingGps = false);
    if (selection == null || controller.text != text) return;
    _gps = selection.source == PinSource.gps ? selection : null;
    controller.text = selection.address;
    widget.onPinSelected?.call(pickup, selection);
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
          if (_userLatLng != null && OrderLocation.validPoint(lat, lng)) {
            final km = distCalc.as(
              LengthUnit.Kilometer,
              _userLatLng!,
              LatLng(lat!, lng!),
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
        })
        .toList();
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
    CustomerApiService().sessionChanges.removeListener(_onSessionChanged);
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
    final bool isReady = CustomerApiService.enableLocalFallback
        ? widget.pickupController.text.trim().isNotEmpty &&
              widget.destinationController.text.trim().isNotEmpty
        : widget.pickup?.matches(widget.pickupController.text) == true &&
              widget.destination?.matches(widget.destinationController.text) ==
                  true;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CheckoutAvailabilityNotice(service: CheckoutService.ride),
          const LocationPickerHeaderIllustration(),
          LocationPickerInputsCard(
            pickupController: widget.pickupController,
            destinationController: widget.destinationController,
            pickupFocusNode: _pickupFocusNode,
            destinationFocusNode: _destinationFocusNode,
            isLoadingGps: _isLoadingGps,
            onQueryChanged: _scheduleOsmSearch,
            onPickPickupPin: () => _confirmPin(true),
            onFillPickupFromGps: () => _confirmPin(true, locate: true),
            onPickViaMap: widget.onPickViaMap ?? () => _confirmPin(false),
          ),
          if (!isReady && !CustomerApiService.enableLocalFallback)
            const Text(
              "Pilih alamat tersimpan atau konfirmasi kedua pin untuk melihat tarif.",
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
                (isPickup
                            ? widget.pickupController
                            : widget.destinationController)
                        .text =
                    value;
                widget.onPlaceCoordinatesSelected?.call(
                  isPickup: isPickup,
                  address: value,
                  lat: lat,
                  lng: lng,
                );
                if (isPickup) {
                  _pickupFocusNode.unfocus();
                  setState(() => _isSearchingPickup = false);
                } else {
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
                final pickup = !_isSearchingDestination;
                (pickup
                            ? widget.pickupController
                            : widget.destinationController)
                        .text =
                    addrText;
                if (pickup) widget.onSelectSavedAddress(addrText);
                FocusScope.of(context).unfocus();
                widget.onPlaceCoordinatesSelected?.call(
                  isPickup: pickup,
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
