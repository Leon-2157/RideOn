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
  final bool showBreakdown;

  const ActivityPaymentDetails({
    super.key,
    required this.paymentMethod,
    this.order,
    this.onReorder,
    this.showBreakdown = true,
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
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: GoogleFonts.roboto(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: valueColor ?? const Color(0xFF17152B),
            ),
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
          const Text('Rincian pembayaran belum tersedia.'),
          const SizedBox(height: 24),
        ],
      );
    }

    final evidence = o.paymentEvidence;
    final settlement = o.paymentOutcome == 'ZERO_DUE'
        ? 'Tidak diperlukan (tagihan nol)'
        : switch (o.paymentStatus) {
            'PAID' =>
              evidence?.simulated == true
                  ? 'Lunas (simulasi QA)'
                  : 'Tercatat lunas',
            'UNPAID' => 'Belum lunas',
            'PENDING' => 'Menunggu konfirmasi',
            'RECEIVED' => 'Diterima, menunggu konfirmasi pelunasan',
            'REVIEW' => 'Sedang ditinjau',
            'REFUNDED' => 'Pembayaran pernah tercatat; lihat status refund',
            _ => 'Belum diketahui',
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBreakdown && o.items.isNotEmpty) ...[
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
              '${item.qty}${item.unit.isEmpty ? "x" : " ${item.unit}"} ${item.itemName}',
              _formatAmount(item.effectiveSubtotal),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text(
                [
                  '${_formatAmount(item.unitPrice)} / ${item.unit.isEmpty ? 'item' : item.unit}',
                  if (item.variant.isNotEmpty) 'Varian: ${item.variant}',
                  if (item.addons.isNotEmpty)
                    'Tambahan: ${item.addons.join(', ')}',
                  if (item.notes.trim().isNotEmpty)
                    'Catatan: ${item.notes.trim()}',
                ].join(' • '),
                style: GoogleFonts.roboto(
                  fontSize: 11,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
          const Divider(height: 32, color: Color(0xFFE2E8F0)),
        ],
        if (o.notes.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Catatan pesanan: ${o.notes.trim()}'),
          ),
        Text(
          'Detail pembayaran',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF17152B),
          ),
        ),
        const SizedBox(height: 10),
        if (showBreakdown) ...[
          if (o.serviceType == 'FLEX_FOOD' || o.itemsSubtotal > 0)
            _buildReceiptRow(
              'Subtotal Pesanan',
              _formatAmount(o.itemsSubtotal),
            ),
          _buildReceiptRow(
            'Ongkos Kirim / Tarif Layanan',
            _formatAmount(o.deliveryFee),
          ),
          if (o.appServiceFee > 0)
            _buildReceiptRow('Biaya Aplikasi', _formatAmount(o.appServiceFee)),
          if (o.parkingFee > 0)
            _buildReceiptRow('Biaya Parkir', _formatAmount(o.parkingFee)),
          if (o.discountAmount > 0)
            _buildReceiptRow(
              o.promoCode.isNotEmpty
                  ? 'Diskon Promo (${o.promoCode})'
                  : 'Diskon Promo',
              _formatAmount(-o.discountAmount),
              valueColor: const Color(0xFF16A34A),
            ),
          const Divider(height: 20, color: Color(0xFFE2E8F0)),
        ],
        _buildReceiptRow(
          'Total tagihan',
          o.hasCustomerTotal
              ? _formatAmount(o.totalCustomerPay)
              : 'Belum tersedia',
          isBold: true,
        ),
        if (evidence != null) ...[
          _buildReceiptRow(
            evidence.simulated
                ? 'Dana tercatat (simulasi QA)'
                : 'Dana diterima',
            _formatAmount(evidence.amount),
          ),
          if (evidence.uniqueCode case final code? when code > 0)
            _buildReceiptRow('Angka unik QRIS', _formatAmount(code)),
        ],
        const Divider(height: 20, color: Color(0xFFE2E8F0)),
        _buildReceiptRow(
          'Status pesanan',
          o.status.isEmpty ? 'Belum diketahui' : o.status,
        ),
        _buildReceiptRow('Metode pembayaran', switch (o.paymentMethod) {
          'CASH' => 'Tunai',
          'QRIS' => 'QRIS',
          _ => 'Belum tersedia',
        }),
        _buildReceiptRow('Status pelunasan', settlement),
        _buildReceiptRow('Status refund', o.refundStatus),
        const SizedBox(height: 24),
      ],
    );
  }
}
