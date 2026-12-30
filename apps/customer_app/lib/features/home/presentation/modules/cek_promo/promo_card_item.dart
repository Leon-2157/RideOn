import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'promo_item_model.dart';

/// Kartu banner promo individual dengan aspect ratio presisi Figma.
class PromoCardItem extends StatelessWidget {
  final PromoItemModel item;
  final VoidCallback? onTap;

  const PromoCardItem({
    super.key,
    required this.item,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 2.3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RideOnNetworkImage(
                imageUrl: item.imageAsset,
                fit: BoxFit.cover,
                fallbackIcon: Icons.local_offer_rounded,
                fallbackIconSize: 32,
              ),
              if (item.title != null && item.title!.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 26, 10, 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          const Color(0xFF17152B).withValues(alpha: 0.82),
                          const Color(0xFF17152B).withValues(alpha: 0.96),
                        ],
                        stops: const [0.0, 0.42, 1.0],
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (item.voucherCode != null &&
                            item.voucherCode!.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6B48FC),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.voucherCode!,
                              style: GoogleFonts.roboto(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
