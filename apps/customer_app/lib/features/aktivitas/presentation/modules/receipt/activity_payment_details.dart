import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Items list and payment breakdown in Activity Summary
class ActivityPaymentDetails extends StatelessWidget {
  final String paymentMethod;
  final CustomerOrder? order;
  final VoidCallback? onReorder;

  const ActivityPaymentDetails({
    super.key,
    required this.paymentMethod,
    this.order,
    this.onReorder,
  });

  static String _formatAmount(int amount) {
    final negative = amount < 0;
    final digits = amount.abs().toString();
    final formatted = digits.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return negative ? '-Rp $formatted' : 'Rp $formatted';
  }

  Widget _buildReceiptRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.roboto(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
              color: const Color(0xFF17152B),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: GoogleFonts.roboto(
            fontSize: 12,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
            color: valueColor ?? const Color(0xFF17152B),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    if (o == null && CustomerApiService.enableLocalFallback) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Pembelian',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          _buildReceiptRow('NASI GORENG + TELUR MATA SAPI', '1'),
          const SizedBox(height: 6),
          _buildReceiptRow('ES TEH HIJAU', '1'),
          const SizedBox(height: 6),
          Text(
            'Tanpa alat makan',
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              color: AppColors.textMuted,
            ),
          ),
          const Divider(height: 32, color: Color(0xFFE2E8F0)),
          Text(
            'Detail pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          _buildReceiptRow('Harga', '25.000'),
          const SizedBox(height: 6),
          _buildReceiptRow('Biaya Penanganan & Pengiriman', '3.000'),
          const SizedBox(height: 6),
          _buildReceiptRow('Biaya lainnya', '1.500'),
          const Divider(height: 20, color: Color(0xFFE2E8F0)),
          _buildReceiptRow('Total', '29.500', isBold: true),
          const Divider(height: 20, color: Color(0xFFE2E8F0)),
          _buildReceiptRow(paymentMethod, '29.500'),
          const SizedBox(height: 24),
        ],
      );
    }

    if (o == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Detail pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          _buildReceiptRow('Metode Pembayaran', paymentMethod),
          const SizedBox(height: 24),
        ],
      );
    }

    final int talanganAmount = o.talanganActualAmount > 0
        ? o.talanganActualAmount
        : o.talanganEstAmount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (o.items.isNotEmpty) ...[
          Text(
            'Pembelian',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          for (final item in o.items) ...[
            _buildReceiptRow(
              '${item.qty}x ${item.itemName}',
              _formatAmount(item.subtotal > 0
                  ? item.subtotal
                  : item.unitPrice * item.qty),
            ),
            if (item.notes.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: Text(
                  item.notes.trim(),
                  style: GoogleFonts.roboto(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
              )
            else
              const SizedBox(height: 6),
          ],
          if (o.notes.trim().isNotEmpty)
            Text(
              'Catatan: ${o.notes.trim()}',
              style: GoogleFonts.roboto(
                fontSize: 11.5,
                color: AppColors.textMuted,
              ),
            ),
          const Divider(height: 32, color: Color(0xFFE2E8F0)),
        ],
        Text(
          'Detail pembayaran',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF17152B),
          ),
        ),
        const SizedBox(height: 10),
        if (o.itemsSubtotal > 0) ...[
          _buildReceiptRow('Subtotal Pesanan', _formatAmount(o.itemsSubtotal)),
          const SizedBox(height: 6),
        ],
        if (talanganAmount > 0) ...[
          _buildReceiptRow(
            o.talanganActualAmount > 0
                ? 'Talangan Riil Belanja'
                : 'Estimasi Talangan',
            _formatAmount(talanganAmount),
          ),
          const SizedBox(height: 6),
        ],
        _buildReceiptRow(
          'Ongkos Kirim / Tarif Layanan',
          _formatAmount(o.deliveryFee),
        ),
        if (o.appServiceFee > 0) ...[
          const SizedBox(height: 6),
          _buildReceiptRow('Biaya Aplikasi', _formatAmount(o.appServiceFee)),
        ],
        if (o.parkingFee > 0) ...[
          const SizedBox(height: 6),
          _buildReceiptRow('Biaya Parkir', _formatAmount(o.parkingFee)),
        ],
        if (o.discountAmount > 0) ...[
          const SizedBox(height: 6),
          _buildReceiptRow(
            o.promoCode.isNotEmpty
                ? 'Diskon Promo (${o.promoCode})'
                : 'Diskon Promo',
            _formatAmount(-o.discountAmount),
            valueColor: const Color(0xFF16A34A),
          ),
        ],
        const Divider(height: 20, color: Color(0xFFE2E8F0)),
        _buildReceiptRow(
          'Total',
          _formatAmount(o.totalCustomerPay),
          isBold: true,
        ),
        const Divider(height: 20, color: Color(0xFFE2E8F0)),
        _buildReceiptRow(paymentMethod, _formatAmount(o.totalCustomerPay)),
        const SizedBox(height: 24),
      ],
    );
  }
}
