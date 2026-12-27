import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/home/presentation/pages/promo_detail_screen.dart';
import 'promo_card_item.dart';
import 'promo_item_model.dart';
import 'promo_logic.dart';

export 'promo_card_item.dart';
export 'promo_item_model.dart';
export 'promo_logic.dart';

/// Section "Cek promo sekarang" — header ikon diskon + carousel banner horizontal.
class CekPromoSection extends StatefulWidget {
  final List<PromoItemModel>? items;
  final Function(PromoItemModel promo)? onPromoTap;

  const CekPromoSection({
    super.key,
    this.items,
    this.onPromoTap,
  });

  @override
  State<CekPromoSection> createState() => _CekPromoSectionState();
}

class _CekPromoSectionState extends State<CekPromoSection> {
  late List<PromoItemModel> _items;
  bool _isLoading = false;

  static List<PromoItemModel> _mapPromotions(List<PromotionItem> promos) {
    final activePromos = promos.where((p) => p.isActive).toList();
    const bannerCycle = [
      AppAssets.promo1,
      AppAssets.promo2,
      AppAssets.promo3,
    ];
    return List.generate(activePromos.length, (i) {
      return PromoItemModel.fromPromotion(
        activePromos[i],
        fallbackBanner: bannerCycle[i % bannerCycle.length],
      );
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.items != null) {
      _items = List<PromoItemModel>.from(widget.items!);
    } else if (CustomerApiService.enableLocalFallback) {
      _items = List<PromoItemModel>.from(PromoLogic.defaultPromos);
    } else {
      final cached = CustomerApiService().cachedPromotions;
      if (cached != null) {
        _items = _mapPromotions(cached);
        _isLoading = false;
      } else {
        _items = [];
        _isLoading = true;
      }
      _loadLivePromotions();
    }
  }

  Future<void> _loadLivePromotions() async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    try {
      final promos = await CustomerApiService().getPromotions();
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = _mapPromotions(promos);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayItems = widget.items ?? _items;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              Image.asset(
                AppAssets.icPromo,
                width: 14,
                height: 14,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.local_offer_rounded,
                  size: 14,
                  color: Color(0xFF17152B),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Cek promo sekarang',
                style: GoogleFonts.roboto(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
            ],
          ),
        ),
        if (_isLoading)
          const SizedBox(
            height: 130,
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF6B48FC),
              ),
            ),
          )
        else if (displayItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F4FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDCD7FF)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_offer_outlined,
                    color: Color(0xFF6B48FC),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Belum ada promo aktif saat ini.',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        color: const Color(0xFF4A4763),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 130,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: displayItems.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, index) {
                final promo = displayItems[index];
                return PromoCardItem(
                  item: promo,
                  onTap: () {
                    if (widget.onPromoTap != null) {
                      widget.onPromoTap!(promo);
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PromoDetailScreen(promo: promo),
                        ),
                      );
                    }
                  },
                );
              },
            ),
          ),
      ],
    );
  }
}
