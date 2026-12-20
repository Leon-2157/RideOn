import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/adaptive_scroll_text.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import 'package:rideon/core/widgets/user_avatar.dart';
import '../shared/flexride_route_card.dart';

class DriverTrackingSheet extends StatefulWidget {
  final bool isArrived;
  final bool isTripStarted;
  final bool isDestinationArrived;
  final String? driverName;
  final String? driverPlate;
  final String? driverVehicleBrand;
  final String? driverRating;
  final String? driverAvatarUrl;
  final String? pickupAddress;
  final String? destinationAddress;
  final double? distanceKm;
  final String? pickupNote;
  final VoidCallback onChatWithDriver;
  final VoidCallback onCallWithDriver;
  final VoidCallback onMetDriver;
  final VoidCallback? onCompleteOrder;

  const DriverTrackingSheet({
    super.key,
    required this.isArrived,
    this.isTripStarted = false,
    this.isDestinationArrived = false,
    this.driverName,
    this.driverPlate,
    this.driverVehicleBrand,
    this.driverRating,
    this.driverAvatarUrl,
    this.pickupAddress,
    this.destinationAddress,
    this.distanceKm,
    this.pickupNote,
    required this.onChatWithDriver,
    required this.onCallWithDriver,
    required this.onMetDriver,
    this.onCompleteOrder,
  });

  @override
  State<DriverTrackingSheet> createState() => _DriverTrackingSheetState();
}

class _DriverTrackingSheetState extends State<DriverTrackingSheet> {
  bool _simulatedDestinationArrived = false;

  bool get _isDestinationArrived =>
      widget.isDestinationArrived || _simulatedDestinationArrived;

  @override
  void initState() {
    super.initState();
    _startCooldownIfNeeded();
  }

