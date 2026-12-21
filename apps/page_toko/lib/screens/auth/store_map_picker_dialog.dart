import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../services/toko_api_service.dart';
import '../../theme/app_colors.dart';

const String _kOsmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Result returned when the user confirms a location on [StoreMapPickerScreen].
class StoreLocationPickResult {
  final double lat;
  final double lng;
  final String address;
  final String postalCode;

  const StoreLocationPickResult({
    required this.lat,
    required this.lng,
    required this.address,
    required this.postalCode,
  });
}

/// Embedded live map preview synced to the selected store coordinates.
class StoreMapPreview extends StatefulWidget {
  final double lat;
  final double lng;
  final VoidCallback onTap;

  const StoreMapPreview({
    super.key,
    required this.lat,
    required this.lng,
    required this.onTap,
  });

  @override
  State<StoreMapPreview> createState() => _StoreMapPreviewState();
}

class _StoreMapPreviewState extends State<StoreMapPreview> {
  final MapController _mapController = MapController();

  @override
  void didUpdateWidget(covariant StoreMapPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lat != widget.lat || oldWidget.lng != widget.lng) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(LatLng(widget.lat, widget.lng), 16.0);
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final center = LatLng(widget.lat, widget.lng);
    return GestureDetector(
      key: const Key('btn_open_map_preview'),
      onTap: widget.onTap,
      child: SizedBox(
        width: double.infinity,
        height: 92,
        child: Stack(
          alignment: Alignment.center,
          children: [
            IgnorePointer(
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: center,
                  initialZoom: 16.0,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate: _kOsmTileUrl,
                    userAgentPackageName: 'com.rideon.page_toko',
                    tileProvider: NetworkTileProvider(
                      cachingProvider: const DisabledMapCachingProvider(),
                    ),
                  ),
                ],
              ),
            ),
            // Center red pin matching Gojek/Grab style
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Icon(
                Icons.location_on_rounded,
                size: 34,
                color: Color(0xFFE53935),
                shadows: [
                  Shadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                ],
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 4,
                    ),
                  ],
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.my_location_rounded, size: 12, color: AppColors.primary),
                    SizedBox(width: 4),
                    Text(
                      'Atur Titik GPS',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.dark,
                      ),
                    ),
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

/// Fullscreen Gojek/Grab-style center-pin map picker with phone GPS sync and search.
class StoreMapPickerScreen extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final String initialAddress;

  const StoreMapPickerScreen({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.initialAddress = '',
  });

  @override
  State<StoreMapPickerScreen> createState() => _StoreMapPickerScreenState();
}

