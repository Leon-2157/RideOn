import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';

class CheckoutPaymentMethodCard extends StatelessWidget {
  final String selectedPaymentMethod;
  final bool isQrScannedAndPaid;
  final bool isPreparingQris;
  final Widget? panel;
  final String? paymentError;
  final int totalPrice;
  final ValueChanged<String> onSelectMethod;

  const CheckoutPaymentMethodCard({
    super.key,
    required this.selectedPaymentMethod,
    required this.isQrScannedAndPaid,
    required this.isPreparingQris,
    this.panel,
    required this.paymentError,
    required this.totalPrice,
    required this.onSelectMethod,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF6B48FC).withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Metode Pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          Opacity(
            opacity: 0.6,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: selectedPaymentMethod == 'tunai'
                      ? const Color(0xFFF7F7FA)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedPaymentMethod == 'tunai'
                        ? const Color(0xFF6B48FC)
                        : AppColors.divider,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.payments_rounded,
                        color: Color(0xFF10B981),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tunai / Cash Langsung',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: selectedPaymentMethod == 'tunai'
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            'Tunai belum tersedia untuk FlexFood. Gunakan QRIS simulasi QA.',
                            style: GoogleFonts.poppins(
                              fontSize: 9.5,
                              color: const Color(0xFF8E88A8),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selectedPaymentMethod == 'tunai'
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: selectedPaymentMethod == 'tunai'
                          ? const Color(0xFF6B48FC)
                          : AppColors.divider,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelectMethod('qris'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: selectedPaymentMethod == 'qris'
                    ? const Color(0xFFF7F7FA)
                    : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selectedPaymentMethod == 'qris'
                      ? const Color(0xFF6B48FC)
                      : AppColors.divider,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F3FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.qr_code_2_rounded,
                      color: Color(0xFF6B48FC),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'QRIS (Non-Tunai)',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: selectedPaymentMethod == 'qris'
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        Text(
                          'Simulasi QA, tanpa pembayaran nyata',
                          style: GoogleFonts.poppins(
                            fontSize: 9.5,
                            color: const Color(0xFF8E88A8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    selectedPaymentMethod == 'qris'
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: selectedPaymentMethod == 'qris'
                        ? const Color(0xFF6B48FC)
                        : AppColors.divider,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          if (panel != null || paymentError != null) ...[
            const SizedBox(height: 12),
            panel ?? Text(paymentError!),
          ],
        ],
      ),
    );
  }
}
