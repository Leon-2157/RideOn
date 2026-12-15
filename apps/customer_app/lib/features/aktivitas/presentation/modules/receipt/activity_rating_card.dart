import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';

/// Rating card for food/service and driver in Activity Summary
class ActivityRatingCard extends StatelessWidget {
  final int foodRating;
  final int driverRating;
  final ValueChanged<int>? onFoodRatingChanged;
  final ValueChanged<int>? onDriverRatingChanged;
  final String driverName;
  final String? driverAvatarUrl;
  final String vehicleInfo;
  final String serviceType;
  final bool isReadOnly;

  const ActivityRatingCard({
    super.key,
    required this.foodRating,
    required this.driverRating,
    this.onFoodRatingChanged,
    this.onDriverRatingChanged,
    required this.driverName,
    this.driverAvatarUrl,
    required this.vehicleInfo,
    this.serviceType = 'FlexFood',
    this.isReadOnly = true,
  });

  @override
  Widget build(BuildContext context) {
    final bool isFoodService = serviceType.toLowerCase().contains('food');
    final String? effectiveAvatar =
        (driverAvatarUrl != null && driverAvatarUrl!.trim().isNotEmpty)
            ? driverAvatarUrl
            : (CustomerApiService.enableLocalFallback
                ? AppAssets.driverGufran
                : null);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          if (isFoodService) ...[
            Text(
              isReadOnly
                  ? 'Rating Makanan Diberikan'
                  : 'Beri Rating Makanan / Restoran',
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF17152B),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (index) {
                final filled = index < foodRating;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: isReadOnly
                      ? null
                      : () => onFoodRatingChanged?.call(index + 1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0),
                    child: Icon(
                      filled ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 28,
                      color: filled
                          ? const Color(0xFFFFCC00)
                          : const Color(0xFFD1D5DB),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            const SizedBox(height: 14),
          ],

          Text(
            isReadOnly ? 'Rating Driver Diberikan' : 'Beri Rating Driver',
            style: GoogleFonts.roboto(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (index) {
              final filled = index < driverRating;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: isReadOnly
                    ? null
                    : () => onDriverRatingChanged?.call(index + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Icon(
                    filled ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 28,
                    color: filled
                        ? const Color(0xFFFFCC00)
                        : const Color(0xFFD1D5DB),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              UserAvatar(
                photoUrl: effectiveAvatar,
                name: driverName,
                size: 44,
                borderColor: AppColors.primary,
                borderWidth: 1.5,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driverName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    Text(
                      vehicleInfo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
