import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Delivery route and address card in Activity Summary
class ActivityDeliveryDetails extends StatelessWidget {
  final String restaurantAddress;
  final String destinationAddress;
  final String? pickupLabel;
  final String? dropoffLabel;
  final double? distanceKm;
  final String serviceType;

  const ActivityDeliveryDetails({
    super.key,
    this.restaurantAddress = 'Lokasi Penjemputan',
    this.destinationAddress = 'Alamat Pengantaran',
    this.pickupLabel,
    this.dropoffLabel,
    this.distanceKm,
    this.serviceType = 'FlexFood',
  });

  String get _pickupAsset {
    switch (serviceType.toLowerCase()) {
      case 'flexride':
        return AppAssets.icFlexRide;
      case 'flexsend':
        return AppAssets.icFlexSend;
      case 'flexfood':
      default:
        return AppAssets.icFlexFood;
    }
  }

  @override
  Widget build(BuildContext context) {
    final distSuffix = (distanceKm != null && distanceKm! > 0)
        ? ' • ${distanceKm!.toStringAsFixed(1)} km'
        : (CustomerApiService.enableLocalFallback ? ' • 1 km' : '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Detail pengantaran',
          style: GoogleFonts.roboto(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                Image.asset(
                  _pickupAsset,
                  width: 18,
                  height: 18,
                  color: const Color(0xFFEB5757),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.place_rounded,
                    size: 18,
                    color: Color(0xFFEB5757),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: SizedBox(
                    height: 28,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(
                        4,
                        (_) => Container(
                          width: 2,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFF94A3B8),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const Icon(
                  Icons.radio_button_checked_rounded,
                  size: 18,
                  color: Color(0xFFEB5757),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pickupLabel ?? 'Alamat restoran / jemput',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                  Text(
                    restaurantAddress,
                    style: GoogleFonts.roboto(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${dropoffLabel ?? 'Alamat pengiriman'}$distSuffix',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                  Text(
                    destinationAddress,
                    style: GoogleFonts.roboto(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
