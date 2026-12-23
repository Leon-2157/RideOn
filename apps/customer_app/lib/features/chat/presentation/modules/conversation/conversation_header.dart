import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/user_avatar.dart';

class ConversationHeader extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onCall;
  final bool isCustomerService;
  final String? customTitle;
  final String? customSubtitle;
  final String? avatarUrl;
  final bool isOnline;
  final bool canCall;

  const ConversationHeader({
    super.key,
    required this.onBack,
    required this.onCall,
    this.isCustomerService = false,
    this.customTitle,
    this.customSubtitle,
    this.avatarUrl,
    this.isOnline = true,
    this.canCall = true,
  });

  @override
  Widget build(BuildContext context) {
    final String displayTitle =
        customTitle ??
        (isCustomerService
            ? 'Customer Service RideOn'
            : (CustomerApiService.enableLocalFallback
                  ? 'Fikri haykal (Driver)'
                  : 'Mitra Driver RideOn'));
    final String displaySubtitle =
        customSubtitle ??
        (isCustomerService
            ? 'Asisten AI dan tiket bantuan'
            : (CustomerApiService.enableLocalFallback
                  ? 'Online ( Sedang di Toko )'
                  : (isOnline ? 'Online' : 'Offline')));
    final bool effectiveOnline = !isCustomerService && isOnline;

    return Container(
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
        boxShadow: [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onBack,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 12),

              Stack(
                clipBehavior: Clip.none,
                children: [
                  if (isCustomerService)
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF6B48FC),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.support_agent_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    )
                  else
                    UserAvatar(
                      photoUrl: (avatarUrl ?? '').isNotEmpty
                          ? avatarUrl
                          : (CustomerApiService.enableLocalFallback
                                ? AppAssets.driverPikri
                                : null),
                      name: displayTitle,
                      size: 44,
                    ),
                  if (!isCustomerService)
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: effectiveOnline
                              ? const Color(0xFF22C55E)
                              : const Color(0xFF94A3B8),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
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
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E143E),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      displaySubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: effectiveOnline
                            ? const Color(0xFF1E143E).withValues(alpha: 0.8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),

              if (!isCustomerService)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: canCall
                      ? onCall
                      : () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Panggilan suara hanya tersedia saat driver online pada pesanan aktif.',
                              ),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: canCall
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.call_rounded,
                      color: canCall
                          ? const Color(0xFF16A34A)
                          : const Color(0xFF94A3B8),
                      size: 22,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
