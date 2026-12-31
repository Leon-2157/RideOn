import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/bank_va_widgets.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';
import 'package:url_launcher/url_launcher.dart';

class ShoppingPaymentMethodSection extends StatelessWidget {
  final String? selectedPaymentMethod;
  final String? selectedBankCode;
  final bool isQrScannedAndPaid;
  final bool isCheckingQris;
  final String? driverName;
  final QrisPaymentResult? qrisPayment;
  final String? qrisError;
  final int actualGrandTotal;
  final VoidCallback onSelectTunai;
  final VoidCallback onSelectQris;
  final VoidCallback? onSelectBankTransfer;
  final ValueChanged<String>? onSelectBank;
  final VoidCallback? onSelectDompet;
  final VoidCallback onCheckLiveQris;
  final VoidCallback onCancelQrisToTunai;

  const ShoppingPaymentMethodSection({
    super.key,
    required this.selectedPaymentMethod,
    this.selectedBankCode,
    required this.isQrScannedAndPaid,
    required this.isCheckingQris,
    required this.driverName,
    required this.qrisPayment,
    required this.qrisError,
    required this.actualGrandTotal,
    required this.onSelectTunai,
    required this.onSelectQris,
    this.onSelectBankTransfer,
    this.onSelectBank,
    this.onSelectDompet,
    required this.onCheckLiveQris,
    required this.onCancelQrisToTunai,
  });

  String _formatRupiah(int amount) {
    return amount.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
        );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2DCFE)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pilih Metode Pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isQrScannedAndPaid ? null : onSelectTunai,
            child: Opacity(
              opacity: isQrScannedAndPaid ? 0.45 : 1.0,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: selectedPaymentMethod == 'tunai'
                      ? const Color(0xFFF2EFFF)
                      : const Color(0xFFF9F8FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selectedPaymentMethod == 'tunai'
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFFE9E4FF),
                    width: selectedPaymentMethod == 'tunai' ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.money_rounded,
                        size: 20,
                        color: Color(0xFF22C55E),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tunai / Cash Langsung',
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            'Bayar langsung ke tangan driver di tempat',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selectedPaymentMethod == 'tunai'
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selectedPaymentMethod == 'tunai'
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFFC6BCFF),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onSelectDompet != null) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isQrScannedAndPaid ? null : onSelectDompet,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: selectedPaymentMethod == 'dompet'
                      ? const Color(0xFFF2EFFF)
                      : const Color(0xFFF9F8FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selectedPaymentMethod == 'dompet'
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFFE9E4FF),
                    width: selectedPaymentMethod == 'dompet' ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_rounded,
                        size: 20,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Dompet RideOn',
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            'Bayar langsung dari saldo Dompet RideOn',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selectedPaymentMethod == 'dompet'
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selectedPaymentMethod == 'dompet'
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFFC6BCFF),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onSelectQris,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: selectedPaymentMethod == 'qris'
                    ? const Color(0xFFF2EFFF)
                    : const Color(0xFFF9F8FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selectedPaymentMethod == 'qris'
                      ? const Color(0xFF6B48FC)
                      : const Color(0xFFE9E4FF),
                  width: selectedPaymentMethod == 'qris' ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.qr_code_2_rounded,
                      size: 20,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'QRIS (Midtrans)',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        Text(
                          'Scan QRIS semua e-wallet & m-banking',
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    selectedPaymentMethod == 'qris'
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: selectedPaymentMethod == 'qris'
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFFC6BCFF),
                  ),
                ],
              ),
            ),
          ),
          if (onSelectBankTransfer != null) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelectBankTransfer,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: selectedPaymentMethod == 'bank_transfer'
                      ? const Color(0xFFF2EFFF)
                      : const Color(0xFFF9F8FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selectedPaymentMethod == 'bank_transfer'
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFFE9E4FF),
                    width: selectedPaymentMethod == 'bank_transfer' ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.account_balance_rounded,
                        size: 20,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Transfer Bank (Virtual Account)',
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            'Pilih bank: BCA, BNI, BRI, Mandiri, Permata',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selectedPaymentMethod == 'bank_transfer'
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selectedPaymentMethod == 'bank_transfer'
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFFC6BCFF),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (selectedPaymentMethod == 'bank_transfer' &&
              onSelectBank != null) ...[
            const SizedBox(height: 12),
            VaBankSelector(
              selectedBankCode: selectedBankCode,
              disabled: isQrScannedAndPaid,
              onSelectBank: onSelectBank!,
            ),
          ],
          if (selectedPaymentMethod == 'qris' ||
              selectedPaymentMethod == 'bank_transfer') ...[
            const SizedBox(height: 16),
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F8FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2DCFE)),
      ),
      child: Column(
        children: [
          Text(
            isBankTransfer
                ? 'Pembayaran Virtual Account FlexSend'
                : ((driverName ?? '').isNotEmpty
                    ? 'Scan QRIS Pembayaran ($driverName)'
                    : 'Scan QRIS Pembayaran FlexSend'),
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Nominal: Rp ${_formatRupiah(qrisPayment?.payableAmount ?? actualGrandTotal)}',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF6B48FC),
            ),
          ),
          if (showSnapButton) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('btn_open_midtrans_flexsend'),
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
            Text(
              'Base: Rp ${_formatRupiah(qrisPayment!.baseAmount)} + Kode Unik: ${qrisPayment!.uniqueCode}',
              style: GoogleFonts.roboto(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF4B4763),
              ),
            ),
          ],
          if (qrisError != null)
            Text(
              qrisError!,
              textAlign: TextAlign.center,
              style: GoogleFonts.roboto(
                fontSize: 10,
                color: const Color(0xFFDC2626),
              ),
            ),
          const SizedBox(height: 12),
          if (isQrScannedAndPaid)
            Container(
              width: 165,
              height: 155,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF22C55E), width: 2),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF22C55E),
                    size: 48,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Saldo Masuk & Lunas',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF22C55E),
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
          else if (qrisError == null || qrisPayment != null)
            QrisMatrixImage(
              qrPngBase64: qrisPayment?.qrPngBase64 ?? '',
              qrSvg: qrisPayment?.qrSvg ?? '',
              size: 180,
            ),
          const SizedBox(height: 12),
          if (!isQrScannedAndPaid)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Menunggu sistem mendeteksi pembayaran...',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                ),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFD4F7DF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: Color(0xFF1E7E34),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Saldo Berhasil Masuk ke Sistem',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1E7E34),
                    ),
                  ),
                ],
              ),
            ),
          if (!isQrScannedAndPaid) ...[
            const SizedBox(height: 8),
            if (qrisPayment != null) ...[
              OutlinedButton.icon(
                key: const ValueKey('btn_check_flexsend_qris'),
                onPressed: isCheckingQris ? null : onCheckLiveQris,
                icon: const Icon(Icons.refresh_rounded, size: 14),
                label: const Text(
                  'Cek Status QRIS',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              const SizedBox(height: 6),
            ],
            GestureDetector(
              onTap: onCancelQrisToTunai,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2DCFE)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Color(0xFF6B6680),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Batal / Ganti ke Tunai',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B6680),
                        ),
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

