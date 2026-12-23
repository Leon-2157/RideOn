import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_item_model.dart';

/// Halaman Detail Destinasi Wisata (Temuan A3).
class WisataDetailScreen extends StatefulWidget {
  final WisataItemModel wisata;
  final VoidCallback? onOrderFlexRide;

  const WisataDetailScreen({
    super.key,
    required this.wisata,
    this.onOrderFlexRide,
  });

  @override
  State<WisataDetailScreen> createState() => _WisataDetailScreenState();
}

class _WisataDetailScreenState extends State<WisataDetailScreen> {
  double? _distanceKm;

  @override
  void initState() {
    super.initState();
    _resolveDistance();
  }

  Future<void> _resolveDistance() async {
    final lat = widget.wisata.lat;
    final lng = widget.wisata.lng;
    if (lat == null || lng == null) return;
    try {
      final LatLng? pos = await OsmNominatimService.tryGetKnownUserPosition();
      if (pos == null || !mounted) return;
      final km = _haversineKm(pos.latitude, pos.longitude, lat, lng);
      setState(() => _distanceKm = km);
    } catch (_) {}
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  void _openFlexRide() {
    if (widget.onOrderFlexRide != null) {
      widget.onOrderFlexRide!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FlexRideScreen(
          initialDestination: widget.wisata.title,
          initialDropoffLat: widget.wisata.lat,
          initialDropoffLng: widget.wisata.lng,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wisata;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF9F88FD),
                  Color(0xFFBAA7FD),
                  Color(0xFFEFEAFF),
                  Color(0xFFFFFFFF),
                ],
                stops: [0.0, 0.45, 0.85, 1.0],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(10),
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
                          'Rekomendasi Wisata',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 36),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: SizedBox(
                          width: double.infinity,
                          height: 210,
                          child: RideOnNetworkImage(
                            imageUrl: w.imageAsset,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.landscape_rounded,
                            fallbackIconSize: 48,
                          ),
                        ),
                      ),
                      if (w.isBestseller)
                        Positioned(
                          top: 12,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6B48FC),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Pilihan admin',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    w.title,
                    style: GoogleFonts.poppins(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  if (w.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      w.subtitle,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF6B48FC),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (w.locationLabel.isNotEmpty)
                        _buildInfoChip(
                          Icons.location_on_rounded,
                          w.locationLabel,
                        ),
                      if (_distanceKm != null)
                        _buildInfoChip(
                          Icons.route_rounded,
                          '${_distanceKm!.toStringAsFixed(1)} km garis lurus dari lokasi Anda',
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF9FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDCD7FF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tentang Destinasi',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          w.description.isNotEmpty ? w.description : 'Nikmati perjalanan nyaman dan aman ke destinasi wisata pilihan bersama mitra driver RideOn.',
                          style: GoogleFonts.roboto(
                            fontSize: 13.5,
                            height: 1.55,
                            color: const Color(0xFF4A4763),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('btn_order_flexride_wisata'),
                  onPressed: _openFlexRide,
                  icon: const Icon(Icons.directions_bike_rounded, size: 20),
                  label: Text(
                    'Pesan FlexRide ke Tujuan Ini',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6B48FC),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF3EFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCD7FF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF6B48FC)),
          const SizedBox(width: 5),
          Text(
            text,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF17152B),
            ),
          ),
        ],
      ),
    );
  }
}
