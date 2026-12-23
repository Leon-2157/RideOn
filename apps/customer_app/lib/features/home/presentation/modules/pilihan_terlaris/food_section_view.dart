import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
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
  bool _loadFailed = false;
  bool _ranked = false;
  final _pendingFavorites = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.items != null) {
      _items = List<FoodItemModel>.from(widget.items!);
    } else if (CustomerApiService.enableLocalFallback) {
      _items = List<FoodItemModel>.from(FoodSectionLogic.defaultItems);
    } else {
      _items = [];
      _isLoading = true;
      CustomerApiService.favoriteChangeNotifier.addListener(
        _onFavoritesChanged,
      );
      _loadLiveMenus();
    }
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier.removeListener(
      _onFavoritesChanged,
    );
    super.dispose();
  }

  void _onFavoritesChanged() {
    if (!mounted ||
        widget.items != null ||
        CustomerApiService.enableLocalFallback) {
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
          return item.copyWith(isFavorite: favId.isNotEmpty, favoriteId: favId);
        }).toList();
      });
    } catch (_) {}
  }

  Future<void> _loadLiveMenus() async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      final api = CustomerApiService();
      final menus = (await api.getPublicMenus(weekly: true))
          .where((m) => m.canOrder)
          .toList();
      final ranked = menus.where((m) => m.soldCount > 0).toList();
      final favByMenuId = <String, String>{};
      try {
        final favs = await api.getFavorites();
        for (final f in favs) {
          if (f.targetType == 'MENU' && f.menuId.isNotEmpty) {
            favByMenuId[f.menuId] = f.id;
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _ranked = ranked.isNotEmpty;
        _items = (_ranked ? ranked : menus).take(12).map((m) {
          final formatted = m.price.toString().replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+$)'),
            (x) => '${x[1]}.',
          );
          final favId = favByMenuId[m.id] ?? '';
          return FoodItemModel(
            menuId: m.id,
            storeId: m.storeId,
            title: m.name,
            description: m.storeName.isNotEmpty ? m.storeName : m.description,
            storeName: m.storeName,
            category: m.category,
            price: 'Rp $formatted',
            priceInt: m.price,
            imageAsset: m.cardImageUrl,
            galleryImageUrls: m.galleryImageUrls,
            customizationJson: m.customizationJson,
            rating: m.storeRatingCount > 0
                ? 'Toko ${m.ratingAvg.toStringAsFixed(1)}'
                : '',
            isFavorite: favId.isNotEmpty,
            favoriteId: favId,
            stock: m.stock,
            storeAddress: m.storeAddress,
            storeLat: m.storeLat,
            storeLng: m.storeLng,
          );
        }).toList();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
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
    final api = CustomerApiService();
    final account = api.sessionGeneration;
    final demo = CustomerApiService.enableLocalFallback || widget.items != null;
    if (demo) {
      setState(
        () => _items[index] = current.copyWith(isFavorite: !current.isFavorite),
      );
      return;
    }
    final id = current.menuId;
    if (id.isEmpty || !_pendingFavorites.add(id)) return;
    try {
      var saved = '';
      if (current.isFavorite) {
        await api.deleteFavorite(current.favoriteId);
      } else {
        final result = await api.addFavorite(
          targetType: 'MENU',
          menuId: id,
          storeId: current.storeId,
        );
        saved = (result['id'] ?? '').toString();
        if (saved.isEmpty) {
          throw CustomerApiException('ID favorit tidak tersedia.');
        }
      }
      if (!mounted || account != api.sessionGeneration) return;
      final found = _items.indexWhere((m) => m.menuId == id);
      if (found >= 0) {
        setState(
          () => _items[found] = _items[found].copyWith(
            isFavorite: saved.isNotEmpty,
            favoriteId: saved,
          ),
        );
      }
    } catch (_) {
      if (!mounted || account != api.sessionGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal memperbarui favorit, silakan coba lagi.'),
        ),
      );
    } finally {
      _pendingFavorites.remove(id);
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
                _ranked ? 'Terlaris minggu ini (WIB)' : 'Pilihan menu',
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
        else if (_loadFailed)
          CatalogLoadError(
            message: 'Menu FlexFood gagal dimuat.',
            onRetry: _loadLiveMenus,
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
                );
              },
            ),
          ),
      ],
    );
  }
}
