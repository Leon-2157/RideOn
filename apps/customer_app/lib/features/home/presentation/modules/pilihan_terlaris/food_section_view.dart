import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import 'food_card_item.dart';
import 'food_item_model.dart';
import 'food_section_logic.dart';

export 'food_card_item.dart';
export 'food_item_model.dart';
export 'food_section_logic.dart';

/// Section "FlexFood - Pilihan Terlaris".
class PilihanTerlarisSection extends StatefulWidget {
  final List<FoodItemModel>? items;
  final Function(FoodItemModel item)? onFoodTap;

  const PilihanTerlarisSection({super.key, this.items, this.onFoodTap});

  @override
  State<PilihanTerlarisSection> createState() => _PilihanTerlarisSectionState();
}

class _PilihanTerlarisSectionState extends State<PilihanTerlarisSection> {
  late List<FoodItemModel> _items;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _items = List<FoodItemModel>.from(
      widget.items ?? FoodSectionLogic.defaultItems,
    );
    _loadLiveMenus();
  }

  Future<void> _loadLiveMenus() async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    try {
      final api = CustomerApiService();
      final menus = await api.getPublicMenus();
      if (!mounted || menus.isEmpty) return;
      final defaultAssets = FoodSectionLogic.defaultItems;
      setState(() {
        _items = List.generate(menus.length.clamp(0, 12), (i) {
          final m = menus[i];
          final formatted = m.price
              .toString()
              .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (x) => '${x[1]}.');
          return FoodItemModel(
            id: m.id,
            title: m.name,
            description: m.storeName.isNotEmpty ? m.storeName : m.description,
            price: 'Rp $formatted',
            imageAsset: m.photoUrl.isNotEmpty
                ? api.resolveUrl(m.photoUrl)
                : defaultAssets[i % defaultAssets.length].imageAsset,
            rating: m.ratingAvg.toStringAsFixed(1),
            isFavorite: false,
          );
        });
      });
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant PilihanTerlarisSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items != null && widget.items != oldWidget.items) {
      _items = List<FoodItemModel>.from(widget.items!);
    }
  }

  void _toggleFavorite(int index) {
    final current = _items[index];
    final nextFav = !current.isFavorite;
    setState(() {
      _items[index] = current.copyWith(isFavorite: nextFav);
    });
    final menuId = current.id ?? '';
    final api = CustomerApiService();
    if (api.hasSession && menuId.isNotEmpty) {
      if (nextFav) {
        api
            .addFavorite(targetType: 'MENU', menuId: menuId)
            .then<void>((_) {}, onError: (_) {});
      } else {
        api.deleteFavorite(menuId).then<void>((_) {}, onError: (_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Image.asset(
                    AppAssets.icDining,
                    width: 12,
                    height: 12,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: const Color(0xFF17152B),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.restaurant_rounded,
                        size: 8,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'FlexFood',
                    style: GoogleFonts.roboto(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                      height: 1.17,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1.5),
              Text(
                'Pilihan Terlaris',
                style: GoogleFonts.roboto(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B),
                  height: 1.17,
                ),
              ),
            ],
          ),
        ),

        // List horizontal kartu makanan
        SizedBox(
          height: 176,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F4FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDCD7FF)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.restaurant_menu_rounded,
                    color: Color(0xFF6B48FC),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Belum ada menu kuliner tersedia saat ini.',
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
            height: 176,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, index) {
                final food = _items[index];
                return FoodCardItem(
                  item: food,
                  onFavoriteTap: () => _toggleFavorite(index),
                  onTap: () => widget.onFoodTap?.call(food),
                );
              },
            ),
          ),
      ],
    );
  }
}
