import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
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
  final Function(FoodItemModel item)? onFoodImageTap;

  const PilihanTerlarisSection({
    super.key,
    this.items,
    this.onFoodTap,
    this.onFoodImageTap,
  });

  @override
  State<PilihanTerlarisSection> createState() => _PilihanTerlarisSectionState();
}

class _PilihanTerlarisSectionState extends State<PilihanTerlarisSection> {
  late List<FoodItemModel> _items;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.items != null) {
      _items = List<FoodItemModel>.from(widget.items!);
    } else if (CustomerApiService.enableLocalFallback) {
      _items = List<FoodItemModel>.from(FoodSectionLogic.defaultItems);
    } else {
      final api = CustomerApiService();
      final cachedMenus = api.cachedPublicMenus;
      if (cachedMenus != null) {
        _items = _mapMenusToFoodItems(
          cachedMenus,
          api.cachedFavorites ?? const [],
        );
        _isLoading = false;
      } else {
        _items = [];
        _isLoading = true;
      }
      CustomerApiService.favoriteChangeNotifier.addListener(_onFavoritesChanged);
      _loadLiveMenus();
    }
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier
        .removeListener(_onFavoritesChanged);
    super.dispose();
  }

  void _onFavoritesChanged() {
    if (!mounted || widget.items != null || CustomerApiService.enableLocalFallback) {
      return;
    }
    if (_items.isEmpty) {
      _loadLiveMenus();
    } else {
      _syncFavoriteStates();
    }
  }

  Future<void> _syncFavoriteStates() async {
    try {
      final favs = await CustomerApiService().getFavorites();
      final favByMenuId = <String, String>{};
      for (final f in favs) {
        if (f.targetType == 'MENU' && f.menuId.isNotEmpty) {
          favByMenuId[f.menuId] = f.id;
        }
      }
      if (!mounted) return;
      setState(() {
        _items = _items.map((item) {
          final favId = favByMenuId[item.menuId] ?? '';
          return item.copyWith(
            isFavorite: favId.isNotEmpty,
            favoriteId: favId,
          );
        }).toList();
      });
    } catch (_) {}
  }

  List<FoodItemModel> _mapMenusToFoodItems(
    List<PublicMenuItem> menus,
    List<UserFavorite> favs,
  ) {
    final favByMenuId = <String, String>{};
    for (final f in favs) {
      if (f.targetType == 'MENU' && f.menuId.isNotEmpty) {
        favByMenuId[f.menuId] = f.id;
      }
    }
    return menus.take(12).map((m) {
      final formatted = m.price
          .toString()
          .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (x) => '${x[1]}.');
      final favId = favByMenuId[m.id] ?? '';
      return FoodItemModel(
        menuId: m.id,
        storeId: m.storeId,
        title: m.name,
        description: m.description,
        storeName: m.storeName,
        category: m.category,
        price: 'Rp $formatted',
        priceInt: m.price,
        imageAsset: m.photoUrl,
        customizationJson: m.customizationJson,
        rating: m.ratingAvg > 0 ? m.ratingAvg.toStringAsFixed(1) : 'Baru',
        isFavorite: favId.isNotEmpty,
        favoriteId: favId,
        storeLat: m.storeLat,
        storeLng: m.storeLng,
      );
    }).toList();
  }

  Future<void> _loadLiveMenus() async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    try {
      final api = CustomerApiService();
      final favFuture =
          api.getFavorites().catchError((_) => <UserFavorite>[]);
      final menus = await api.getPublicMenus();
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = _mapMenusToFoodItems(menus, api.cachedFavorites ?? const []);
      });
      final favs = await favFuture;
      if (!mounted) return;
      setState(() => _items = _mapMenusToFoodItems(menus, favs));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  void didUpdateWidget(covariant PilihanTerlarisSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items != null && widget.items != oldWidget.items) {
      _items = List<FoodItemModel>.from(widget.items!);
    }
  }

  Future<void> _toggleFavorite(int index) async {
    final current = _items[index];
    final previousFav = current.isFavorite;
    final previousFavId = current.favoriteId;
    final nextFav = !previousFav;
    setState(() {
      _items[index] = current.copyWith(isFavorite: nextFav);
    });

    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    try {
      if (nextFav &&
          (current.menuId.isNotEmpty || current.storeId.isNotEmpty)) {
        final res = await api.addFavorite(
          targetType: current.menuId.isNotEmpty ? 'MENU' : 'STORE',
          menuId: current.menuId.isNotEmpty ? current.menuId : null,
          storeId: current.storeId.isNotEmpty ? current.storeId : null,
        );
        final createdId = (res['id'] ?? '').toString();
        if (mounted && createdId.isNotEmpty && index < _items.length) {
          setState(() {
            _items[index] = _items[index].copyWith(favoriteId: createdId);
          });
        }
      } else if (!nextFav && previousFavId.isNotEmpty) {
        await api.deleteFavorite(previousFavId);
        if (mounted && index < _items.length) {
          setState(() {
            _items[index] = _items[index].copyWith(favoriteId: '');
          });
        }
      }
    } catch (_) {
      if (mounted && index < _items.length) {
        setState(() {
          _items[index] = _items[index].copyWith(
            isFavorite: previousFav,
            favoriteId: previousFavId,
          );
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal memperbarui favorit, silakan coba lagi.'),
            duration: Duration(seconds: 2),
          ),
        );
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
        if (_isLoading)
          const SizedBox(
            height: 176,
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF6B48FC),
              ),
            ),
          )
        else if (_items.isEmpty)
          Padding(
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
                  onImageTap: widget.onFoodImageTap != null
                      ? () => widget.onFoodImageTap!(food)
                      : null,
                );
              },
            ),
          ),
      ],
    );
  }
}