  @override
  void didUpdateWidget(DriverTrackingSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isTripStarted && widget.isTripStarted) {
      _startCooldownIfNeeded();
    }
  }

  void _startCooldownIfNeeded() {
    if (!CustomerApiService.enableLocalFallback) return;
    if (widget.isTripStarted) {
      _simulatedDestinationArrived = false;
      Future.delayed(const Duration(milliseconds: 4500), () {
        if (mounted) {
          setState(() {
            _simulatedDestinationArrived = true;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isFallback = CustomerApiService.enableLocalFallback;
    final String displayDriverName = (widget.driverName ?? '').isNotEmpty
        ? widget.driverName!
        : (isFallback ? 'Pikri Haykal' : 'Mitra Driver RideOn');
    final String displayPlate = (widget.driverPlate ?? '').isNotEmpty
        ? widget.driverPlate!
        : (isFallback ? 'BG 4563 R' : '');
    final String displayVehicle = (widget.driverVehicleBrand ?? '').isNotEmpty
        ? widget.driverVehicleBrand!
        : (isFallback ? 'Honda Vario 160 Hitam' : 'Kendaraan Mitra');
    final String displayRating = (widget.driverRating ?? '').isNotEmpty
        ? widget.driverRating!
        : '4.9';
    final String displayPickup = (widget.pickupAddress ?? '').isNotEmpty
        ? widget.pickupAddress!
        : (isFallback ? 'Jl. Brawl No. 77' : 'Titik Penjemputan');
    final String displayDestination = (widget.destinationAddress ?? '').isNotEmpty
        ? widget.destinationAddress!
        : 'Tujuan Pengantaran';
    final String displayNote = (widget.pickupNote ?? '').trim();
    final String collapsedStatus = widget.isArrived
        ? 'Driver Sudah Tiba!'
        : (widget.isTripStarted
            ? (_isDestinationArrived
                ? 'Sudah Sampai Tujuan!'
                : 'Menuju Tujuan')
            : 'Driver Menuju Lokasimu');

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: CollapsibleMapSheet(
        expandedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        collapsedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        collapsedChild: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      collapsedStatus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: (widget.isArrived ||
                                (widget.isTripStarted && _isDestinationArrived))
                            ? const Color(0xFF27AE60)
                            : const Color(0xFF6B48FC),
                      ),
                    ),
                    Text(
                      '$displayDriverName${displayPlate.isNotEmpty ? ' • $displayPlate' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        color: const Color(0xFF4A4458),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (widget.isArrived)
                ElevatedButton(
                  onPressed: widget.onMetDriver,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF17152B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size(84, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'Bertemu',
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (widget.isTripStarted && _isDestinationArrived)
                ElevatedButton(
                  onPressed: widget.onCompleteOrder,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF17152B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size(84, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'Selesai',
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else ...[
                GestureDetector(
                  onTap: widget.onChatWithDriver,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE8FF),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: Color(0xFF6B48FC),
                      size: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: widget.onCallWithDriver,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.phone_rounded,
                      color: Color(0xFF27AE60),
                      size: 16,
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

            // Status Pill
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: (widget.isArrived || (widget.isTripStarted && _isDestinationArrived))
                    ? const Color(0xFFD4EDDA)
                    : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (widget.isArrived || (widget.isTripStarted && _isDestinationArrived))
                      ? const Color(0xFF27AE60)
                      : const Color(0xFF6B48FC),
                  width: 1.2,
                ),
              ),
              child: Row(
                children: [
                  if (widget.isArrived) ...[
                    const Icon(Icons.check_circle_rounded,
                        color: Color(0xFF27AE60), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Driver Sudah Tiba di Titik Jemput!',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF27AE60),
                            ),
                          ),
                          AdaptiveScrollText(
                            'Temui $displayDriverName di $displayPickup',
                            maxVisibleLines: 2,
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              color: const Color(0xFF27AE60),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (widget.isTripStarted) ...[
                    if (_isDestinationArrived) ...[
                      const Icon(Icons.check_circle_rounded,
                          color: Color(0xFF27AE60), size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Customer Sudah Sampai di Tujuan!',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF27AE60),
                              ),
                            ),
                            Text(
                              'Perjalanan selesai, terima kasih telah berkendara!',
                              style: GoogleFonts.roboto(
                                fontSize: 10.5,
                                color: const Color(0xFF27AE60),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Expanded(
                        child: Text(
                          'Dalam perjalanan menuju tujuan',
                          style: GoogleFonts.roboto(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ),
                    ],
                  ] else ...[
                    Expanded(
                      child: Text(
                        'Driver Menuju Lokasimu',
                        style: GoogleFonts.roboto(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B48FC),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Driver Card
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  UserAvatar(
                    photoUrl: (widget.driverAvatarUrl ?? '').isNotEmpty
                        ? widget.driverAvatarUrl
                        : (isFallback ? AppAssets.driverPikri : null),
                    name: displayDriverName,
                    size: 48,
                    borderColor: AppColors.primary,
                    borderWidth: 1.5,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayDriverName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (displayPlate.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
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
                            const Icon(Icons.star_rounded,
                                size: 14, color: Color(0xFFF1C40F)),
                            Text(
                              displayRating,
                              style: GoogleFonts.roboto(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayVehicle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.roboto(
                            fontSize: 10.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Chat Icon Button
                  GestureDetector(
                    onTap: widget.onChatWithDriver,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE8FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: Color(0xFF6B48FC),
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Call Icon Button
                  GestureDetector(
                    onTap: widget.onCallWithDriver,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.phone_rounded,
                        color: Color(0xFF27AE60),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Kartu Rute Jemput - Tujuan + KM
            FlexRideRouteCard(
              pickupText: displayPickup,
              destinationText: displayDestination,
              distanceKm: widget.distanceKm,
              pickupNote: displayNote,
              margin: const EdgeInsets.only(bottom: 14),
            ),

            // Bottom Action Button: 'Saya sudah Bertemu Driver'
            if (widget.isArrived)
              Align(
                alignment: Alignment.center,
                child: GestureDetector(
                  onTap: widget.onMetDriver,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17152B),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Saya sudah Bertemu Driver',
                          style: GoogleFonts.roboto(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Bottom Action Button: 'Selesaikan Orderan' (HANYA MUNCUL & BISA DITEKAN SETELAH CUSTOMER SUDAH SAMPAI DI TUJUAN)
            if (widget.isTripStarted && _isDestinationArrived)
              Align(
                alignment: Alignment.center,
                child: GestureDetector(
                  onTap: widget.onCompleteOrder,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17152B),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            size: 16, color: Colors.white),
                        const SizedBox(width: 8),
                        Text(
                          'Selesaikan Orderan',
                          style: GoogleFonts.roboto(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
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
