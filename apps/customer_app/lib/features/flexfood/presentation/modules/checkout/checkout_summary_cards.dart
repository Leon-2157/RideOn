import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/adaptive_scroll_text.dart';

class CheckoutAddressCard extends StatelessWidget {
  final String deliveryLabel;
  final String deliveryAddress;
  final String deliveryNotes;
  final VoidCallback onChangeAddressTap;

  const CheckoutAddressCard({
    super.key,
    required this.deliveryLabel,
    required this.deliveryAddress,
    required this.deliveryNotes,
    required this.onChangeAddressTap,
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
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFEDE8FF),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.location_on_rounded,
              size: 20,
              color: Color(0xFF6B48FC),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdaptiveScrollText(
                  'Diantar ke: $deliveryLabel ($deliveryAddress)',
                  maxVisibleLines: 2,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 2),
                AdaptiveScrollText(
                  'Catatan: $deliveryNotes',
                  maxVisibleLines: 2,
                  style: GoogleFonts.roboto(
                    fontSize: 10.5,
                    color: const Color(0xFF6B6680),
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onChangeAddressTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'Ubah',
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF6B48FC),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CheckoutOrderSummaryCard extends StatelessWidget {
  final String restaurantName;
  final List<CustomerOrderItem> items;
  final String Function(String id) variantTitle;
  final void Function(int index, int qty)? onQuantity;
  final VoidCallback? onAddMoreItems;

  const CheckoutOrderSummaryCard({
    super.key,
    required this.restaurantName,
    required this.items,
    required this.variantTitle,
    this.onQuantity,
    required this.onAddMoreItems,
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
          Row(
            children: [
              const Icon(
                Icons.storefront_rounded,
                size: 16,
                color: Color(0xFF6B48FC),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  restaurantName,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
            ],
          ),
          for (final (index, item) in items.indexed) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${item.qty}x ${item.itemName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Rp ${item.effectiveSubtotal}',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            if (item.variant.isNotEmpty)
              Text('${variantTitle(item.menuId)}: ${item.variant}'),
            if (item.addons.isNotEmpty)
              Text('Tambahan: ${item.addons.join(', ')}'),
            if (item.notes.isNotEmpty) Text('Catatan dapur: ${item.notes}'),
            if (onQuantity != null)
              Row(
                children: [
                  IconButton(
                    tooltip: 'Kurangi ${item.itemName}',
                    onPressed: item.qty > 1
                        ? () => onQuantity!(index, item.qty - 1)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text('${item.qty}'),
                  IconButton(
                    tooltip: 'Tambah ${item.itemName}',
                    onPressed: () => onQuantity!(index, item.qty + 1),
                    icon: const Icon(Icons.add),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Hapus ${item.itemName}',
                    onPressed: () => onQuantity!(index, 0),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
          ],
          const SizedBox(height: 12),
          if (onAddMoreItems != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAddMoreItems,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_circle_outline_rounded,
                      size: 15,
                      color: Color(0xFF6B48FC),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Tambah menu lain dari restoran ini',
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B48FC),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CheckoutPriceBreakdownCard extends StatelessWidget {
  final int subtotalPrice;
  final double distanceKm;
  final int deliveryFee;
  final int serviceFee;
  final int discountAmount;
  final String promoCode;
  final int totalPrice;

  const CheckoutPriceBreakdownCard({
    super.key,
    required this.subtotalPrice,
    required this.distanceKm,
    required this.deliveryFee,
    required this.serviceFee,
    required this.discountAmount,
    required this.promoCode,
    required this.totalPrice,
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
            'Rincian Pembayaran',
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 10),
          _buildPriceRow('Harga Makanan', 'Rp $subtotalPrice'),
          const SizedBox(height: 6),
          _buildPriceRow(
            distanceKm > 0
                ? 'Ongkos Kirim Driver (${distanceKm.toStringAsFixed(1)} km)'
                : 'Ongkos Kirim Driver',
            'Rp $deliveryFee',
          ),
          const SizedBox(height: 6),
          _buildPriceRow('Biaya Layanan Aplikasi', 'Rp $serviceFee'),
          if (discountAmount > 0) ...[
            const SizedBox(height: 6),
            _buildPriceRow(
              promoCode.isNotEmpty
                  ? 'Diskon Promo ($promoCode)'
                  : 'Diskon Promo',
              '-Rp $discountAmount',
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFE2DCFE)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Pembayaran',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
              Text(
                'Rp $totalPrice',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF6B48FC),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Sudah termasuk PPN resto & jaminan higienis',
            style: GoogleFonts.roboto(
              fontSize: 10,
              color: const Color(0xFF6B6680),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceRow(String label, String amount) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              color: const Color(0xFF17152B),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF17152B),
          ),
        ),
      ],
    );
  }
}
