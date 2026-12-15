import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/widgets/adaptive_scroll_text.dart';

/// FlexRide-specific route summary card displaying pickup (green dot),
/// split middle divider with route distance in KM, and destination (red dot).
class FlexRideRouteCard extends StatelessWidget {
  final String pickupText;
  final String destinationText;
  final double? distanceKm;
  final String? pickupNote;
  final EdgeInsetsGeometry margin;

  const FlexRideRouteCard({
    super.key,
    required this.pickupText,
    required this.destinationText,
    this.distanceKm,
    this.pickupNote,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  static double? computeFallbackDistanceKm({
    double? pickupLat,
    double? pickupLng,
    double? dropoffLat,
    double? dropoffLng,
  }) {
    if (pickupLat == null ||
        pickupLng == null ||
        dropoffLat == null ||
        dropoffLng == null) {
      return null;
    }
    if ((pickupLat == 0 && pickupLng == 0) ||
        (dropoffLat == 0 && dropoffLng == 0)) {
      return null;
    }
    final meters = const Distance().as(
      LengthUnit.Meter,
      LatLng(pickupLat, pickupLng),
      LatLng(dropoffLat, dropoffLng),
    );
    if (meters <= 0) return null;
    return meters / 1000.0;
  }

  String? get _formattedDistance {
    final km = distanceKm;
    if (km == null || km <= 0) return null;
    return '${km.toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final distanceLabel = _formattedDistance;
    final trimmedNote = (pickupNote ?? '').trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      margin: margin,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Titik Jemput (Hijau)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: Color(0xFF22C55E),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AdaptiveScrollText(
                      pickupText,
                      maxVisibleLines: 2,
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF17152B),
                        height: 1.35,
                      ),
                    ),
                    if (trimmedNote.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      AdaptiveScrollText(
                        'Patokan: $trimmedNote',
                        maxVisibleLines: 2,
                        style: GoogleFonts.roboto(
                          fontSize: 10.5,
                          color: const Color(0xFF6B6680),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          // Pembatas Tengah Renggang + Belah 2 berisi Jarak KM
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: distanceLabel != null
                ? Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 1,
                          color: const Color(0xFFE6E0FF),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F0FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFFDCD3FF),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          distanceLabel,
                          style: GoogleFonts.poppins(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: 1,
                          color: const Color(0xFFE6E0FF),
                        ),
                      ),
                    ],
                  )
                : Container(
                    height: 1,
                    color: const Color(0xFFE6E0FF),
                  ),
          ),

          // Titik Tujuan (Merah)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE83535),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AdaptiveScrollText(
                  destinationText,
                  maxVisibleLines: 2,
                  style: GoogleFonts.roboto(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

