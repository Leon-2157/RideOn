import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../../../../core/models/customer_models.dart';
import '../../../../../core/services/customer_api_service.dart';
import '../../../../../core/services/osm_nominatim_service.dart';
import '../../../data/flexfood_catalog.dart';
import '../header/flexfood_header.dart';
import '../leaderboard/top20_leaderboard_sheet.dart';
import 'food_grid_cards.dart';
import 'food_grid_filter_bars.dart';

class FoodGridView extends StatefulWidget {
  final Function(Map<String, dynamic> food) onSelectFood;
  final VoidCallback? onSelectResto;
  final ValueChanged<String>? onSelectRestaurantName;
  final void Function(String storeId, String storeName)? onSelectRestaurant;
  final VoidCallback? onBack;
  final int initialTabIndex;
  final int cartQuantity;
  final int cartStoreCount;
  final int cartSubtotal;
  final VoidCallback? onOpenCart;

  const FoodGridView({
    super.key,
    required this.onSelectFood,
    this.onSelectResto,
    this.onSelectRestaurantName,
    this.onSelectRestaurant,
    this.onBack,
    this.initialTabIndex = 0,
    this.cartQuantity = 0,
    this.cartStoreCount = 0,
    this.cartSubtotal = 0,
    this.onOpenCart,
  });

  @override
  State<FoodGridView> createState() => _FoodGridViewState();
}

class _FoodGridViewState extends State<FoodGridView> {
  late int _selectedTabIndex = widget.initialTabIndex.clamp(0, 2);
  int _selectedCategoryIndex = 0;
  final TextEditingController _searchController = TextEditingController();

  late List<Map<String, dynamic>> _allFoodItems;
  late List<Map<String, dynamic>> _trendingFoods;
  late List<Map<String, dynamic>> _restaurants;
  bool _isLoadingLive = false;
  final Map<String, String> _favoriteIdsByMenu = {};

  @override
  void initState() {
    super.initState();
    if (CustomerApiService.enableLocalFallback) {
      _allFoodItems = FlexFoodCatalog.createAllFoodItems();
      _trendingFoods = FlexFoodCatalog.createTrendingFoods();
      _restaurants = FlexFoodCatalog.popularRestaurants
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } else {
      _allFoodItems = [];
      _trendingFoods = [];
      _restaurants = [];
      final api = CustomerApiService();
      if (api.cachedPublicMenus != null || api.cachedStores != null) {
        _hydrateCatalogData(
          menus: api.cachedPublicMenus ?? const [],
          stores: api.cachedStores ?? const [],
          promos: api.cachedPromotions ?? const [],
          favs: api.cachedFavorites ?? const [],
        );
      }
      CustomerApiService.favoriteChangeNotifier
          .addListener(_onFavoritesChanged);
      _loadLiveCatalog();
    }
  }

  void _onFavoritesChanged() {
    if (!mounted || CustomerApiService.enableLocalFallback) return;
    _syncFavoritesFromService();
  }

  Future<void> _syncFavoritesFromService() async {
    try {
      final favs = await CustomerApiService().getFavorites();
      final nextMap = <String, String>{};
      for (final f in favs) {
        if (f.targetType == 'MENU' && f.menuId.isNotEmpty) {
          nextMap[f.menuId] = f.id;
        }
      }
      if (!mounted) return;
      setState(() {
        _favoriteIdsByMenu
          ..clear()
          ..addAll(nextMap);
        for (final item in _allFoodItems) {
          final mid = (item['menuId'] ?? '').toString();
          if (mid.isNotEmpty) {
            item['fav'] = nextMap.containsKey(mid);
          }
        }
        for (final item in _trendingFoods) {
          final mid = (item['menuId'] ?? '').toString();
          if (mid.isNotEmpty) {
            item['fav'] = nextMap.containsKey(mid);
          }
        }
      });
    } catch (_) {}
  }

  static String _formatRupiah(int amount) {
    final s = amount.toString();
    final formatted = s.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return 'Rp $formatted';
  }

