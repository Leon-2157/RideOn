import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rideon/core/models/checkout_availability.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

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
  final VoidCallback? onOpenCart;
  final int initialTabIndex;
  final String? initialMenuCategory;

  const FoodGridView({
    super.key,
    required this.onSelectFood,
    this.onSelectResto,
    this.onSelectRestaurantName,
    this.onSelectRestaurant,
    this.onBack,
    this.onOpenCart,
    this.initialTabIndex = 0,
    this.initialMenuCategory,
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
  bool _loadFailed = false;
  bool _promosFailed = false;
  final Map<String, String> _favoriteIdsByMenu = {};
  final Set<String> _pendingFavorites = {};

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
      CustomerApiService.favoriteChangeNotifier.addListener(
        _onFavoritesChanged,
      );
      _loadLiveCatalog();
    }
    if (widget.initialMenuCategory != null) {
      _selectedCategoryIndex = _effectiveMenuCategories.indexWhere(
        (entry) => entry['name'] == widget.initialMenuCategory,
      );
      if (_selectedCategoryIndex < 0) _selectedCategoryIndex = 0;
    }
  }

  void _onFavoritesChanged() {
    if (!mounted || CustomerApiService.enableLocalFallback) return;
    _syncFavoritesFromService();
  }

  Future<void> _syncFavoritesFromService() async {
    try {
      final api = CustomerApiService();
      final session = api.sessionGeneration;
      final favs = await api.getFavorites();
      if (!mounted || session != api.sessionGeneration) return;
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

  Future<void> _loadLiveCatalog() async {
    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    if (!mounted || _isLoadingLive) return;
    setState(() {
      _isLoadingLive = true;
      _loadFailed = false;
      _promosFailed = false;
    });
    try {
      final menus = await api.getPublicMenus(weekly: true);
      final stores = await api.getStores();
      if (!mounted) return;
      final storeById = {for (final s in stores) s.id: s};

      final available = menus
          .where((m) => m.canOrder && storeById[m.storeId]?.isOpen != false)
          .toList();
      final mappedMenus = List.generate(available.length, (i) {
        final m = available[i];
        final store = storeById[m.storeId];
        final storeHasPin =
            store != null && OrderLocation.validPoint(store.lat, store.lng);
        return <String, dynamic>{
          'menuId': m.id,
          'storeId': m.storeId,
          'title': m.name,
          'desc': m.description.isNotEmpty ? m.description : m.storeName,
          'price': _formatRupiah(m.price),
          'priceInt': m.price,
          'rating': m.storeRatingCount > 0
              ? 'Toko ${m.ratingAvg.toStringAsFixed(1)}'
              : '',
          'image': m.cardImageUrl,
          'galleryImageUrls': m.galleryImageUrls,
          'resto': m.storeName,
          'distance': '',
          'stock': m.stock,
          'storeAddress': store?.address ?? m.storeAddress,
          'storeLat': storeHasPin ? store.lat : m.storeLat,
          'storeLng': storeHasPin ? store.lng : m.storeLng,
          'fav': _favoriteIdsByMenu.containsKey(m.id),
          'category': m.category,
          'customizationJson': m.customizationJson,
          'isTrending': m.soldCount > 0,
          'soldCount': m.soldCount,
        };
      });

      final mappedStores = stores.map((s) {
        return <String, dynamic>{
          'storeId': s.id,
          'name': s.storeName,
          'category': s.category.isNotEmpty ? s.category : 'Kuliner',
          'rating': s.ratingLabel,
          'ratingValue': s.ratingCount > 0 ? s.ratingAvg : 0,
          'distance': '',
          'duration': '',
          'lat': s.lat,
          'lng': s.lng,
          'image': s.bannerUrl.isNotEmpty
              ? s.bannerUrl
              : (s.logoUrl.isNotEmpty ? s.logoUrl : ''),
          'logo': s.logoUrl.isNotEmpty
              ? s.logoUrl
              : (s.bannerUrl.isNotEmpty ? s.bannerUrl : ''),
          'tag': s.statusLabel,
          'badge': '',
        };
      }).toList();

      setState(() {
        _allFoodItems = mappedMenus;
        _trendingFoods = mappedMenus
            .where((m) => m['isTrending'] == true)
            .take(20)
            .toList();
        _restaurants = mappedStores;
        _isLoadingLive = false;
      });

      unawaited(_loadStorePromotions(mappedStores));
      if (api.hasSession) unawaited(_syncFavoritesFromService());
      if (mappedMenus.isNotEmpty || mappedStores.isNotEmpty) {
        unawaited(_enrichCatalogDistancesFromGps());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingLive = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _loadStorePromotions(List<Map<String, dynamic>> stores) async {
    try {
      final promos = await CustomerApiService().getPromotions();
      if (!mounted || !identical(stores, _restaurants)) return;
      final promoted = {
        for (final promo in promos)
          if (promo.isActive) promo.storeId,
      };
      setState(() {
        for (final store in stores) {
          store['badge'] = promoted.contains(store['storeId'])
              ? 'Promo toko'
              : '';
        }
      });
    } catch (_) {
      if (mounted && identical(stores, _restaurants)) {
        setState(() => _promosFailed = true);
      }
    }
  }

  Future<void> _enrichCatalogDistancesFromGps() async {
    final userPos = await OsmNominatimService.tryGetKnownUserPosition();
    if (userPos == null || !mounted) return;
    const distCalc = Distance();
    setState(() {
      for (final item in _allFoodItems) {
        final lat = (item['storeLat'] as num?)?.toDouble() ?? 0.0;
        final lng = (item['storeLng'] as num?)?.toDouble() ?? 0.0;
        if (OrderLocation.validPoint(lat, lng)) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          item['distance'] = km < 1.0
              ? '${(km * 1000).round()} m garis lurus'
              : '${km.toStringAsFixed(1)} km garis lurus';
        }
      }
      for (final store in _restaurants) {
        final lat = (store['lat'] as num?)?.toDouble() ?? 0.0;
        final lng = (store['lng'] as num?)?.toDouble() ?? 0.0;
        if (OrderLocation.validPoint(lat, lng)) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          store['distance'] = km < 1.0
              ? '${(km * 1000).round()} m garis lurus'
              : '${km.toStringAsFixed(1)} km garis lurus';
        }
      }
    });
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier.removeListener(
      _onFavoritesChanged,
    );
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _toggleFavorite(Map<String, dynamic> item) async {
    final api = CustomerApiService();
    final account = api.sessionGeneration;
    final demo = CustomerApiService.enableLocalFallback;
    final menuId = (item['menuId'] ?? '').toString();
    final storeId = (item['storeId'] ?? '').toString();
    if (demo) {
      final favorite = item['fav'] != true;
      setState(() {
        for (final row in [..._allFoodItems, ..._trendingFoods]) {
          if (row['title'] == item['title']) row['fav'] = favorite;
        }
      });
      return;
    }
    if (menuId.isEmpty || !_pendingFavorites.add(menuId)) return;
    try {
      final old = _favoriteIdsByMenu[menuId];
      String? saved;
      if (old == null) {
        final result = await api.addFavorite(
          targetType: 'MENU',
          storeId: storeId,
          menuId: menuId,
        );
        saved = result['id'] as String?;
        if (saved == null || saved.isEmpty) {
          throw CustomerApiException('ID favorit tidak tersedia.');
        }
      } else {
        await api.deleteFavorite(old);
      }
      if (!mounted || account != api.sessionGeneration) return;
      setState(() {
        if (saved == null) {
          _favoriteIdsByMenu.remove(menuId);
        } else {
          _favoriteIdsByMenu[menuId] = saved;
        }
        for (final row in _allFoodItems) {
          if (row['menuId'] == menuId) row['fav'] = saved != null;
        }
      });
    } catch (_) {
      if (!mounted || account != api.sessionGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal memperbarui favorit, silakan coba lagi.'),
        ),
      );
    } finally {
      _pendingFavorites.remove(menuId);
    }
  }

  List<Map<String, dynamic>> get _effectiveMenuCategories {
    final base = List<Map<String, dynamic>>.from(
      FlexFoodCatalog.menuCategories.where(
        (entry) =>
            CustomerApiService.enableLocalFallback || entry['name'] != 'Promo',
      ),
    );
    final knownNames = base
        .map((c) => (c['name'] as String).toLowerCase())
        .toSet();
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

  List<Map<String, dynamic>> get _restoCategories => FlexFoodCatalog
      .restoCategories
      .where(
        (entry) =>
            CustomerApiService.enableLocalFallback ||
            const {
              'Semua Resto',
              'Terdekat',
              'Bintang 4.8+',
            }.contains(entry['name']),
      )
      .toList();

  String get _activeRestoCategoryName {
    if (_selectedTabIndex != 2) return 'Semua Resto';
    if (_selectedCategoryIndex < 0 ||
        _selectedCategoryIndex >= _restoCategories.length) {
      return 'Semua Resto';
    }
    return _restoCategories[_selectedCategoryIndex]['name'] as String;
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
          if (widget.onOpenCart != null)
            TextButton.icon(
              onPressed: widget.onOpenCart,
              icon: const Icon(Icons.shopping_cart_outlined),
              label: const Text('Lihat Keranjang'),
            ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CheckoutAvailabilityNotice(
                    service: CheckoutService.food,
                  ),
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
                          ? _restoCategories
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
                  else if (_loadFailed)
                    CatalogLoadError(
                      message: 'Katalog FlexFood gagal dimuat.',
                      onRetry: _loadLiveCatalog,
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
                  if (_promosFailed && showRestoSection)
                    CatalogLoadError(
                      message: 'Promo toko gagal dimuat.',
                      onRetry: _loadLiveCatalog,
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
                          items: _trendingFoods,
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
                                      ? 'Daftar restoran'
                                      : 'Restoran'),
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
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
        ],
      ),
    );
  }
}
