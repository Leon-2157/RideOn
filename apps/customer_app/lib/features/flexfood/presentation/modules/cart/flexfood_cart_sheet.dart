import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../data/flexfood_cart.dart';

String _fmtRp(int amount) {
  final str = amount.abs().toString();
  final formatted = str.replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]}.',
  );
  return amount < 0 ? '-Rp $formatted' : 'Rp $formatted';
}

Future<void> showFlexFoodCartSheet({
  required BuildContext context,
  required FlexFoodCart cart,
  required VoidCallback onChanged,
  required VoidCallback onGoToCheckout,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final grouped = cart.groupedByStore;
          final allItems = cart.items;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0DCEB),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Keranjang Kamu',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEDE8FF),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${cart.storeCount}/${FlexFoodCart.maxStores} Toko',
                                  style: GoogleFonts.roboto(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (allItems.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              cart.clear();
                              onChanged();
                              Navigator.of(sheetCtx).pop();
                            },
                            child: Text(
                              'Kosongkan',
                              style: GoogleFonts.roboto(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFD32F2F),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (allItems.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.shopping_cart_outlined,
                              size: 42,
                              color: Color(0xFFB5A5FE),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Keranjang masih kosong',
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final entry in grouped.entries) ...[
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 8, bottom: 6),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.storefront_rounded,
                                      size: 16,
                                      color: Color(0xFF6B48FC),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        entry.value.first.storeName,
                                        style: GoogleFonts.poppins(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF17152B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              for (final item in entry.value)
                                _CartItemRow(
                                  item: item,
                                  onMinus: () {
                                    final idx = allItems.indexOf(item);
                                    if (idx >= 0) {
                                      cart.updateQtyAt(idx, -1);
                                      onChanged();
                                      setSheetState(() {});
                                      if (cart.isEmpty) {
                                        Navigator.of(sheetCtx).pop();
                                      }
                                    }
                                  },
                                  onPlus: () {
                                    final idx = allItems.indexOf(item);
                                    if (idx >= 0) {
                                      cart.updateQtyAt(idx, 1);
                                      onChanged();
                                      setSheetState(() {});
                                    }
                                  },
                                ),
                              const Divider(height: 16, color: Color(0xFFECE8F6)),
                            ],
                          ],
                        ),
                      ),
                      if (cart.extraStoreCount > 0)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF6F3FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2DCFE)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 16,
                                color: Color(0xFF6B48FC),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Multi-toko (${cart.storeCount} toko): +${_fmtRp(cart.extraStoreFee)} biaya tambah titik jemput.',
                                  style: GoogleFonts.roboto(
                                    fontSize: 11,
                                    color: const Color(0xFF4B3D8F),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Subtotal (${cart.totalQty} item)',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                          Text(
                            _fmtRp(cart.itemsSubtotal),
                            style: GoogleFonts.poppins(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF6B48FC),
                                side: const BorderSide(
                                  color: Color(0xFF6B48FC),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                'Tambah Menu',
                                style: GoogleFonts.roboto(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                onGoToCheckout();
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1B1832),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                'Lanjut Checkout',
                                style: GoogleFonts.roboto(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _CartItemRow extends StatelessWidget {
  final FlexFoodCartItem item;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  const _CartItemRow({
    required this.item,
    required this.onMinus,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF17152B),
                  ),
                ),
                if (item.notes.trim().isNotEmpty)
                  Text(
                    item.notes.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.roboto(
                      fontSize: 10.5,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  _fmtRp(item.lineTotal),
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF5F3FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2DCFE)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: onMinus,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.remove,
                      size: 16,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '${item.qty}',
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
                InkWell(
                  onTap: onPlus,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.add,
                      size: 16,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
