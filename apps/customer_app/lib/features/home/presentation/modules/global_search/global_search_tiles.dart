import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_item_model.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_item_model.dart';
import 'package:rideon/features/home/presentation/modules/services_header/service_item_model.dart';

class GlobalSearchTiles {
  static Widget buildSectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF6B48FC)),
        const SizedBox(width: 6),
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF17152B),
          ),
        ),
      ],
    );
  }

  static Widget buildDestinationHeader({required bool isLoadingOsm}) {
    return Row(
      children: [
        const Icon(
          Icons.location_on_rounded,
          size: 16,
          color: Color(0xFF16A34A),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Tujuan & Lokasi (OpenStreetMap)',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
        ),
        if (isLoadingOsm)
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
            ),
          ),
      ],
    );
  }

  static Widget buildServiceTile(
    ServiceItemModel service, {
    required VoidCallback onTap,
  }) {
    String subtitle;
    switch (service.routeKey) {
      case 'flexride':
        subtitle = 'Antar jemput motor & mobil cepat';
        break;
      case 'flexfood':
        subtitle = 'Pesan antar makanan & minuman favorit';
        break;
      default:
        subtitle = 'Titip belanja & kirim barang kilat';
        break;
    }

    return _buildCardTile(
      leading: Container(
        width: 42,
        height: 42,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: const Color(0xFFEDE8FF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Image.asset(
          service.iconAsset,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              const Icon(Icons.apps_rounded, color: Color(0xFF6B48FC)),
        ),
      ),
      title: service.title,
      subtitle: subtitle,
      badge: 'Layanan',
      onTap: onTap,
    );
  }

  static Widget buildFoodTile(
    Map<String, dynamic> food, {
    required VoidCallback onTap,
  }) {
    return _buildCardTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: RideOnNetworkImage(
          imageUrl: (food['image'] ?? '').toString(),
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          fallbackIcon: Icons.fastfood_rounded,
          fallbackIconSize: 20,
        ),
      ),
      title: (food['title'] ?? '').toString(),
      subtitle: '${food['resto'] ?? ''} • ${food['price'] ?? ''}',
      badge: food['unavailable'] == true ? 'Tidak tersedia' : 'FlexFood',
      onTap: onTap,
    );
  }

  static Widget buildRestaurantTile(
    Map<String, dynamic> resto, {
    required VoidCallback onTap,
  }) {
    final dist = (resto['distance'] ?? '').toString();
    final cat = (resto['category'] ?? '').toString();
    final sub = dist.isNotEmpty ? '$cat • $dist' : cat;
    return _buildCardTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: RideOnNetworkImage(
          imageUrl: (resto['image'] ?? '').toString(),
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          fallbackIcon: Icons.storefront_rounded,
          fallbackIconSize: 20,
        ),
      ),
      title: (resto['name'] ?? '').toString(),
      subtitle: sub,
      badge: 'Restoran',
      onTap: onTap,
    );
  }

  static Widget buildSavedAddressTile(
    Map<String, dynamic> addr, {
    required VoidCallback onTap,
  }) {
    final label = addr['label'] as String? ?? 'Alamat Tersimpan';
    final address = addr['address'] as String? ?? '';
    return _buildCardTile(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFFF3EFFF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(
          Icons.home_rounded,
          color: Color(0xFF6B48FC),
          size: 22,
        ),
      ),
      title: label,
      subtitle: address,
      badge: 'Tersimpan',
      onTap: onTap,
    );
  }

  static Widget buildWisataTile(
    WisataItemModel wisata, {
    required VoidCallback onTap,
  }) {
    return _buildCardTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: RideOnNetworkImage(
          imageUrl: wisata.imageAsset,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          fallbackIcon: Icons.landscape_rounded,
          fallbackIconSize: 20,
        ),
      ),
      title: wisata.title,
      subtitle: wisata.description,
      badge: 'Wisata',
      onTap: onTap,
    );
  }

  static Widget buildOsmTile(
    OsmPlaceResult place, {
    required VoidCallback onTap,
  }) {
    final dist = place.formattedDistance;
    final sub = place.subtitle.isNotEmpty
        ? (dist != null ? '${place.subtitle} • $dist' : place.subtitle)
        : (dist ?? 'OpenStreetMap');
    return _buildCardTile(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFFE8F9EE),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(
          Icons.location_on_rounded,
          color: Color(0xFF16A34A),
          size: 22,
        ),
      ),
      title: place.title,
      subtitle: sub,
      badge: 'Peta OSM',
      badgeColor: const Color(0xFF16A34A),
      badgeBg: const Color(0xFFE8F9EE),
      onTap: onTap,
    );
  }

  static Widget buildPromoTile(
    PromoItemModel promo, {
    required VoidCallback onTap,
  }) {
    return _buildCardTile(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3E0),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(
          Icons.confirmation_number_rounded,
          color: Color(0xFFEF6C00),
          size: 22,
        ),
      ),
      title: promo.title ?? 'Promo RideOn',
      subtitle: 'Kode: ${promo.voucherCode ?? '-'}',
      badge: 'Promo',
      badgeColor: const Color(0xFFEF6C00),
      badgeBg: const Color(0xFFFFF3E0),
      onTap: onTap,
    );
  }

  static Widget _buildCardTile({
    required Widget leading,
    required String title,
    required String subtitle,
    required String badge,
    required VoidCallback onTap,
    Color badgeColor = const Color(0xFF6B48FC),
    Color badgeBg = const Color(0xFFEDE8FF),
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEBE7FC)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.poppins(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.roboto(
                          fontSize: 11,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFFC6BCFF),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
