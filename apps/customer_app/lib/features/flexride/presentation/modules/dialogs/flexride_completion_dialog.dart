import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';

String _formatPrice(int amount) {
  return amount.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]}.',
      );
}

void showFlexRideCompletionDialog(
  BuildContext context, {
  required String? activeOrderId,
  required String orderCode,
  required String driverName,
  required String driverPlate,
  required String selectedVehicle,
  required int selectedVehiclePrice,
  required bool isLiveMode,
  required VoidCallback onCompleted,
}) {
  int givenRating = 0;

  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'SelesaikanOrderan',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (dialogContext, anim1, anim2) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final bool hasRated = givenRating > 0;

          return Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F9EE),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF6CE19B),
                          width: 2,
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.check_rounded,
                          color: Color(0xFF27AE60),
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Selesaikan Orderan',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9F8FD),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFE8E5F5),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildDetailRow(
                            'Driver',
                            driverName.isNotEmpty
                                ? driverName
                                : (CustomerApiService.enableLocalFallback
                                    ? 'Fikri Haikal'
                                    : 'Mitra Driver RideOn'),
                          ),
                          const SizedBox(height: 8),
                          _buildDetailRow('Jenis Kendaraan', selectedVehicle),
                          const SizedBox(height: 8),
                          _buildDetailRow(
                            'Nomor Kendaraan',
                            driverPlate.isNotEmpty
                                ? driverPlate
                                : (CustomerApiService.enableLocalFallback
                                    ? 'BG 4563 R'
                                    : '-'),
                          ),
                          const SizedBox(height: 8),
                          _buildDetailRow(
                            'Nama Customer',
                            (CustomerApiService().cachedUserName ?? '')
                                    .isNotEmpty
                                ? CustomerApiService().cachedUserName!
                                : (CustomerApiService.enableLocalFallback
                                    ? 'Muhammad Taufiq'
                                    : 'Pelanggan'),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(
                              height: 1,
                              color: Color(0xFFECEAF5),
                            ),
                          ),
                          Center(
                            child: Column(
                              children: [
                                Text(
                                  'Nomor Orderan',
                                  style: GoogleFonts.roboto(
                                    fontSize: 11,
                                    color: const Color(0xFF6B6680),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  orderCode.isNotEmpty
                                      ? orderCode
                                      : (CustomerApiService.enableLocalFallback
                                          ? 'ORD-982184-FLX'
                                          : '-'),
                                  style: GoogleFonts.poppins(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Biaya Orderan',
                                  style: GoogleFonts.roboto(
                                    fontSize: 11,
                                    color: const Color(0xFF6B6680),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Rp ${_formatPrice(selectedVehiclePrice)}',
                                  style: GoogleFonts.poppins(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Beri Nilai Driver',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        final starIndex = index + 1;
                        final isFilled = starIndex <= givenRating;
                        return GestureDetector(
                          onTap: () {
                            setDialogState(() => givenRating = starIndex);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              isFilled
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              size: 32,
                              color: isFilled
                                  ? const Color(0xFFF1C40F)
                                  : const Color(0xFFC7BCFE),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 18),
                    GestureDetector(
                      onTap: hasRated
                          ? () async {
                              final oid = activeOrderId ?? '';
                              if (oid.isNotEmpty && isLiveMode) {
                                try {
                                  await CustomerApiService().submitRating(
                                    oid,
                                    driverScore: givenRating,
                                  );
                                } catch (_) {}
                              }
                              if (dialogContext.mounted) {
                                Navigator.of(dialogContext).pop();
                              }
                              onCompleted();
                            }
                          : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 46,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: hasRated
                              ? const Color(0xFF17152B)
                              : const Color(0xFFC4C2CF),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: hasRated
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.15),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ]
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            'Selesai',
                            style: GoogleFonts.roboto(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: hasRated
                                  ? Colors.white
                                  : const Color(0xFF7E7B8E),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

Widget _buildDetailRow(String label, String value) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: GoogleFonts.roboto(
          fontSize: 11,
          color: const Color(0xFF6B6680),
        ),
      ),
      Text(
        value,
        style: GoogleFonts.roboto(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF17152B),
        ),
      ),
    ],
  );
}

