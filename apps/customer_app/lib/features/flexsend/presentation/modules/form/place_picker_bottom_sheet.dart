import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/models/order_location.dart';

import '../../../../flexride/presentation/modules/map/simulated_map_view.dart';

class PlacePickerBottomSheet extends StatefulWidget {
  final int locationIndex; // 1, 2, or 3
  final Function(String placeName, String address) onPlaceSelected;
  final Function(String placeName, String address, double? lat, double? lng)?
  onPlaceSelectedWithCoords;
  final void Function(String address, OrderLocation? gps)? onConfirmPin;
  final OsmNominatimService? nominatimService;
  final String? title;
  final String? subtitle;
  final String? searchHint;
  final String? liveSearchGuide;
  final bool showStoreSuggestions;
  final double? initialLat;
  final double? initialLng;

  const PlacePickerBottomSheet({
    super.key,
    required this.locationIndex,
    required this.onPlaceSelected,
    this.onPlaceSelectedWithCoords,
    this.onConfirmPin,
    this.nominatimService,
    this.title,
    this.subtitle,
    this.searchHint,
    this.liveSearchGuide,
    this.showStoreSuggestions = true,
    this.initialLat,
    this.initialLng,
  });

  @override
  State<PlacePickerBottomSheet> createState() => _PlacePickerBottomSheetState();
}

class _PlacePickerBottomSheetState extends State<PlacePickerBottomSheet> {
  final TextEditingController _searchController = TextEditingController();
  late final OsmNominatimService _nominatim =
      widget.nominatimService ?? OsmNominatimService.instance;

  Timer? _debounceTimer;
  int _searchGeneration = 0;
  bool _isLoadingOsm = false;
  List<OsmPlaceResult> _osmResults = const [];
  List<Map<String, dynamic>> _savedAddresses = const [];
  OrderLocation? _gps;
  LatLng? get _userLatLng => _gps?.matches('GPS') == true ? _gps?.pin : null;
  LatLng? _mapCenterLatLng;
  LatLng? _cameraTargetLatLng;
  int _cameraMoveTick = 0;
  bool _isResolvingMapPin = false;
  bool _isLocatingGps = false;

  final List<Map<String, String>> _suggestions = [
    {
      'name': 'Pasar Tradisional Terdekat',
      'category': 'Pasar Tradisional & Bahan Pokok',
      'address': 'Pusat Pasar Bahan Segar & Sembako',
      'distance': '1.2 km',
    },
    {
      'name': 'Apotek Terdekat',
      'category': 'Apotek & Obat Rutin',
      'address': 'Apotek & Kesehatan 24 Jam',
      'distance': '2.4 km',
    },
    {
      'name': 'Supermarket Terdekat',
      'category': 'Supermarket & Kebutuhan Rumah',
      'address': 'Pusat Perbelanjaan & Kebutuhan Harian',
      'distance': '3.1 km',
    },
    {
      'name': 'Toko Buah Segar Terdekat',
      'category': 'Aneka Buah Lokal & Import',
      'address': 'Gerai Buah & Produk Segar',
      'distance': '1.8 km',
    },
    {
      'name': 'Minimarket 24 Jam Terdekat',
      'category': 'Minimarket 24 Jam',
      'address': 'Kebutuhan Harian & Minuman',
      'distance': '0.9 km',
    },
  ];

  @override
  void initState() {
    super.initState();
    if (OrderLocation.validPoint(widget.initialLat, widget.initialLng)) {
      _cameraTargetLatLng = LatLng(widget.initialLat!, widget.initialLng!);
      _mapCenterLatLng = _cameraTargetLatLng;
    }
    CustomerApiService().sessionChanges.addListener(_onSessionChanged);
    _initUserPosition();
  }

  void _onSessionChanged() {
    _savedAddresses = const [];
    _searchController.clear();
    _onSearchChanged('');
    _mapCenterLatLng = _cameraTargetLatLng = null;
    _initUserPosition();
  }

  Future<void> _initUserPosition() async {
    if (!CustomerApiService.enableLocalFallback) {
      OsmNominatimService.loadSavedAddresses()
          .then((saved) {
            if (!mounted) return;
            setState(() {
              _savedAddresses = saved.where((item) {
                final label = (item['label'] ?? '').toString().trim();
                final addr = (item['address'] ?? '').toString().trim();
                return label.isNotEmpty || addr.isNotEmpty;
              }).toList();
            });
          })
          .catchError((_) {});
    }
  }

