import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/adaptive_scroll_text.dart';
import '../../../data/flexfood_cart.dart';

String _formatRupiah(int amount) {
  final str = amount.abs().toString();
  final formatted = str.replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]}.',
  );
  return amount < 0 ? '-Rp $formatted' : 'Rp $formatted';
}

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
                Text(
                  'Diantar ke: $deliveryLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  deliveryAddress,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.roboto(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF4A4660),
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
  final int cartQuantity;
  final String foodTitle;
  final int subtotalPrice;
  final String customizationSummary;
  final int spicyLevel;
  final bool extraEgg;
  final String kitchenNotes;
  final List<FlexFoodCartItem> cartItems;
  final VoidCallback onAddMoreItems;
  final VoidCallback? onAddFromOtherStore;

  const CheckoutOrderSummaryCard({
    super.key,
    required this.restaurantName,
    required this.cartQuantity,
    required this.foodTitle,
    required this.subtotalPrice,
    required this.customizationSummary,
    required this.spicyLevel,
    required this.extraEgg,
    required this.kitchenNotes,
    this.cartItems = const [],
    required this.onAddMoreItems,
    this.onAddFromOtherStore,
  });

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<FlexFoodCartItem>>{};
    for (final item in cartItems) {
      final key = item.storeId.trim().isNotEmpty
          ? item.storeId.trim()
          : item.storeName.trim();
      grouped.putIfAbsent(key, () => []).add(item);
    }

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
          if (grouped.isNotEmpty) ...[
            for (int gIdx = 0; gIdx < grouped.length; gIdx++) ...[
              if (gIdx > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Divider(height: 1, color: Color(0xFFECE8F6)),
                ),
              Builder(builder: (context) {
                final entry = grouped.entries.elementAt(gIdx);
                final storeName = entry.value.first.storeName.isNotEmpty
                    ? entry.value.first.storeName
                    : restaurantName;
                return Column(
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
                            storeName,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final item in entry.value) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${item.qty}x ${item.title}',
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
                            _formatRupiah(item.lineTotal),
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ],
                      ),
                      if (item.notes.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: Text(
                            item.notes.trim(),
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 4),
                    ],
                  ],
                );
              }),
            ],
          ] else ...[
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
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${cartQuantity}x $foodTitle',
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
                  _formatRupiah(subtotalPrice),
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            if (customizationSummary.trim().isNotEmpty)
              Text(
                customizationSummary.trim(),
                style: GoogleFonts.roboto(
                  fontSize: 10.5,
                  color: const Color(0xFF6B6680),
                ),
              )
            else if (CustomerApiService.enableLocalFallback)
              Text(
                'Level $spicyLevel ${extraEgg ? 'Ekstra Telur, ' : ''}Catatan: $kitchenNotes',
                style: GoogleFonts.roboto(
                  fontSize: 10.5,
                  color: const Color(0xFF6B6680),
                ),
              )
            else if (kitchenNotes.trim().isNotEmpty)
              Text(
                'Catatan: ${kitchenNotes.trim()}',
                style: GoogleFonts.roboto(
                  fontSize: 10.5,
                  color: const Color(0xFF6B6680),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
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
                      const SizedBox(width: 5),
                      Text(
                        'Tambah menu lagi',
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B48FC),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (onAddFromOtherStore != null && grouped.length < 3)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onAddFromOtherStore,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.store_mall_directory_outlined,
                          size: 15,
                          color: Color(0xFF1B1832),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Tambah toko lain (+Rp 2.000)',
                          style: GoogleFonts.roboto(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1B1832),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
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
  final int extraStoreCount;
  final int extraStoreFee;
  final int serviceFee;
  final int discountAmount;
  final Map<String, int> storeDiscounts;
  final String promoCode;
  final int totalPrice;

  const CheckoutPriceBreakdownCard({
    super.key,
    required this.subtotalPrice,
    required this.distanceKm,
    required this.deliveryFee,
    this.extraStoreCount = 0,
    this.extraStoreFee = 0,
    required this.serviceFee,
    required this.discountAmount,
    this.storeDiscounts = const {},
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
          _buildPriceRow('Harga Makanan', _formatRupiah(subtotalPrice)),
          const SizedBox(height: 6),
          _buildPriceRow(
            distanceKm > 0
                ? 'Ongkos Kirim Driver (${distanceKm.toStringAsFixed(1)} km)'
                : 'Ongkos Kirim Driver',
            _formatRupiah(deliveryFee),
          ),
          if (extraStoreCount > 0 && extraStoreFee > 0) ...[
            const SizedBox(height: 6),
            _buildPriceRow(
              'Tambah Toko ($extraStoreCount× Rp 2.000)',
              _formatRupiah(extraStoreFee),
            ),
          ],
          const SizedBox(height: 6),
          _buildPriceRow('Biaya Layanan Aplikasi', _formatRupiah(serviceFee)),
          for (final entry in storeDiscounts.entries) ...[
            const SizedBox(height: 6),
            _buildPriceRow('Voucher Toko', '-${_formatRupiah(entry.value)}'),
          ],
          if (discountAmount > 0) ...[
            const SizedBox(height: 6),
            _buildPriceRow(
              promoCode.isNotEmpty
                  ? 'Diskon Promo ($promoCode)'
                  : 'Diskon Promo',
              '-${_formatRupiah(discountAmount)}',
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
                _formatRupiah(totalPrice),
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
