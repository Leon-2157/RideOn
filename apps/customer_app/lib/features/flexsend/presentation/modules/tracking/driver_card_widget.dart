import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import '../../../../chat/presentation/modules/call/voice_call_overlay.dart';
import '../../../../chat/presentation/pages/chat_screen.dart';

class DriverCardWidget extends StatelessWidget {
  final VoidCallback? onChat;
  final VoidCallback? onCall;
  final String? orderId;
  final String? driverId;
  final String? driverName;
  final String? driverPlate;
  final String? driverVehicleBrand;
  final String? driverRating;
  final String? driverAvatarUrl;
  final String? orderStatus;

  const DriverCardWidget({
    super.key,
    this.onChat,
    this.onCall,
    this.orderId,
    this.driverId,
    this.driverName,
    this.driverPlate,
    this.driverVehicleBrand,
    this.driverRating,
    this.driverAvatarUrl,
    this.orderStatus,
  });

  @override
  Widget build(BuildContext context) {
    final bool isFallback = CustomerApiService.enableLocalFallback;
    final String displayName = (driverName ?? '').isNotEmpty
        ? driverName!
        : (isFallback ? 'Pikri Haykal' : 'Mitra Driver RideOn');
    final String displayPlate = (driverPlate ?? '').isNotEmpty
        ? driverPlate!
        : (isFallback ? 'BG 4563 R' : '');
    final String displayVehicle = (driverVehicleBrand ?? '').isNotEmpty
        ? driverVehicleBrand!
        : (isFallback ? 'Honda Vario 160 Hitam' : 'Kendaraan Mitra');
    final String displayRating = (driverRating ?? '').isNotEmpty
        ? driverRating!
        : (isFallback ? '4.9' : '-');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          UserAvatar(
            photoUrl: (driverAvatarUrl ?? '').isNotEmpty
                ? driverAvatarUrl
                : (isFallback ? AppAssets.driverPikri : null),
            name: displayName,
            size: 48,
          ),
          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.star, size: 14, color: Color(0xFFFFB300)),
                    const SizedBox(width: 2),
                    Text(
                      displayRating,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (displayPlate.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          displayPlate,
                          style: GoogleFonts.roboto(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        displayVehicle,
                        style: GoogleFonts.roboto(
                          fontSize: 10.5,
                          color: const Color(0xFF6B6680),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          IconButton(
            icon: const Icon(Icons.chat_bubble_outline_rounded,
                color: Color(0xFF6B48FC)),
            onPressed: onChat ??
                () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => ChatScreen(
                        showBackButton: true,
                        initialShowDetail: true,
                        orderId: orderId,
                        driverId: driverId,
                        driverName: displayName,
                        driverAvatarUrl: driverAvatarUrl,
                        driverVehicleInfo: displayPlate.isNotEmpty
                            ? '$displayVehicle • $displayPlate'
                            : displayVehicle,
                        orderStatus: orderStatus,
                      ),
                    ),
                  );
                },
          ),
          GestureDetector(
            onTap: onCall ??
                () {
                  showGeneralDialog(
                    context: context,
                    barrierDismissible: true,
                    barrierLabel: 'VoiceCall',
                    barrierColor: Colors.black.withValues(alpha: 0.35),
                    transitionDuration: const Duration(milliseconds: 300),
                    pageBuilder: (dialogContext, anim1, anim2) {
                      return VoiceCallOverlay(
                        orderId: orderId,
                        peerName: '$displayName (Driver)',
                        peerAvatarUrl: driverAvatarUrl,
                      );
                    },
                  );
                },
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFE8F7ED),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.call_rounded,
                  size: 18, color: Color(0xFF28A745)),
            ),
          ),
        ],
      ),
    );
  }
}
