import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../modules/lokasi_anda/lokasi_anda_logic.dart';
import '../modules/lokasi_anda/lokasi_control_form.dart';
import '../modules/lokasi_anda/lokasi_map_container.dart';

class LokasiAndaScreen extends StatefulWidget {
  final MapController? mapController;
  final LatLng? initialCenter;

  const LokasiAndaScreen({super.key, this.mapController, this.initialCenter});

  @override
  State<LokasiAndaScreen> createState() => _LokasiAndaScreenState();
}

class _LokasiAndaScreenState extends State<LokasiAndaScreen> {
  late final MapController _mapController;
  final LokasiAndaLogic _logic = LokasiAndaLogic();

  late LatLng _currentPosition;
  double _currentZoom = 15.0;

  static const _addressPrompt =
      'Klik tombol GPS di atas untuk mengisi alamat secara otomatis.';
  String _currentAddress = _addressPrompt;
  Position? _gpsFix;
  bool _isLocationLocked = false;
  bool _isLoadingGps = false;
  bool _isSaving = false;
  String _selectedLabel = 'Rumah';
  final TextEditingController _noteController = TextEditingController();

  final List<Map<String, dynamic>> _labelOptions = [
    {'label': 'Rumah', 'icon': Icons.home_rounded},
    {'label': 'Kantor', 'icon': Icons.business_rounded},
    {'label': 'Kost', 'icon': Icons.apartment_rounded},
    {'label': 'Lainnya', 'icon': Icons.location_on_rounded},
  ];

  @override
  void initState() {
    super.initState();
    _mapController = widget.mapController ?? MapController();
    _currentPosition = widget.initialCenter ?? OrderLocation.mapCenter;
    CustomerApiService().sessionChanges.addListener(_onSessionChanged);
    _loadExistingSavedLocation();
  }