class _StoreMapPickerScreenState extends State<StoreMapPickerScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final TokoApiService _apiService = TokoApiService();

  late LatLng _selectedLatLng;
  LatLng? _phoneGpsLatLng;
  String _resolvedTitle = 'Mengambil lokasi...';
  String _resolvedAddress = '';
  String _resolvedPostalCode = '';

  bool _isDragging = false;
  bool _isResolvingAddress = false;
  bool _isLocatingGps = false;
  bool _isSearching = false;
  List<Map<String, dynamic>> _searchResults = [];
  Timer? _reverseDebounce;
  Timer? _searchDebounce;
  StreamSubscription<Position>? _gpsSubscription;

  @override
  void initState() {
    super.initState();
    _selectedLatLng = LatLng(widget.initialLat, widget.initialLng);
    if (widget.initialAddress.trim().isNotEmpty) {
      _resolvedAddress = widget.initialAddress.trim();
      _resolvedTitle = 'Titik Lokasi Toko';
    }
    _resolveAddressFor(_selectedLatLng);
    _initRealtimeGps();
  }

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    _searchDebounce?.cancel();
    _gpsSubscription?.cancel();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _initRealtimeGps() async {
    await _syncPhoneGps(moveCamera: false);
    if (!mounted) return;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
        return;
      }
      _gpsSubscription?.cancel();
      _gpsSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((pos) {
        if (!mounted) return;
        setState(() {
          _phoneGpsLatLng = LatLng(pos.latitude, pos.longitude);
        });
      });
    } catch (_) {}
  }

  Future<void> _syncPhoneGps({bool moveCamera = true}) async {
    if (_isLocatingGps) return;
    setState(() => _isLocatingGps = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (moveCamera && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Aktifkan GPS HP untuk menyinkronkan lokasi.')),
          );
        }
        return;
      }

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (moveCamera && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Izin lokasi ditolak. Aktifkan izin lokasi di Pengaturan.')),
          );
        }
        return;
      }

      // Fast path: use last known GPS fix immediately if available
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && mounted) {
        final lastPoint = LatLng(lastKnown.latitude, lastKnown.longitude);
        setState(() => _phoneGpsLatLng = lastPoint);
        if (moveCamera) {
          _moveToPoint(lastPoint, zoom: 17.0);
        }
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );

      if (!mounted) return;
      final gpsPoint = LatLng(pos.latitude, pos.longitude);
      setState(() => _phoneGpsLatLng = gpsPoint);

      if (moveCamera) {
        _moveToPoint(gpsPoint, zoom: 17.0);
      }
    } catch (_) {
      if (moveCamera && mounted && _phoneGpsLatLng == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('GPS belum mendapat sinyal. Geser peta manual untuk memilih titik.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLocatingGps = false);
      }
    }
  }

  void _moveToPoint(LatLng point, {double zoom = 16.8}) {
    setState(() {
      _selectedLatLng = point;
      _searchResults = [];
    });
    _mapController.move(point, zoom);
    _resolveAddressFor(point);
  }

  Future<void> _resolveAddressFor(LatLng point) async {
    if (!mounted) return;
    setState(() => _isResolvingAddress = true);

    final info = await _apiService.reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;

    setState(() {
      _isResolvingAddress = false;
      _resolvedTitle = info['title'] ?? 'Lokasi Terpilih';
      _resolvedAddress = info['address'] ?? '';
      _resolvedPostalCode = info['postalCode'] ?? '';
    });
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    _selectedLatLng = camera.center;
    if (hasGesture && !_isDragging) {
      setState(() => _isDragging = true);
    }

    _reverseDebounce?.cancel();
    _reverseDebounce = Timer(const Duration(milliseconds: 550), () {
      if (!mounted) return;
      if (_isDragging) {
        setState(() => _isDragging = false);
      }
      _resolveAddressFor(_selectedLatLng);
    });
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().length < 3) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 450), () async {
      final results = await _apiService.searchPlaces(value);
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _searchResults = results;
      });
    });
  }

  void _confirmSelection() {
    Navigator.of(context).pop(
      StoreLocationPickResult(
        lat: _selectedLatLng.latitude,
        lng: _selectedLatLng.longitude,
        address: _resolvedAddress.isNotEmpty
            ? _resolvedAddress
            : '${_selectedLatLng.latitude.toStringAsFixed(5)}, ${_selectedLatLng.longitude.toStringAsFixed(5)}',
        postalCode: _resolvedPostalCode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedLatLng,
              initialZoom: 16.5,
              onPositionChanged: _onMapPositionChanged,
            ),
            children: [
              TileLayer(
                urlTemplate: _kOsmTileUrl,
                userAgentPackageName: 'com.rideon.page_toko',
                tileProvider: NetworkTileProvider(
                  cachingProvider: const DisabledMapCachingProvider(),
                ),
              ),
              if (_phoneGpsLatLng != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _phoneGpsLatLng!,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF1A73E8),
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF1A73E8).withValues(alpha: 0.45),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),

          // Gojek/Grab style center pin with lift animation while dragging
          Center(
            child: IgnorePointer(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    transform: Matrix4.translationValues(0, _isDragging ? -10 : 0, 0),
                    child: const Icon(
                      Icons.location_on_rounded,
                      size: 46,
                      color: Color(0xFFE53935),
                      shadows: [
                        Shadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3)),
                      ],
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: _isDragging ? 8 : 12,
                    height: _isDragging ? 3 : 4,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),

          // Top search bar & back button
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.dark),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            style: const TextStyle(fontSize: 13, color: AppColors.dark),
                            decoration: const InputDecoration(
                              hintText: 'Cari jalan, gedung, atau area toko...',
                              hintStyle: TextStyle(fontSize: 13, color: Colors.black45),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        if (_isSearching)
                          const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18, color: Colors.black54),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchResults = []);
                            },
                          ),
                      ],
                    ),
                  ),
                  if (_searchResults.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      constraints: const BoxConstraints(maxHeight: 220),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: _searchResults.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (ctx, i) {
                          final item = _searchResults[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.place_outlined, color: AppColors.primary, size: 20),
                            title: Text(
                              (item['displayName'] ?? '').toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppColors.dark),
                            ),
                            onTap: () {
                              FocusScope.of(context).unfocus();
                              _moveToPoint(
                                LatLng(item['lat'] as double, item['lng'] as double),
                                zoom: 17.0,
                              );
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Bottom sheet card + GPS button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 16, bottom: 12),
                  child: FloatingActionButton.small(
                    heroTag: 'btn_sync_phone_gps',
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    onPressed: _isLocatingGps ? null : () => _syncPhoneGps(moveCamera: true),
                    child: _isLocatingGps
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location_rounded),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.store_mall_directory_rounded,
                                color: AppColors.primary, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _isResolvingAddress ? 'Mendeteksi alamat...' : _resolvedTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.dark,
                                ),
                              ),
                            ),
                            if (_resolvedPostalCode.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _resolvedPostalCode,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _resolvedAddress.isNotEmpty
                              ? _resolvedAddress
                              : 'Geser peta atau tekan tombol GPS di kanan atas kartu.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.black54, height: 1.35),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'GPS: ${_selectedLatLng.latitude.toStringAsFixed(5)}, ${_selectedLatLng.longitude.toStringAsFixed(5)}',
                          style: const TextStyle(fontSize: 11, color: Colors.black38),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: ElevatedButton(
                            key: const Key('btn_confirm_map_location'),
                            onPressed: _confirmSelection,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.dark,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'Pilih Lokasi Ini',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
        ],
      ),
    );
  }
}
