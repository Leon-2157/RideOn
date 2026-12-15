import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';
import 'package:rideon/features/chat/presentation/pages/chat_screen.dart';

void showFoodContactDriverSheet(
  BuildContext context, {
  required String? orderId,
  required String driverId,
  required String driverName,
  required String driverAvatarUrl,
  required String driverPlate,
  required String driverVehicle,
  required String orderStatus,
}) {
  if (!CustomerApiService.enableLocalFallback && driverId.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Mitra driver belum ditugaskan. Fitur chat & telepon aktif setelah driver menerima pesanan.',
        ),
      ),
    );
    return;
  }
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2DCFE),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Hubungi $driverName',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
            ),
            const SizedBox(height: 18),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE8FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.chat_bubble_rounded,
                    color: Color(0xFF6B48FC), size: 22),
              ),
              title: Text(
                'Kirim Pesan Chat',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B),
                ),
              ),
              subtitle: Text(
                'Gratis via koneksi internet aplikasi',
                style: GoogleFonts.roboto(
                    fontSize: 11, color: const Color(0xFF6B6680)),
              ),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF6B6680)),
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ChatScreen(
                      showBackButton: true,
                      orderId: orderId,
                      driverId: driverId.isNotEmpty ? driverId : null,
                      driverName: driverId.isNotEmpty ? driverName : null,
                      driverAvatarUrl:
                          driverAvatarUrl.isNotEmpty ? driverAvatarUrl : null,
                      driverVehicleInfo: driverPlate.isNotEmpty
                          ? '$driverVehicle • $driverPlate'
                          : driverVehicle,
                      orderStatus: orderStatus,
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 1, color: Color(0xFFF1EEFF)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFD4F7DF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.phone_rounded,
                    color: Color(0xFF28A745), size: 22),
              ),
              title: Text(
                'Panggilan Suara Driver',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B),
                ),
              ),
              subtitle: Text(
                'Panggilan langsung ke driver pengantar',
                style: GoogleFonts.roboto(
                    fontSize: 11, color: const Color(0xFF6B6680)),
              ),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF6B6680)),
              onTap: () {
                Navigator.of(ctx).pop();
                showGeneralDialog(
                  context: context,
                  barrierDismissible: true,
                  barrierLabel: 'VoiceCall',
                  barrierColor: Colors.black.withValues(alpha: 0.35),
                  transitionDuration: const Duration(milliseconds: 300),
                  pageBuilder: (dialogContext, anim1, anim2) {
                    return VoiceCallOverlay(
                      orderId: orderId,
                      peerName: driverName,
                      peerAvatarUrl:
                          driverAvatarUrl.isNotEmpty ? driverAvatarUrl : null,
                    );
                  },
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

class FoodTrackingStatusCard extends StatelessWidget {
  final bool isFinished;
  final String title;
  final String description;
  final double progressValue;

  const FoodTrackingStatusCard({
    super.key,
    required this.isFinished,
    required this.title,
    required this.description,
    required this.progressValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2DCFE), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isFinished
                      ? const Color(0xFFD4F7DF)
                      : const Color(0xFFEDE8FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isFinished
                      ? Icons.check_circle_rounded
                      : Icons.delivery_dining_rounded,
                  size: 22,
                  color: isFinished
                      ? const Color(0xFF28A745)
                      : const Color(0xFF6B48FC),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progressValue,
              backgroundColor: const Color(0xFFE2DCFE),
              valueColor: AlwaysStoppedAnimation<Color>(
                isFinished ? const Color(0xFF28A745) : const Color(0xFF6B48FC),
              ),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }
}

class FoodTrackingDriverCard extends StatelessWidget {
  final String driverAvatarUrl;
  final String driverName;
  final String driverRating;
  final String driverPlate;
  final String driverVehicle;

  const FoodTrackingDriverCard({
    super.key,
    required this.driverAvatarUrl,
    required this.driverName,
    required this.driverRating,
    required this.driverPlate,
    required this.driverVehicle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2DCFE), width: 1),
      ),
      child: Row(
        children: [
          Stack(
            children: [
              UserAvatar(
                photoUrl: driverAvatarUrl.isNotEmpty
                    ? driverAvatarUrl
                    : (CustomerApiService.enableLocalFallback
                        ? AppAssets.driverLuthfi
                        : null),
                name: driverName,
                size: 44,
                borderColor: const Color(0xFF6B48FC),
                borderWidth: 1.5,
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.star_rounded,
                          size: 11, color: Color(0xFFFFB300)),
                      Text(
                        driverRating,
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF17152B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driverName,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (driverPlate.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1B1832),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          driverPlate,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        driverVehicle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.roboto(
                          fontSize: 11,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