  void _hydrateCatalogData({
    required List<PublicMenuItem> menus,
    required List<PublicStore> stores,
    required List<PromotionItem> promos,
    required List<UserFavorite> favs,
  }) {
    _favoriteIdsByMenu.clear();
    for (final f in favs) {
      if (f.targetType == 'MENU' && f.menuId.isNotEmpty) {
        _favoriteIdsByMenu[f.menuId] = f.id;
      }
    }
    final storeById = {for (final s in stores) s.id: s};
    final activePromos = promos.where((p) => p.isActive).toList();

    final mappedMenus = List.generate(menus.length, (i) {
      final m = menus[i];
      final store = storeById[m.storeId];
      final sLat = (store != null && store.lat != 0) ? store.lat : m.storeLat;
      final sLng = (store != null && store.lng != 0) ? store.lng : m.storeLng;
      return <String, dynamic>{
        'menuId': m.id,
        'storeId': m.storeId,
        'title': m.name,
        'desc': m.description.isNotEmpty ? m.description : m.storeName,
        'price': _formatRupiah(m.price),
        'priceInt': m.price,
        'rating': m.ratingAvg > 0 ? m.ratingAvg.toStringAsFixed(1) : 'Baru',
        'image': m.photoUrl,
        'resto': m.storeName,
        'distance': '',
        'storeLat': sLat,
        'storeLng': sLng,
        'fav': _favoriteIdsByMenu.containsKey(m.id),
        'category': m.category,
        'customizationJson': m.customizationJson,
        'isTrending': i < 6 || m.soldCount > 0,
        'isPromo': activePromos.any((p) =>
            p.storeId == m.storeId ||
            p.serviceType.toUpperCase() == 'FLEX_FOOD' ||
            p.serviceType.toUpperCase() == 'ALL'),
      };
    });

    final mappedStores = stores.map((s) {
      final hasStorePromo = activePromos.any((p) => p.storeId == s.id);
      final profileLogo = s.logoUrl.isNotEmpty
          ? s.logoUrl
          : (s.avatarUrl.isNotEmpty ? s.avatarUrl : s.bannerUrl);
      return <String, dynamic>{
        'storeId': s.id,
        'name': s.storeName,
        'category': s.category.isNotEmpty ? s.category : 'Kuliner',
        'rating': s.ratingAvg > 0 ? s.ratingAvg.toStringAsFixed(1) : 'Baru',
        'distance': '',
        'duration': '',
        'lat': s.lat,
        'lng': s.lng,
        'image': s.bannerUrl.isNotEmpty ? s.bannerUrl : profileLogo,
        'logo': profileLogo,
        'tag': hasStorePromo
            ? 'Promo Diskon'
            : (s.isOpen ? 'Buka' : 'Tutup'),
        'badge': s.ratingAvg >= 4.8
            ? 'Super Partner'
            : (s.isOpen ? 'Mitra Resmi' : 'Tutup'),
      };
    }).toList();

    _allFoodItems = mappedMenus;
    _trendingFoods = mappedMenus.take(6).toList();
    _restaurants = mappedStores;
  }

  Future<void> _loadLiveCatalog() async {
    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    final hasInitialData = _allFoodItems.isNotEmpty || _restaurants.isNotEmpty;
    if (mounted && !hasInitialData) {
      setState(() => _isLoadingLive = true);
    }
    try {
      final menusFuture = api.getPublicMenus();
      final storesFuture = api.getStores();
      final promosFuture =
          api.getPromotions().catchError((_) => <PromotionItem>[]);
      final favsFuture =
          api.getFavorites().catchError((_) => <UserFavorite>[]);

      final menus = await menusFuture;
      final stores = await storesFuture;
      final promos = await promosFuture;
      final favs = await favsFuture;

      if (!mounted) return;
      setState(() {
        _hydrateCatalogData(
          menus: menus,
          stores: stores,
          promos: promos,
          favs: favs,
        );
        _isLoadingLive = false;
      });

      if (_allFoodItems.isNotEmpty || _restaurants.isNotEmpty) {
        unawaited(_enrichCatalogDistancesFromGps());
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingLive = false);
    }
  }

