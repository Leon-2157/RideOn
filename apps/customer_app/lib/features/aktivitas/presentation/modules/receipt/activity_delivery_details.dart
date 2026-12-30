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
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 20,
                child: Column(
                  children: [
                    SizedBox(
                      height: 18,
                      child: Center(
                        child: Image.asset(
                          _pickupAsset,
                          width: 18,
                          height: 18,
                          color: AppColors.primary,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.place_rounded,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: SizedBox(
                        width: 2,
                        child: CustomPaint(
                          painter: _DashedVerticalLinePainter(
                            color: AppColors.primary.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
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
                      const SizedBox(height: 2),
                      Text(
                        restaurantAddress,
                        style: GoogleFonts.roboto(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: 20,
              height: 18,
              child: Center(
                child: Icon(
                  Icons.radio_button_checked_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${dropoffLabel ?? 'Alamat pengiriman'}$distSuffix',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    destinationAddress,
                    style: GoogleFonts.roboto(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dark,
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

class _DashedVerticalLinePainter extends CustomPainter {
  static const double _dashHeight = 4.0;
  static const double _dashGap = 3.0;

  final Color color;

  const _DashedVerticalLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height <= 0 || size.width <= 0) return;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    const step = _dashHeight + _dashGap;
    final count = ((size.height + _dashGap) / step).floor();

    if (count <= 0) {
      final rect = Rect.fromLTWH(0, 0, size.width, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(size.width / 2)),
        paint,
      );
      return;
    }

    final totalDrawnHeight = count * _dashHeight + (count - 1) * _dashGap;
    final startY = (size.height - totalDrawnHeight) / 2;

    for (var i = 0; i < count; i++) {
      final top = startY + i * step;
      final rect = Rect.fromLTWH(0, top, size.width, _dashHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(size.width / 2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedVerticalLinePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
