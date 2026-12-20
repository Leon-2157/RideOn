import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../models/flexsend_item_model.dart';

String _formatRupiah(int amount) {
  return amount.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (Match m) => '${m[1]}.',
      );
}

void showFlexSendCompletionDialog(
  BuildContext context, {
  required List<FlexSendLocation> locations,
  required String? orderId,
  required String? orderCode,
  required String? driverName,
  required String? driverPlate,
  required String? selectedPaymentMethod,
  required int actualGrandTotal,
  required VoidCallback onFinish,
}) {
  int givenRating = 5;

  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Order Completed Dialog',
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (dialogContext, anim1, anim2) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final bool isFallback = CustomerApiService.enableLocalFallback;
          final orderNumber = (orderCode ?? '').isNotEmpty
              ? orderCode!
              : ((orderId ?? '').isNotEmpty
                  ? orderId!
                  : (isFallback
                      ? 'ORD-FS-${Random().nextInt(899999) + 100000}'
                      : '-'));
          final driverLabel = (driverName ?? '').isNotEmpty
              ? ((driverPlate ?? '').isNotEmpty
                  ? '$driverName ($driverPlate)'
                  : driverName!)
              : (isFallback
                  ? 'Pikri Haykal (BG 4563 R)'
                  : 'Mitra Driver RideOn');
          final methodLabel = selectedPaymentMethod == 'qris'
              ? 'QRIS / Non-Tunai (Lunas)'
              : 'Tunai / Cash Langsung';

          return Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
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
                child: SingleChildScrollView(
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
                      const SizedBox(height: 12),
                      Text(
                        'Pembayaran Selesai!',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Belanjaan titipan Anda telah diterima dengan baik.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.roboto(
                          fontSize: 11,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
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
                            _buildDialogRow(
                              'Layanan',
                              'FlexSend (Titip Belanja)',
                            ),
                            const SizedBox(height: 6),
                            _buildDialogRow('Mitra Driver', driverLabel),
                            const SizedBox(height: 6),
                            _buildDialogRow(
                              'Toko Belanja',
                              locations.isNotEmpty
                                  ? locations.map((e) => e.name).join(', ')
                                  : 'Lokasi Belanja',
                            ),
                            const SizedBox(height: 6),
                            _buildDialogRow('Metode Pembayaran', methodLabel),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Divider(
                                height: 1,
                                color: Color(0xFFECEAF5),
                              ),
                            ),
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'Nomor Pesanan',
                                    style: GoogleFonts.roboto(
                                      fontSize: 10.5,
                                      color: const Color(0xFF6B6680),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    orderNumber,
                                    style: GoogleFonts.poppins(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: const Color(0xFF17152B),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Total Pelunasan',
                                    style: GoogleFonts.roboto(
                                      fontSize: 10.5,
                                      color: const Color(0xFF6B6680),
                                    ),
                                  ),
                                  Text(
                                    'Rp ${_formatRupiah(actualGrandTotal)}',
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
                      const SizedBox(height: 14),
                      Text(
                        'Beri Nilai Driver',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(5, (starIdx) {
                          final star = starIdx + 1;
                          return IconButton(
                            iconSize: 26,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            icon: Icon(
                              star <= givenRating
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              color: const Color(0xFFFFB300),
                            ),
                            onPressed: () {
                              setDialogState(() => givenRating = star);
                            },
                          );
                        }),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_dialog_selesai_flexsend'),
                          onPressed: () async {
                            final oid = orderId ?? '';
                            if (oid.isNotEmpty &&
                                CustomerApiService().hasSession &&
                                !CustomerApiService.enableLocalFallback) {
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
                            onFinish();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF17152B),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            'Selesai',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

Widget _buildDialogRow(String label, String value) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: GoogleFonts.roboto(
          fontSize: 11,
          color: const Color(0xFF6B6680),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF17152B),
          ),
        ),
      ),
    ],
  );
}

