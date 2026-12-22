import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import '../header/flexsend_header.dart';
import 'driver_card_widget.dart';

class DriverFoundView extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onProceed;
  final String? orderId;
  final String? driverId;
  final String? driverName;
  final String? driverPlate;
  final String? driverVehicleBrand;
  final String? driverRating;
  final String? driverAvatarUrl;
  final String? orderStatus;
  final Widget? mapBackground;

  const DriverFoundView({
    super.key,
    required this.onBack,
    required this.onProceed,
    this.orderId,
    this.driverId,
    this.driverName,
    this.driverPlate,
    this.driverVehicleBrand,
    this.driverRating,
    this.driverAvatarUrl,
    this.orderStatus,
    this.mapBackground,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F5FF),
      body: Stack(
        children: [
          // Background Peta
          Positioned.fill(
            child: mapBackground ??
                Image.asset(
                  AppAssets.mapFlexSend,
                  fit: BoxFit.cover,
                ),
          ),

          // Header FlexSend Konsisten di bagian atas
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FlexSendHeader(
              title: 'FlexSend',
              onBack: onBack,
            ),
          ),

          // Bottom Sheet Semi-Transparan Konsisten FlexRide (bisa di-minimize)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: CollapsibleMapSheet(
              expandedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
              collapsedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              collapsedChild: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF22C55E),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Driver ditemukan • ${driverName ?? 'Mitra Driver'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                    ),
                    if (CustomerApiService.enableLocalFallback) ...[
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: onProceed,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF17152B),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          minimumSize: const Size(76, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          'Lanjut',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Status Banner: Driver ditemukan!
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: const Color(0xFF6B48FC), width: 1.2),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0A000000),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF22C55E),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Driver ditemukan!',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                CustomerApiService.enableLocalFallback
                                    ? 'Estimasi tiba 3 mnt'
                                    : 'Menuju lokasi belanja',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Driver Profile Card
                      DriverCardWidget(
                        orderId: orderId,
                        driverId: driverId,
                        driverName: driverName,
                        driverPlate: driverPlate,
                        driverVehicleBrand: driverVehicleBrand,
                        driverRating: driverRating,
                        driverAvatarUrl: driverAvatarUrl,
                        orderStatus: orderStatus,
                      ),
                      const SizedBox(height: 14),

                      if (CustomerApiService.enableLocalFallback)
                        Center(
                          child: SizedBox(
                            width: 220,
                            height: 42,
                            child: ElevatedButton(
                              key: const Key('btn_lanjut_driver_ini'),
                              onPressed: onProceed,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF17152B),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                'Lanjutkan Pesanan',
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Menunggu driver tiba di lokasi dan memulai belanja...',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
          ),
        ],
      ),
    );
  }
}
