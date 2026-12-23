import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';

class RestaurantLiveInfoCard extends StatelessWidget {
  final PublicStore store;
  final String displayTitle;
  final bool isStoreFavorite;
  final String? distanceLabel;
  final String? activePromoCode;
  final VoidCallback onToggleStoreFavorite;

  const RestaurantLiveInfoCard({
    super.key,
    required this.store,
    required this.displayTitle,
    required this.isStoreFavorite,
    required this.distanceLabel,
    required this.activePromoCode,
    required this.onToggleStoreFavorite,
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: RideOnNetworkImage(
                  imageUrl: store.logoUrl,
                  width: 42,
                  height: 42,
                  fallbackIcon: Icons.storefront_outlined,
                  fallbackIconSize: 20,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    if (store.category.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        store.category,
                        style: GoogleFonts.roboto(
                          fontSize: 11.5,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const Key('btn_favorite_store'),
                behavior: HitTestBehavior.opaque,
                onTap: onToggleStoreFavorite,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isStoreFavorite
                        ? const Color(0xFFEDE8FF)
                        : const Color(0xFFF7F5FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isStoreFavorite
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFFE2DCFE),
                    ),
                  ),
                  child: Icon(
                    isStoreFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isStoreFavorite
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFF6B6680),
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 16,
                    color: Color(0xFFFFB300),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    store.ratingLabel,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ],
              ),
              if (distanceLabel != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.near_me_rounded,
                      size: 13,
                      color: Color(0xFF6B48FC),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      distanceLabel!,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: store.isOpen
                      ? const Color(0xFFD4F7DF)
                      : const Color(0xFFFFE4E6),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: store.isOpen
                        ? const Color(0xFF28A745)
                        : const Color(0xFFE11D48),
                  ),
                ),
                child: Text(
                  store.statusLabel,
                  style: GoogleFonts.roboto(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: store.isOpen
                        ? const Color(0xFF1E7E34)
                        : const Color(0xFFBE123C),
                  ),
                ),
              ),
            ],
          ),
          if (store.address.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              store.address,
              style: GoogleFonts.roboto(
                fontSize: 11,
                color: const Color(0xFF6B6680),
              ),
            ),
          ],
          if (store.isOpen &&
              store.menus.any((m) => m.storeId == store.id && m.canOrder) &&
              (activePromoCode ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFEDE8FF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_offer_rounded,
                    size: 14,
                    color: Color(0xFF6B48FC),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Periksa kode promo $activePromoCode di Checkout.',
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF6B48FC),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class RestaurantLiveMenuItemCard extends StatelessWidget {
  final PublicMenuItem menu;
  final String formattedPrice;
  final VoidCallback onAddTap;
  final bool storeOpen;

  const RestaurantLiveMenuItemCard({
    super.key,
    required this.menu,
    required this.formattedPrice,
    required this.onAddTap,
    this.storeOpen = true,
  });

  @override
  Widget build(BuildContext context) {
    final closed = !storeOpen || !menu.storeIsOpen;
    final available = storeOpen && menu.canOrder;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: available ? Colors.white : const Color(0xFFF1F0F6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: available
              ? const Color(0xFF6B48FC).withValues(alpha: 0.45)
              : const Color(0xFFD6D3E3),
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: RideOnNetworkImage(
              imageUrl: menu.cardImageUrl,
              width: 68,
              height: 68,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  menu.name,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 2),
                if (!available)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD4D4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      !menu.availabilityKnown
                          ? 'STATUS BELUM TERSEDIA'
                          : closed
                          ? 'RESTORAN TUTUP'
                          : !menu.isAvailable
                          ? 'MENU NONAKTIF'
                          : menu.stock <= 0
                          ? 'STOK HABIS'
                          : 'TIDAK TERSEDIA',
                      style: GoogleFonts.roboto(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFD61F1F),
                      ),
                    ),
                  )
                else if (menu.description.isNotEmpty)
                  Text(
                    menu.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  formattedPrice,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (available)
            GestureDetector(
              onTap: onAddTap,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF6B48FC)),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  '+Tambah',
                  style: GoogleFonts.roboto(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF817E91),
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                closed ? 'Tutup' : 'Habis',
                style: GoogleFonts.roboto(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
