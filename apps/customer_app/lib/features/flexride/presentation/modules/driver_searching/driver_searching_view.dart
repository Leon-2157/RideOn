import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import '../shared/flexride_route_card.dart';

class DriverSearchingView extends StatelessWidget {
  final String vehicleName;
  final int vehiclePrice;
  final String pickupAddress;
  final String destination;
  final double? distanceKm;
  final VoidCallback onCancel;

  const DriverSearchingView({
    super.key,
    required this.vehicleName,
    required this.vehiclePrice,
    this.pickupAddress = 'lokasi penjemputanmu',
    required this.destination,
    this.distanceKm,
    required this.onCancel,
  });

  String _formatPrice(int price) {
    return price.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
        );
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: CollapsibleMapSheet(
        expandedPadding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        collapsedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        collapsedChild: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  color: Color(0xFF5B36F5),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Mencari Driver ($vehicleName)...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E143E),
                      ),
                    ),
                    Text(
                      'Rp ${_formatPrice(vehiclePrice)}'
                      '${distanceKm != null && distanceKm! > 0 ? ' • ${distanceKm!.toStringAsFixed(1)} km' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        color: const Color(0xFF6B48FC),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onCancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFE83535),
                  side: BorderSide(
                    color: const Color(0xFFE83535).withValues(alpha: 0.5),
                  ),
                  minimumSize: const Size(64, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  'Batal',
                  style: GoogleFonts.roboto(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Animated Dual Concentric Radar Icon
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF5B36F5), width: 3),
              ),
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: const Color(0xFF5B36F5), width: 2.5),
                  ),
                  child: Center(
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: const BoxDecoration(
                        color: Color(0xFF5B36F5),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Title
            Text(
              'Menghubungkan ke Driver...',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E143E),
              ),
            ),
            const SizedBox(height: 4),

            // Vehicle + Price Pill
            Text(
              '$vehicleName • Rp ${_formatPrice(vehiclePrice)}',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF5B36F5),
              ),
            ),
            const SizedBox(height: 14),

            // Kartu Rute Jemput - Tujuan + KM
            FlexRideRouteCard(
              pickupText: pickupAddress.trim().isNotEmpty
                  ? pickupAddress.trim()
                  : 'Titik Penjemputan',
              destinationText: destination,
              distanceKm: distanceKm,
              margin: const EdgeInsets.only(bottom: 12),
            ),

            // Batalkan Pemesanan Button
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onCancel,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFFE83535).withValues(alpha: 0.5),
                    width: 1.2,
                  ),
                ),
                child: Center(
                  child: Text(
                    'BATALKAN PEMESANAN',
                    style: GoogleFonts.roboto(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFE83535),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