  Future<void> _useCurrentGpsLocation() async {
    if (_isLocatingGps) return;
    final generation = _searchGeneration;
    setState(() => _isLocatingGps = true);
    final fix = await OsmNominatimService.positionFix(requestPermission: true);
    if (!mounted) return;
    if (generation != _searchGeneration) {
      setState(() => _isLocatingGps = false);
      return;
    }
    final gps = OrderLocation.select(
      label: 'GPS',
      address: 'GPS',
      source: PinSource.gps,
      lat: fix?.latitude,
      lng: fix?.longitude,
      updatedAt: fix?.timestamp,
    );
    final pos = gps?.pin;
    setState(() {
      _isLocatingGps = false;
      _gps = gps;
      if (pos != null) {
        _mapCenterLatLng = pos;
        _cameraTargetLatLng = pos;
        _cameraMoveTick++;
      }
    });
    if (pos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Aktifkan GPS dan izinkan akses lokasi untuk memakai posisi saat ini.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _confirmMapPinLocation() async {
    if (_isResolvingMapPin || _isLocatingGps) return;
    final generation = _searchGeneration;
    if (!CustomerApiService.enableLocalFallback) {
      if (_gps != null) {
        setState(() => _isResolvingMapPin = true);
        final allowed = await OsmNominatimService.hasGpsAccess();
        if (!mounted) return;
        setState(() => _isResolvingMapPin = false);
        if (generation != _searchGeneration) return;
        if (!allowed) _gps = null;
      }
      final pin = _userLatLng;
      final typed = _searchController.text.trim();
      final address = typed.isEmpty && pin != null
          ? 'Titik GPS (${pin.latitude.toStringAsFixed(5)}, ${pin.longitude.toStringAsFixed(5)})'
          : typed;
      final initial = OrderLocation.select(
        label: 'GPS',
        address: address,
        lat: pin?.latitude,
        lng: pin?.longitude,
        source: PinSource.gps,
        updatedAt: _gps?.updatedAt,
      );
      Navigator.of(context).pop();
      if (widget.onConfirmPin != null) {
        widget.onConfirmPin!(address, initial);
      } else {
        _selectPlace(address, address);
      }
      return;
    }
    final target =
        _mapCenterLatLng ??
        _cameraTargetLatLng ??
        const LatLng(
          OsmNominatimService.defaultLat,
          OsmNominatimService.defaultLng,
        );

    setState(() => _isResolvingMapPin = true);
    final address = await _nominatim.reverseGeocode(
      target.latitude,
      target.longitude,
    );
    if (!mounted) return;
    setState(() => _isResolvingMapPin = false);
    if (generation != _searchGeneration) return;
    if (address == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alamat tidak tersedia. Coba lagi.')),
      );
      return;
    }
    Navigator.of(context).pop();
    // The simulated map can preview a label, but its camera is not a pin.
    final pin = OrderLocation.validPoint(target.latitude, target.longitude)
        ? target
        : null;
    _selectPlace(address, address, lat: pin?.latitude, lng: pin?.longitude);
  }

  void _submitTypedAddress(String rawValue) {
    final typed = rawValue.trim();
    if (typed.isEmpty) return;
    Navigator.of(context).pop();
    _selectPlace(
      typed,
      widget.showStoreSuggestions ? 'Lokasi ditentukan pengguna' : typed,
    );
  }

  void _onSearchChanged(String rawValue) {
    final query = rawValue.trim();
    _gps = null;
    _debounceTimer?.cancel();
    final currentGen = ++_searchGeneration;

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
        if (!mounted || currentGen != _searchGeneration) return;
        setState(() {
          _isLoadingOsm = false;
          _osmResults = results;
        });
      } catch (_) {
        if (!mounted || currentGen != _searchGeneration) return;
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

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_onSessionChanged);
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _selectPlace(String name, String address, {double? lat, double? lng}) {
    if (widget.onPlaceSelectedWithCoords != null) {
      widget.onPlaceSelectedWithCoords!(name, address, lat, lng);
    } else {
      widget.onPlaceSelected(name, address);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isFallback = CustomerApiService.enableLocalFallback;
    final queryLower = _searchController.text.trim().toLowerCase();
    final filtered = !isFallback || !widget.showStoreSuggestions
        ? const <Map<String, String>>[]
        : (queryLower.isEmpty
              ? _suggestions
              : _suggestions.where((item) {
                  return item['name']!.toLowerCase().contains(queryLower) ||
                      item['address']!.toLowerCase().contains(queryLower);
                }).toList());
    final filteredSaved = isFallback
        ? const <Map<String, dynamic>>[]
        : (queryLower.isEmpty
              ? _savedAddresses
              : _savedAddresses.where((item) {
                  final label = (item['label'] ?? '').toString().toLowerCase();
                  final addr = (item['address'] ?? '').toString().toLowerCase();
                  return label.contains(queryLower) ||
                      addr.contains(queryLower);
                }).toList());

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bool isKeyboardOpen = bottomInset > 0;
    final activeMapCenter = _cameraTargetLatLng;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 44,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFD1D5DB),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE8FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.add_location_alt_rounded,
                      size: 20,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title ??
                              'Pilih Lokasi ${widget.locationIndex == 1 ? "Utama" : "Singgah ke-${widget.locationIndex}"}',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        Text(
                          widget.subtitle ??
                              'Pilih dari peta atau cari nama pasar / toko',
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF17152B),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            if (!isKeyboardOpen) ...[
              // Google Maps View Mini Interactive Section
              Container(
                height: 130,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFE2DCFE),
                    width: 1.5,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Stack(
                    children: [
                      SimulatedMapView(
                        showRoute: false,
                        useLiveOsm: !isFallback,
                        pickupLat: activeMapCenter?.latitude,
                        pickupLng: activeMapCenter?.longitude,
                        cameraMoveTick: _cameraMoveTick,
                        onMapMoved: (lat, lng) {
                          _mapCenterLatLng = LatLng(lat, lng);
                        },
                      ),
                      Center(
                        child: IgnorePointer(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                size: 36,
                                color: Color(0xFF6B48FC),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF17152B),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Titik Lokasi Terpilih',
                                  style: GoogleFonts.roboto(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('btn_picker_use_gps'),
                        onPressed: _isLocatingGps
                            ? null
                            : _useCurrentGpsLocation,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF6B48FC),
                          side: const BorderSide(color: Color(0xFFDCD7FF)),
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: _isLocatingGps
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: Color(0xFF6B48FC),
                                ),
                              )
                            : const Icon(Icons.my_location_rounded, size: 15),
                        label: Text(
                          'Lokasi GPS Saat Ini',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const Key('btn_picker_use_map_pin'),
                        onPressed: _isResolvingMapPin
                            ? null
                            : _confirmMapPinLocation,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF6B48FC),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 34),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: _isResolvingMapPin
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.pin_drop_rounded, size: 15),
                        label: Text(
                          isFallback
                              ? 'Pilih Titik Peta Ini'
                              : 'Konfirmasi pin',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),

            // Search Field
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.done,
                onChanged: _onSearchChanged,
                onSubmitted: _submitTypedAddress,
                decoration: InputDecoration(
                  hintText:
                      widget.searchHint ?? 'Ketik nama toko, pasar, jalan...',
                  hintStyle: GoogleFonts.roboto(
                    fontSize: 12,
                    color: const Color(0xFF9CA3AF),
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: Color(0xFF6B48FC),
                    size: 20,
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF9F8FF),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFDDD5FE)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF6B48FC),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Custom Input Button jika tidak ada di saran
            if (_searchController.text.trim().isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GestureDetector(
                  onTap: () => _submitTypedAddress(_searchController.text),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE8FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          widget.showStoreSuggestions
                              ? Icons.add_business_rounded
                              : Icons.location_on_rounded,
                          size: 18,
                          color: const Color(0xFF6B48FC),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.showStoreSuggestions
                                ? 'Gunakan "${_searchController.text.trim()}" sebagai nama lokasi'
                                : 'Gunakan "${_searchController.text.trim()}" sebagai alamat pengantaran',
                            style: GoogleFonts.roboto(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF6B48FC),
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 12,
                          color: Color(0xFF6B48FC),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],

            // Suggestions List (Lokal + OpenStreetMap Nominatim)
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  children: [
                    if (!isFallback && _searchController.text.trim().length < 2)
                      Container(
                        margin: const EdgeInsets.only(top: 8, bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9F8FF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE5DEFF)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.travel_explore_rounded,
                              size: 20,
                              color: Color(0xFF6B48FC),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.liveSearchGuide ?? 'Ketik minimal 2 huruf nama pasar, toko, atau apotek untuk mencari lokasi asli lewat OpenStreetMap.',
                                style: GoogleFonts.roboto(
                                  fontSize: 11.5,
                                  color: const Color(0xFF6B6680),
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (!isFallback && filteredSaved.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          top: 4,
                          bottom: 4,
                          left: 4,
                        ),
                        child: Text(
                          'Alamat Tersimpan Anda',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ),
                      ...filteredSaved.map((saved) {
                        final label = (saved['label'] ?? 'Alamat Tersimpan')
                            .toString()
                            .trim();
                        final address = (saved['address'] ?? '')
                            .toString()
                            .trim();
                        final lat = (saved['lat'] as num?)?.toDouble();
                        final lng = (saved['lng'] as num?)?.toDouble();
                        return Column(
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF2EFFF),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.bookmark_rounded,
                                  color: Color(0xFF6B48FC),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                label.isNotEmpty ? label : 'Alamat Tersimpan',
                                style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              subtitle: Text(
                                address,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFFC6BCFF),
                              ),
                              onTap: () {
                                Navigator.of(context).pop();
                                _selectPlace(
                                  label.isNotEmpty ? label : address,
                                  address,
                                  lat: lat,
                                  lng: lng,
                                );
                              },
                            ),
                            const Divider(color: Color(0xFFF3F0FF), height: 1),
                          ],
                        );
                      }),
                    ],
                    ...filtered.map((place) {
                      return Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2EFFF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.storefront_rounded,
                                color: Color(0xFF6B48FC),
                                size: 20,
                              ),
                            ),
                            title: Text(
                              place['name']!,
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            subtitle: Text(
                              isFallback
                                  ? '${place['category']} • ${place['distance']}'
                                  : '${place['category']} • ${place['address']}',
                              style: GoogleFonts.roboto(
                                fontSize: 11,
                                color: const Color(0xFF6B6680),
                              ),
                            ),
                            trailing: const Icon(
                              Icons.chevron_right_rounded,
                              color: Color(0xFFC6BCFF),
                            ),
                            onTap: () {
                              final selectedName = place['name']!;
                              final selectedAddress = place['address']!;
                              Navigator.of(context).pop();
                              _selectPlace(selectedName, selectedAddress);
                            },
                          ),
                          const Divider(color: Color(0xFFF3F0FF), height: 1),
                        ],
                      );
                    }),
                    if (_searchController.text.trim().length >= 2) ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          top: 10,
                          bottom: 4,
                          left: 4,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.public_rounded,
                              size: 14,
                              color: Color(0xFF6B48FC),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Hasil Peta OpenStreetMap',
                              style: GoogleFonts.poppins(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF6B48FC),
                              ),
                            ),
                            if (_isLoadingOsm) ...[
                              const SizedBox(width: 8),
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Color(0xFF6B48FC),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!_isLoadingOsm && _osmResults.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: Text(
                            'Tidak ada lokasi tambahan di peta untuk "${_searchController.text.trim()}".',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ),
                      ..._osmResults.map((place) {
                        final distLabel = place.formattedDistance;
                        final subText = place.subtitle.isNotEmpty
                            ? (distLabel != null
                                  ? '${place.subtitle} • $distLabel'
                                  : place.subtitle)
                            : (distLabel ?? 'OpenStreetMap');
                        return Column(
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F9EE),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.location_on_rounded,
                                  color: Color(0xFF16A34A),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                place.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              subtitle: Text(
                                subText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFFC6BCFF),
                              ),
                              onTap: () {
                                Navigator.of(context).pop();
                                _selectPlace(
                                  place.title,
                                  place.formattedAddress,
                                  lat: place.lat,
                                  lng: place.lng,
                                );
                              },
                            ),
                            const Divider(color: Color(0xFFF3F0FF), height: 1),
                          ],
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