  void _onSessionChanged() {
    _pinGeneration++;
    setState(() {
      _gpsFix = null;
      _isLocationLocked = false;
      _currentAddress = _addressPrompt;
      _currentPosition = OrderLocation.mapCenter;
      _selectedLabel = 'Rumah';
      _noteController.clear();
    });
    _mapController.move(_currentPosition, _currentZoom);
    _loadExistingSavedLocation();
  }

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_onSessionChanged);
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingSavedLocation() async {
    try {
      final generation = _pinGeneration;
      final saved = await _logic.loadSavedLocation();
      if (generation != _pinGeneration) return;
      if (saved != null) {
        final lat =
            (saved['latitude'] as num?)?.toDouble() ??
            (saved['lat'] as num?)?.toDouble();
        final lng =
            (saved['longitude'] as num?)?.toDouble() ??
            (saved['lng'] as num?)?.toDouble();
        final addr = saved['address'] as String?;
        final lbl = saved['label'] as String?;
        final nt = saved['note'] as String?;

        if (lat != null &&
            lng != null &&
            OrderLocation.validPoint(lat, lng) &&
            mounted) {
          setState(() {
            _currentPosition = LatLng(lat, lng);
            if (addr != null && addr.trim().isNotEmpty) {
              _currentAddress = addr;
              _isLocationLocked = true;
            }
            if (lbl != null && lbl.isNotEmpty) {
              _selectedLabel = lbl;
            }
            if (nt != null) {
              _noteController.text = nt;
            }
          });
          _mapController.move(_currentPosition, _currentZoom);
        }
      }
    } catch (_) {}
  }

  Future<void> _getCurrentLocationGps() async {
    if (_isLoadingGps) return;
    final generation = ++_pinGeneration;
    setState(() {
      _isLoadingGps = true;
    });

    try {
      final position = await _logic.getCurrentPosition();
      if (!mounted || generation != _pinGeneration) return;
      if (position != null) {
        final newPos = LatLng(position.latitude, position.longitude);
        setState(() {
          _isLocationLocked = false;
          _currentAddress = _addressPrompt;
          _gpsFix = position;
          _currentPosition = newPos;
          _currentZoom = 16.5;
        });
        _mapController.move(newPos, _currentZoom);
        await _reverseGeocode(position.latitude, position.longitude);
        return;
      }

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted || generation != _pinGeneration) return;
      if (!serviceEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Layanan lokasi (GPS) di HP Anda belum aktif. Silakan aktifkan GPS.',
            ),
            action: SnackBarAction(
              label: 'Buka Pengaturan',
              textColor: Colors.amberAccent,
              onPressed: () => Geolocator.openLocationSettings(),
            ),
            backgroundColor: const Color(0xFF17152B),
          ),
        );
        return;
      }

      final permission = await Geolocator.checkPermission();
      if (!mounted || generation != _pinGeneration) return;
      if (permission == LocationPermission.denied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Izin akses lokasi ditolak.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Izin lokasi ditolak permanen. Buka pengaturan aplikasi untuk mengizinkan.',
            ),
            action: SnackBarAction(
              label: 'Pengaturan',
              textColor: Colors.amberAccent,
              onPressed: () => Geolocator.openAppSettings(),
            ),
            backgroundColor: const Color(0xFF17152B),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal membaca GPS: Posisi lama atau kurang akurat.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } catch (_) {
      if (!mounted || generation != _pinGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal membaca GPS.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingGps = false);
      }
    }
  }

  int _pinGeneration = 0;

  Future<bool> _canUsePin() async {
    final fix = _gpsFix;
    return fix == null ||
        (await OsmNominatimService.hasGpsAccess() &&
            OrderLocation.usableFix(fix));
  }

  Future<void> _reverseGeocode(double lat, double lng) async {
    final generation = ++_pinGeneration;
    final address = OrderLocation.validPoint(lat, lng)
        ? await _logic.reverseGeocode(lat, lng)
        : null;
    final resolved = address != null && await _canUsePin();
    if (!mounted || generation != _pinGeneration) return;
    setState(() {
      _currentAddress = resolved
          ? address
          : 'Alamat tidak tersedia. Coba lagi.';
      _isLocationLocked = resolved;
    });
  }

  Future<void> _saveLocation() async {
    if (!_isLocationLocked || _isSaving || _isLoadingGps) return;
    final generation = _pinGeneration;
    setState(() => _isSaving = true);

    try {
      final allowed = await _canUsePin();
      if (!mounted || generation != _pinGeneration) return;
      if (!allowed) {
        setState(() {
          _isLocationLocked = false;
          _currentAddress = _addressPrompt;
        });
        return;
      }
      await _logic.saveLocation(
        position: _currentPosition,
        address: _currentAddress,
        label: _selectedLabel,
        note: _noteController.text.trim(),
      );

      if (!mounted || generation != _pinGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Titik lokasi $_selectedLabel berhasil disimpan!'),
          backgroundColor: const Color(0xFF6B48FC),
          duration: const Duration(seconds: 3),
        ),
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted || generation != _pinGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal menyimpan lokasi. Coba lagi.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          _buildSubHeader(context, 'Lokasi Anda'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 14.0,
              ),
              child: Column(
                children: [
                  LokasiMapContainer(
                    mapController: _mapController,
                    currentPosition: _currentPosition,
                    currentZoom: _currentZoom,
                    onPositionChanged: (pos) {
                      _pinGeneration++;
                      _currentPosition = pos;
                      _gpsFix = null;
                      if (_isLocationLocked ||
                          _currentAddress != _addressPrompt) {
                        setState(() {
                          _isLocationLocked = false;
                          _currentAddress = _addressPrompt;
                        });
                      }
                    },
                    onMoveEnd: () => _reverseGeocode(
                      _currentPosition.latitude,
                      _currentPosition.longitude,
                    ),
                    onZoomIn: () {
                      _currentZoom = (_currentZoom + 1).clamp(3.0, 19.0);
                      _mapController.move(_currentPosition, _currentZoom);
                    },
                    onZoomOut: () {
                      _currentZoom = (_currentZoom - 1).clamp(3.0, 19.0);
                      _mapController.move(_currentPosition, _currentZoom);
                    },
                    onRecenterGps: _getCurrentLocationGps,
                  ),
                  const SizedBox(height: 16),
                  LokasiControlForm(
                    isLoadingGps: _isLoadingGps,
                    isLocationLocked: _isLocationLocked,
                    isSaving: _isSaving,
                    selectedLabel: _selectedLabel,
                    currentAddress: _currentAddress,
                    noteController: _noteController,
                    labelOptions: _labelOptions,
                    onGetCurrentGps: _getCurrentLocationGps,
                    onSelectLabel: (label) =>
                        setState(() => _selectedLabel = label),
                    onSaveLocation: _saveLocation,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubHeader(BuildContext context, String title) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFB4A5FE), Color(0xFFE2DCFE), Color(0xFFF7F5FF)],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE6E0FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: Color(0xFF17152B),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 34),
            ],
          ),
        ),
      ),
    );
  }
}