  Future<void> _enrichCatalogDistancesFromGps() async {
    final userPos = await OsmNominatimService.requestAndGetUserPosition();
    if (userPos == null || !mounted) return;
    const distCalc = Distance();
    setState(() {
      for (final item in _allFoodItems) {
        final lat = (item['storeLat'] as num?)?.toDouble() ?? 0.0;
        final lng = (item['storeLng'] as num?)?.toDouble() ?? 0.0;
        if (lat != 0 || lng != 0) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          final meters = (km * 1000).round();
          item['distance'] = km < 1.0
              ? (meters < 50 ? '< 50 m' : '$meters m')
              : '${km.toStringAsFixed(1)} km';
        }
      }
      for (final store in _restaurants) {
        final lat = (store['lat'] as num?)?.toDouble() ?? 0.0;
        final lng = (store['lng'] as num?)?.toDouble() ?? 0.0;
        if (lat != 0 || lng != 0) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          final meters = (km * 1000).round();
          store['distance'] = km < 1.0
              ? (meters < 50 ? '< 50 m' : '$meters m')
              : '${km.toStringAsFixed(1)} km';
          final minEst = (10 + km * 3).round().clamp(10, 45);
          store['duration'] = '$minEst-${minEst + 5} mnt';
        }
      }
    });
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier
        .removeListener(_onFavoritesChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _applyLocalFavFlag(String title, bool favValue) {
    for (final item in _allFoodItems) {
      if (item['title'] == title) {
        item['fav'] = favValue;
      }
    }
    for (final item in _trendingFoods) {
      if (item['title'] == title) {
        item['fav'] = favValue;
      }
    }
  }

  Future<void> _toggleFavorite(String title) async {
    String targetMenuId = '';
    String targetStoreId = '';
    bool? updatedFav;
    setState(() {
      for (final item in _allFoodItems) {
        if (item['title'] == title) {
          updatedFav = !(item['fav'] as bool? ?? false);
          item['fav'] = updatedFav;
          targetMenuId = (item['menuId'] ?? '').toString();
          targetStoreId = (item['storeId'] ?? '').toString();
        }
      }
      if (updatedFav != null) {
        for (final item in _trendingFoods) {
          if (item['title'] == title) {
            item['fav'] = updatedFav;
          }
        }
      }
    });

    if (updatedFav == null || CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    final prevFav = !updatedFav!;
    final prevFavId = _favoriteIdsByMenu[targetMenuId];

    try {
      if (updatedFav == true &&
          (targetMenuId.isNotEmpty || targetStoreId.isNotEmpty)) {
        final res = await api.addFavorite(
          targetType: targetMenuId.isNotEmpty ? 'MENU' : 'STORE',
          menuId: targetMenuId.isNotEmpty ? targetMenuId : null,
          storeId: targetStoreId.isNotEmpty ? targetStoreId : null,
        );
        final favId = (res['id'] ?? '').toString();
        if (favId.isNotEmpty && targetMenuId.isNotEmpty) {
          _favoriteIdsByMenu[targetMenuId] = favId;
        }
      } else if (updatedFav == false && targetMenuId.isNotEmpty) {
        final favId = _favoriteIdsByMenu.remove(targetMenuId);
        if (favId != null && favId.isNotEmpty) {
          await api.deleteFavorite(favId);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applyLocalFavFlag(title, prevFav);
        if (prevFavId != null && targetMenuId.isNotEmpty) {
          _favoriteIdsByMenu[targetMenuId] = prevFavId;
        } else if (targetMenuId.isNotEmpty) {
          _favoriteIdsByMenu.remove(targetMenuId);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal memperbarui favorit, silakan coba lagi.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  List<Map<String, dynamic>> get _effectiveMenuCategories {
    final base = List<Map<String, dynamic>>.from(FlexFoodCatalog.menuCategories);
    final knownNames =
        base.map((c) => (c['name'] as String).toLowerCase()).toSet();
    for (final item in _allFoodItems) {
      final raw = (item['category'] ?? '').toString().trim();
      if (raw.isNotEmpty && !knownNames.contains(raw.toLowerCase())) {
        knownNames.add(raw.toLowerCase());
        base.add({'name': raw, 'icon': Icons.fastfood_rounded});
      }
    }
    return base;
  }

  String get _activeMenuCategoryName {
    if (_selectedTabIndex != 1) return 'Semua';
    final cats = _effectiveMenuCategories;
    if (_selectedCategoryIndex < 0 || _selectedCategoryIndex >= cats.length) {
      return 'Semua';
    }
    return cats[_selectedCategoryIndex]['name'] as String;
  }

  String get _activeRestoCategoryName {
    if (_selectedTabIndex != 2) return 'Semua Resto';
    if (_selectedCategoryIndex < 0 ||
        _selectedCategoryIndex >= FlexFoodCatalog.restoCategories.length) {
      return 'Semua Resto';
    }
    return FlexFoodCatalog.restoCategories[_selectedCategoryIndex]['name']
        as String;
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim();
    final bool isSearching = query.isNotEmpty;

    final filteredAllFoods = FlexFoodCatalog.filterFoods(
      _allFoodItems,
      query: query,
      category: _activeMenuCategoryName,
    );
    final filteredRestaurants = FlexFoodCatalog.filterRestaurants(
      _restaurants,
      query: query,
      category: _activeRestoCategoryName,
    );

    final bool showFoodsSection =
        _selectedTabIndex == 0 || _selectedTabIndex == 1;
    final bool showRestoSection =
        _selectedTabIndex == 0 || _selectedTabIndex == 2;
    final bool hasAnyMatch =
        (showFoodsSection && filteredAllFoods.isNotEmpty) ||
            (showRestoSection && filteredRestaurants.isNotEmpty);

    return Scaffold(
      backgroundColor: const Color(0xFFF9F8FD),
      body: Column(
        children: [
          FlexFoodHeader(title: 'FlexFood', onBack: widget.onBack),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  FoodGridSearchBar(
                    controller: _searchController,
                    isSearching: isSearching,
                    onChanged: () => setState(() {}),
                    onClear: () {
                      _searchController.clear();
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 14),
                  FoodGridTabSwitcher(
                    selectedTabIndex: _selectedTabIndex,
                    onSelectTab: (index) {
                      setState(() {
                        _selectedTabIndex = index;
                        _selectedCategoryIndex = 0;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  if (_selectedTabIndex != 0) ...[
                    FoodGridCategoryChips(
                      categories: _selectedTabIndex == 2
                          ? FlexFoodCatalog.restoCategories
                          : _effectiveMenuCategories,
                      selectedCategoryIndex: _selectedCategoryIndex,
                      onSelectCategory: (index) {
                        setState(() => _selectedCategoryIndex = index);
                      },
                    ),
                    const SizedBox(height: 18),
                  ] else
                    const SizedBox(height: 6),
                  if (_isLoadingLive && !hasAnyMatch)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF6B48FC),
                        ),
                      ),
                    )
                  else if (!hasAnyMatch)
                    FoodGridEmptyState(
                      isSearching: isSearching,
                      query: query,
                      onReset: () {
                        _searchController.clear();
                        setState(() => _selectedCategoryIndex = 0);
                      },
                    ),
                  if (showFoodsSection && filteredAllFoods.isNotEmpty)
                    FoodGridMenuSection(
                      isSearching: isSearching,
                      selectedTabIndex: _selectedTabIndex,
                      filteredFoods: filteredAllFoods,
                      trendingFoods: _trendingFoods,
                      onSelectFood: widget.onSelectFood,
                      onToggleFavorite: _toggleFavorite,
                      onShowTop20: () {
                        showTop20LeaderboardSheet(
                          context: context,
                          items: _allFoodItems,
                          onSelectFood: widget.onSelectFood,
                          onToggleFavorite: _toggleFavorite,
                        );
                      },
                    ),
                  if (_selectedTabIndex == 0 &&
                      showFoodsSection &&
                      filteredAllFoods.isNotEmpty)
                    const SizedBox(height: 22),
                  if (showRestoSection && filteredRestaurants.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSearching
                                ? 'Restoran Ditemukan (${filteredRestaurants.length})'
                                : (_selectedTabIndex == 2
                                    ? 'Semua Mitra Restoran Resmi'
                                    : 'Restoran Pilihan di Sekitarmu'),
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            'Diskon ongkir & estimasi pengantaran tercepat',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: filteredRestaurants.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final resto = filteredRestaurants[index];
                        return FoodGridRestaurantCard(
                          resto: resto,
                          onTap: () {
                            final name = resto['name'] as String;
                            final storeId = (resto['storeId'] ?? '').toString();
                            if (widget.onSelectRestaurant != null) {
                              widget.onSelectRestaurant!(storeId, name);
                            } else if (widget.onSelectRestaurantName != null) {
                              widget.onSelectRestaurantName!(name);
                            } else if (widget.onSelectResto != null) {
                              widget.onSelectResto!();
                            } else if (_allFoodItems.isNotEmpty) {
                              widget.onSelectFood(_allFoodItems[0]);
                            }
                          },
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          if (widget.cartQuantity > 0 && widget.onOpenCart != null)
            SafeArea(
              top: false,
              child: Container(
                key: const Key('food_grid_cart_bar'),
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF17152B),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.shopping_cart_outlined,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${widget.cartQuantity} Item • ${_formatRupiah(widget.cartSubtotal)}',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          if (widget.cartStoreCount > 0)
                            Text(
                              '${widget.cartStoreCount}/3 toko di keranjang',
                              style: GoogleFonts.roboto(
                                fontSize: 10.5,
                                color: Colors.white70,
                              ),
                            ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: widget.onOpenCart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6B48FC),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Lihat Keranjang',
                          style: GoogleFonts.roboto(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
