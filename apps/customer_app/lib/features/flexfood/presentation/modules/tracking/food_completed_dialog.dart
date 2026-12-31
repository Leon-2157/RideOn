import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/food_review_field.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';

void showFoodOrderCompletedDialog(
  BuildContext context, {
  required String restaurantName,
  required int cartQuantity,
  required String foodTitle,
  required String driverName,
  required String driverPlate,
  required String deliveryLabel,
  required String deliveryAddress,
  required String orderCode,
  required int totalPrice,
  required String? orderId,
  required VoidCallback onFinish,
}) {
  int givenDriverRating = 0;
  int givenRestoRating = 0;
  String publicReview = '';
  bool submitting = false;
  bool submitFailed = false;

  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'OrderCompletedDialog',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (dialogContext, anim1, anim2) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final hasRatedBoth = givenDriverRating > 0 && givenRestoRating > 0;

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
            ),
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 26),
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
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
                          width: 52,
                          height: 52,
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
                              size: 30,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Pesanan Selesai!',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Makanan telah sampai dan diterima dengan baik.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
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
                              _buildDetailRow('Restoran', restaurantName),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                'Menu',
                                '${cartQuantity}x $foodTitle',
                              ),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                'Driver',
                                driverPlate.isNotEmpty
                                    ? '$driverName ($driverPlate)'
                                    : driverName,
                              ),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                'Alamat',
                                '$deliveryLabel ($deliveryAddress)',
                              ),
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
                                      'Nomor Orderan',
                                      style: GoogleFonts.roboto(
                                        fontSize: 10.5,
                                        color: const Color(0xFF6B6680),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      orderCode.isNotEmpty ? orderCode : '-',
                                      style: GoogleFonts.poppins(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                        color: const Color(0xFF17152B),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Total Pembayaran',
                                      style: GoogleFonts.roboto(
                                        fontSize: 10.5,
                                        color: const Color(0xFF6B6680),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'Rp ${totalPrice.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
                                      style: GoogleFonts.poppins(
                                        fontSize: 16,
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
                        _buildRatingRow(
                          label: 'Beri Nilai Restoran',
                          score: givenRestoRating,
                          onSelect: (s) =>
                              setDialogState(() => givenRestoRating = s),
                        ),
                        const SizedBox(height: 10),
                        _buildRatingRow(
                          label: 'Beri Nilai Driver',
                          score: givenDriverRating,
                          onSelect: (s) =>
                              setDialogState(() => givenDriverRating = s),
                        ),
                        const SizedBox(height: 16),
                        if (!CustomerApiService.enableLocalFallback) ...[
                          FoodReviewField(
                            onChanged: (value) => publicReview = value,
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (submitFailed) ...[
                          const Text(
                            'Rating belum terkirim. Coba lagi atau beri rating nanti di Riwayat.',
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                              onFinish();
                            },
                            child: const Text('Nanti saja'),
                          ),
                        ],
                        GestureDetector(
                          onTap: hasRatedBoth && !submitting
                              ? () async {
                                  if (submitting) return;
                                  setDialogState(() {
                                    submitting = true;
                                    submitFailed = false;
                                  });
                                  final oid = orderId ?? '';
                                  if (oid.isNotEmpty &&
                                      CustomerApiService().hasSession &&
                                      !CustomerApiService.enableLocalFallback) {
                                    try {
                                      await CustomerApiService().submitRating(
                                        oid,
                                        driverScore: givenDriverRating,
                                        storeScore: givenRestoRating,
                                        publicFoodReview: publicReview,
                                      );
                                    } catch (e) {
                                      if (!dialogContext.mounted) return;
                                      if (e is! CustomerApiException ||
                                          e.statusCode != 409) {
                                        setDialogState(() {
                                          submitting = false;
                                          submitFailed = true;
                                        });
                                        return;
                                      }
                                    }
                                  }
                                  if (dialogContext.mounted) {
                                    Navigator.of(dialogContext).pop();
                                  }
                                  onFinish();
                                }
                              : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            height: 44,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: hasRatedBoth
                                  ? const Color(0xFF17152B)
                                  : const Color(0xFFC4C2CF),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: hasRatedBoth
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.15,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                submitting
                                    ? 'Mengirim…'
                                    : hasRatedBoth
                                    ? 'Selesai'
                                    : 'Beri Rating Restoran & Driver',
                                style: GoogleFonts.roboto(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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

Widget _buildRatingRow({
  required String label,
  required int score,
  required ValueChanged<int> onSelect,
}) {
  return Column(
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          if (score > 0)
            Text(
              '$score / 5',
              style: GoogleFonts.roboto(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF6B48FC),
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(5, (index) {
          final starIndex = index + 1;
          final isFilled = starIndex <= score;
          return GestureDetector(
            onTap: () => onSelect(starIndex),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                isFilled ? Icons.star_rounded : Icons.star_border_rounded,
                size: 28,
                color: isFilled
                    ? const Color(0xFFF1C40F)
                    : const Color(0xFFC7BCFE),
              ),
            ),
          );
        }),
      ),
    ],
  );
}

Widget _buildDetailRow(String label, String value) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: GoogleFonts.roboto(
          fontSize: 11.5,
          color: const Color(0xFF6B6680),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF17152B),
          ),
        ),
      ),
    ],
  );
}
