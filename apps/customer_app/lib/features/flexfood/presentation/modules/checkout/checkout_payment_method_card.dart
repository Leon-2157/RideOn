import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';

class CheckoutPaymentMethodCard extends StatelessWidget {
  final String selectedPaymentMethod;
  final bool isQrScannedAndPaid;
  final bool isPreparingQris;
  final bool isCheckingQris;
  final QrisPaymentResult? qrisPayment;
  final String? paymentError;
  final int totalPrice;
  final ValueChanged<String> onSelectMethod;
  final VoidCallback onCheckQrisStatus;

  const CheckoutPaymentMethodCard({
    super.key,
    required this.selectedPaymentMethod,
    required this.isQrScannedAndPaid,
    required this.isPreparingQris,
    required this.isCheckingQris,
    required this.qrisPayment,
    required this.paymentError,
    required this.totalPrice,
    required this.onSelectMethod,
    required this.onCheckQrisStatus,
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
            'Pilih Metode Pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          Opacity(
            opacity: isQrScannedAndPaid ? 0.45 : 1.0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isQrScannedAndPaid ? null : () => onSelectMethod('tunai'),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                            'Bayar langsung ke driver saat pesanan tiba',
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
                          'Scan barcode pembayaran ke driver/resto',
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
          if (selectedPaymentMethod == 'qris') ...[
            const SizedBox(height: 12),
            _buildQrisPanel(context),
          ],
        ],
      ),
    );
  }

  Widget _buildQrisPanel(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F8FD),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF6B48FC).withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        children: [
          Text(
            'Scan QRIS Pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Nominal: Rp ${qrisPayment?.payableAmount ?? totalPrice}',
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF6B48FC),
            ),
          ),
          if (qrisPayment != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2DCFE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Base: Rp ${qrisPayment!.baseAmount} • Kode Unik: +${qrisPayment!.uniqueCode}',
                    style: GoogleFonts.roboto(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF4B4763),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Transfer Tepat: Rp ${qrisPayment!.payableAmount}',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (paymentError != null) ...[
            const SizedBox(height: 6),
            Text(
              paymentError!,
              textAlign: TextAlign.center,
              style: GoogleFonts.roboto(
                fontSize: 10.5,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (isPreparingQris)
            const SizedBox(
              width: 170,
              height: 170,
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                ),
              ),
            )
          else if (isQrScannedAndPaid)
            Container(
              width: 160,
              height: 150,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF10B981), width: 2),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_rounded,
                      color: Color(0xFF10B981), size: 48),
                  const SizedBox(height: 8),
                  Text(
                    'Saldo Masuk & Lunas',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                QrisMatrixImage(
                  qrPngBase64: qrisPayment?.qrPngBase64 ?? '',
                  qrSvg: qrisPayment?.qrSvg ?? '',
                  size: 175,
                ),
                if ((qrisPayment?.referenceId ?? '').isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Ref: ${qrisPayment!.referenceId}',
                    style: GoogleFonts.roboto(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                ],
              ],
            ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isQrScannedAndPaid
                  ? const Color(0xFFE8F8F0)
                  : const Color(0xFFF0EDFF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isQrScannedAndPaid)
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                    ),
                  )
                else
                  const Icon(Icons.check_circle,
                      color: Color(0xFF10B981), size: 14),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isQrScannedAndPaid
                        ? 'Verifikasi Pembayaran Berhasil'
                        : 'Menunggu sistem mendeteksi pembayaran...',
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isQrScannedAndPaid
                          ? const Color(0xFF10B981)
                          : const Color(0xFF6B48FC),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!isQrScannedAndPaid) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('btn_check_qris_status'),
              onPressed: isCheckingQris ? null : onCheckQrisStatus,
              icon: isCheckingQris
                  ? const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 14),
              label: Text(
                'Cek Status Pembayaran',
                style: GoogleFonts.poppins(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => onSelectMethod('tunai'),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2DCFE)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.close_rounded,
                        size: 14, color: Color(0xFF6B6680)),
                    const SizedBox(width: 4),
                    Text(
                      'Batal / Ganti ke Tunai',
                      style: GoogleFonts.poppins(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

