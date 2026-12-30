import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'food_item_model.dart';

/// Kartu makanan tunggal — proporsional, padat rapi tanpa ruang kosong:
/// - Dimensi kartu: 133x172 px, corner radius 15px, warna ungu solid #7254F0, drop shadow lembut
/// - Kotak foto makanan (Rectangle 55): 121x112 px, radius 10px, border putih 0.3px,
///   LinearGradient (top-right murni putih ke bottom-left 10% transparan)
/// - Ikon favorit: #17152B (outline untuk reguler, solid saat aktif)
/// - Detail teks di bawah kotak foto (padat, proporsional, dan mengisi ruang secara optimal):
///   * Judul makanan: Roboto Bold 700, fontSize 12.0px, warna putih solid
///   * Keterangan menu: Roboto Regular 400, fontSize 9.5px, warna putih 90% opacity
///   * Harga menu: Roboto Bold 700, fontSize 12.5px, warna kuning emas #FFD700 di kanan bawah
class FoodCardItem extends StatelessWidget {
  final FoodItemModel item;
  final VoidCallback? onFavoriteTap;
  final VoidCallback? onTap;
  final VoidCallback? onImageTap;

  const FoodCardItem({
    super.key,
    required this.item,
    this.onFavoriteTap,
    this.onTap,
    this.onImageTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 133,
        decoration: BoxDecoration(
          color: const Color(0xFF7254F0),
          borderRadius: BorderRadius.circular(15),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF17152B).withValues(alpha: 0.18),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Kotak gambar makanan
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6.0, 6.0, 6.0, 0.0),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onImageTap ?? onTap,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Latar gradasi putih -> ungu di belakang foto
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                Colors.white,
                                Colors.white.withValues(alpha: 0.0),
                              ],
                              stops: const [0.0, 1.0],
                            ),
                          ),
                        ),
                        // Foto menu di belakang bingkai, terpotong rapi mengikuti sudut tumpul
                        Positioned.fill(
                          child: RideOnNetworkImage(
                            imageUrl: item.imageAsset,
                            cacheThumbnail: true,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.fastfood_rounded,
                            fallbackIconSize: 28,
                          ),
                        ),
                        // Bingkai sudut tumpul di depan foto
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.50),
                                  width: 0.8,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 2,
                          right: 2,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onFavoriteTap,
                            child: Padding(
                              padding: const EdgeInsets.all(6.0),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  item.isFavorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 14,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 2. Detail Teks
            Padding(
              padding: const EdgeInsets.fromLTRB(7.0, 2.0, 8.0, 5.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 1.0),
                  // Nama Toko dengan Icon Toko
                  Row(
                    children: [
                      const Icon(
                        Icons.storefront_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          item.storeName.isNotEmpty ? item.storeName : item.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.roboto(
                            fontSize: 9.0,
                            fontWeight: FontWeight.w400,
                            color: Colors.white.withValues(alpha: 0.90),
                            height: 1.15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2.5),
                  // Baris Bawah: Rating di kiri & Harga di kanan
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 12.5,
                            color: Color(0xFFFFD700),
                          ),
                          const SizedBox(width: 2),
                          Text(
                            item.rating,
                            style: GoogleFonts.roboto(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.price,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: GoogleFonts.roboto(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFFFD700),
                            height: 1.10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
