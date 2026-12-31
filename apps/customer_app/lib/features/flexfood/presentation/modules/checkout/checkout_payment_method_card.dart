import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/bank_va_widgets.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';
import 'package:url_launcher/url_launcher.dart';

class CheckoutPaymentMethodCard extends StatelessWidget {
  final String selectedPaymentMethod;
  final String? selectedBankCode;
  final bool isQrScannedAndPaid;
  final bool isPreparingQris;
  final bool isCheckingQris;
  final QrisPaymentResult? qrisPayment;
  final String? paymentError;
  final int totalPrice;
  final ValueChanged<String> onSelectMethod;
  final ValueChanged<String>? onSelectBank;
  final VoidCallback onCheckQrisStatus;

  const CheckoutPaymentMethodCard({
    super.key,
    required this.selectedPaymentMethod,
    this.selectedBankCode,
    required this.isQrScannedAndPaid,
    required this.isPreparingQris,
    required this.isCheckingQris,
    required this.qrisPayment,
    required this.paymentError,
    required this.totalPrice,
    required this.onSelectMethod,
    this.onSelectBank,
    required this.onCheckQrisStatus,
  });

  Widget _buildOptionTile({
    required String methodKey,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    bool disabled = false,
  }) {
    final isSelected = selectedPaymentMethod == methodKey;
    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: disabled ? null : () => onSelectMethod(methodKey),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFF7F7FA) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? const Color(0xFF6B48FC) : AppColors.divider,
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
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w400,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.poppins(
                        fontSize: 9.5,
                        color: const Color(0xFF8E88A8),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color:
                    isSelected ? const Color(0xFF6B48FC) : AppColors.divider,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isGateway = selectedPaymentMethod == 'qris' ||
        selectedPaymentMethod == 'bank_transfer';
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
          _buildOptionTile(
            methodKey: 'tunai',
            icon: Icons.payments_rounded,
            iconColor: const Color(0xFF10B981),
            title: 'Tunai / Cash Langsung',
            subtitle: 'Bayar langsung ke driver saat pesanan tiba',
            disabled: isQrScannedAndPaid,
          ),
          const SizedBox(height: 8),
          _buildOptionTile(
            methodKey: 'dompet',
            icon: Icons.account_balance_wallet_rounded,
            iconColor: const Color(0xFFF59E0B),
            title: 'Dompet RideOn',
            subtitle: 'Potong otomatis dari saldo Dompet RideOn',
            disabled: isQrScannedAndPaid,
          ),
          const SizedBox(height: 8),
          _buildOptionTile(
            methodKey: 'qris',
            icon: Icons.qr_code_2_rounded,
            iconColor: const Color(0xFF6B48FC),
            title: 'QRIS (Midtrans)',
            subtitle: 'Scan QRIS semua e-wallet & m-banking',
          ),
          const SizedBox(height: 8),
          _buildOptionTile(
            methodKey: 'bank_transfer',
            icon: Icons.account_balance_rounded,
            iconColor: const Color(0xFF2563EB),
            title: 'Transfer Bank (Virtual Account)',
            subtitle: 'Pilih bank: BCA, BNI, BRI, Mandiri, Permata',
          ),
          if (selectedPaymentMethod == 'bank_transfer' &&
              onSelectBank != null) ...[
            const SizedBox(height: 10),
            VaBankSelector(
              selectedBankCode: selectedBankCode,
              disabled: isQrScannedAndPaid || isPreparingQris,
              onSelectBank: onSelectBank!,
            ),
          ],
          if (isGateway) ...[
            const SizedBox(height: 12),
            _buildQrisPanel(context),
          ],
        ],
      ),
    );
  }

  Widget _buildQrisPanel(BuildContext context) {
    final bool isBankTransfer = selectedPaymentMethod == 'bank_transfer';
    final bool hasBankSelected =
        (selectedBankCode ?? '').trim().isNotEmpty;
    final bool hasVa = qrisPayment?.hasVirtualAccount ?? false;
    final bool showSnapButton = qrisPayment != null &&
        qrisPayment!.hasMidtransSnap &&
        !hasVa &&
        !isQrScannedAndPaid;

    final String panelTitle;
    if (isBankTransfer) {
      panelTitle = (qrisPayment?.isSandbox ?? false)
          ? 'Pembayaran Virtual Account (Sandbox)'
          : 'Pembayaran Virtual Account';
    } else if (qrisPayment?.hasMidtransSnap ?? false) {
      panelTitle = (qrisPayment?.isSandbox ?? false)
          ? 'Pembayaran Midtrans (Sandbox)'
          : 'Pembayaran Midtrans';
    } else {
      panelTitle = 'Scan QRIS Pembayaran';
    }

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
            panelTitle,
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
          if (showSnapButton) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('btn_open_midtrans_flexfood'),
                onPressed: () async {
                  final uri = Uri.tryParse(qrisPayment!.snapRedirectUrl);
                  if (uri == null) return;
                  final opened = await launchUrl(
                    uri,
                    mode: LaunchMode.inAppBrowserView,
                  );
                  if (!opened) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                icon: const Icon(Icons.payment_rounded, size: 16),
                label: Text(
                  qrisPayment!.isSandbox
                      ? 'Bayar via Midtrans (Sandbox)'
                      : 'Bayar via Midtrans',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF6B48FC),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
          ],
          if (qrisPayment != null && qrisPayment!.uniqueCode > 0) ...[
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
          else if (isBankTransfer && !hasBankSelected)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Pilih salah satu bank di atas untuk menampilkan nomor Virtual Account.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: const Color(0xFF6B6680),
                ),
              ),
            )
          else if (isBankTransfer && hasVa)
            VaPaymentDetailBox(
              payment: qrisPayment!,
              selectedBankCode: selectedBankCode,
            )
          else if (isBankTransfer)
            const SizedBox.shrink()
          else if (paymentError == null || qrisPayment != null)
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

