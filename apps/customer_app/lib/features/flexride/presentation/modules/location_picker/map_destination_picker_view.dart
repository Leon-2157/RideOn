import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

class MapDestinationPickerView extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final String? initialAddress;
  final void Function(double lat, double lng, String address) onConfirmDestination;
  final VoidCallback onCancel;

  const MapDestinationPickerView({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.initialAddress,
    required this.onConfirmDestination,
    required this.onCancel,
  });

  @override
  State<MapDestinationPickerView> createState() => _MapDestinationPickerViewState();
}

class _MapDestinationPickerViewState extends State<MapDestinationPickerView> {
  final MapController _mapController = MapController();
  late LatLng _selectedLatLng;
  String _resolvedAddress = '';
  bool _isResolving = false;
  bool _isLocating = false;
  Timer? _debounce;
  int _lookupGen = 0;

  @override
  void initState() {
    super.initState();
    final hasValid = widget.initialLat != 0 || widget.initialLng != 0;
    _selectedLatLng = hasValid
        ? LatLng(widget.initialLat, widget.initialLng)
        : const LatLng(5.1801, 97.1507);
    _resolvedAddress = (widget.initialAddress ?? '').trim();
    if (!hasValid) {
      _jumpToCurrentGps(silent: true);
    } else if (_resolvedAddress.isEmpty) {
      _scheduleReverseGeocode(_selectedLatLng);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onTargetMoved(LatLng target, {bool moveCamera = false}) {
    _selectedLatLng = target;
    if (moveCamera) {
      try {
        _mapController.move(target, _mapController.camera.zoom);
      } catch (_) {}
    }
    _scheduleReverseGeocode(target);
  }

  void _scheduleReverseGeocode(LatLng target) {
    _debounce?.cancel();
    final gen = ++_lookupGen;
    if (!_isResolving && mounted) {
      setState(() => _isResolving = true);
    }

    _debounce = Timer(const Duration(milliseconds: 450), () async {
      final addr = await OsmNominatimService.instance.reverseGeocode(
        target.latitude,
        target.longitude,
      );
      if (!mounted || gen != _lookupGen) return;
      setState(() {
        _isResolving = false;
        _resolvedAddress = addr;
      });
    });
  }

  Future<void> _jumpToCurrentGps({bool silent = false}) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final pos = await OsmNominatimService.requestAndGetUserPosition();
      if (!mounted) return;
      if (pos != null) {
        _onTargetMoved(pos, moveCamera: true);
        try {
          _mapController.move(pos, 16.0);
        } catch (_) {}
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Izin lokasi belum aktif atau GPS tidak tersedia.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallbackCoordText =
        'Titik Peta (${_selectedLatLng.latitude.toStringAsFixed(5)}, ${_selectedLatLng.longitude.toStringAsFixed(5)})';
    final displayAddress =
        _resolvedAddress.isNotEmpty ? _resolvedAddress : fallbackCoordText;

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _selectedLatLng,
            initialZoom: 15.5,
            onTap: (_, latLng) => _onTargetMoved(latLng, moveCamera: true),
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture) {
                _onTargetMoved(camera.center, moveCamera: false);
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'app.rideons.customer',
            ),
          ],
        ),

        // Center destination pin
        IgnorePointer(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    'Titik Tujuan',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                const Icon(
                  Icons.location_pin,
                  color: Color(0xFFEB5757),
                  size: 44,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),

        // Top instruction banner (below header)
        Positioned(
          top: 96,
          left: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.touch_app_rounded,
                  size: 18,
                  color: Color(0xFF6B48FC),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ketuk atau geser peta untuk menandai lokasi tujuan Anda',
                    style: GoogleFonts.roboto(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Bottom confirmation card
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.location_pin,
                        color: Color(0xFFEB5757),
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Lokasi Tujuan Terpilih',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _isLocating ? null : _jumpToCurrentGps,
                        icon: _isLocating
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location_rounded, size: 16),
                        label: const Text('Lokasi Saya'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF6B48FC),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: GoogleFonts.roboto(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F4FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFE2DCFE),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (_isResolving)
                          const Padding(
                            padding: EdgeInsets.only(right: 10),
                            child: SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFF6B48FC),
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            _isResolving
                                ? 'Mencari nama alamat...'
                                : displayAddress,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.roboto(
                              fontSize: 12.5,
                              height: 1.35,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: OutlinedButton(
                          onPressed: widget.onCancel,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            alignment: Alignment.center,
                            foregroundColor: const Color(0xFF17152B),
                            side: const BorderSide(color: Color(0xFFD5D2E3)),
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Kembali', maxLines: 1, softWrap: false),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 4,
                        child: ElevatedButton(
                          onPressed: () => widget.onConfirmDestination(
                            _selectedLatLng.latitude,
                            _selectedLatLng.longitude,
                            displayAddress,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF17152B),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            'Pilih Tujuan Ini',
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
