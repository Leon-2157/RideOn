import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import '../../data/favorit_fallback_data.dart';
import '../modules/dialogs/favorit_remove_dialog.dart';
import '../modules/header/favorit_header.dart';
import '../modules/sections/favorit_flexfood_section.dart';
import '../modules/sections/favorit_ride_send_sections.dart';

export '../modules/favorite_card/favorite_card_widget.dart';
export '../modules/header/favorit_header.dart';

/// Halaman Favorit Multi-Layanan (FlexFood, FlexRide, FlexSend)
class FavoritScreen extends StatefulWidget {
  final Function(Map<String, dynamic> item)? onSelectFood;
  final VoidCallback? onBack;
  final int refreshTick;

  const FavoritScreen({
    super.key,
    this.onSelectFood,
    this.onBack,
    this.refreshTick = 0,
  });

  @override
  State<FavoritScreen> createState() => _FavoritScreenState();
}

class _FavoritScreenState extends State<FavoritScreen> {
  int _selectedServiceIndex = 0;
  int _selectedFoodSubFilter = 0;
  bool _isLoadingLive = false;
  bool _foodLoadFailed = false;
  bool _addressLoadFailed = false;
  int _loadGeneration = 0;
  final _pendingRemovals = <String>{};

  late final List<Map<String, dynamic>> _favoriteFoodItems;
  late final List<Map<String, dynamic>> _favoriteDrinkItems;
  late final List<Map<String, dynamic>> _favoriteSnackItems;
  late final List<Map<String, dynamic>> _favoriteRestaurants;
  late final List<Map<String, dynamic>> _favoriteRideLocations;
  late final List<Map<String, dynamic>> _favoriteSendLocations;

  @override
  void initState() {
    super.initState();
    if (CustomerApiService.enableLocalFallback) {
      _favoriteFoodItems = FavoritFallbackData.foodItems();
      _favoriteDrinkItems = FavoritFallbackData.drinkItems();
      _favoriteSnackItems = FavoritFallbackData.snackItems();
      _favoriteRestaurants = FavoritFallbackData.restaurants();
      _favoriteRideLocations = FavoritFallbackData.rideLocations();
      _favoriteSendLocations = FavoritFallbackData.sendLocations();
    } else {
      _favoriteFoodItems = [];
      _favoriteDrinkItems = [];
      _favoriteSnackItems = [];
      _favoriteRestaurants = [];
      _favoriteRideLocations = [];
      _favoriteSendLocations = [];
      CustomerApiService.favoriteChangeNotifier.addListener(
        _onFavoritesChanged,
      );
      CustomerApiService().sessionChanges.addListener(_onAccountChanged);
      _loadLiveFavorites();
    }
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier.removeListener(
      _onFavoritesChanged,
    );
    CustomerApiService().sessionChanges.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _onFavoritesChanged() {
    if (!mounted || CustomerApiService.enableLocalFallback) return;
    _loadLiveFavorites();
  }

  @override
  void didUpdateWidget(covariant FavoritScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick &&
        !CustomerApiService.enableLocalFallback) {
      _loadLiveFavorites();
    }
  }

  static String _formatRupiah(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return 'Rp $buf';
  }

  void _onAccountChanged() {
    for (final list in [
      _favoriteFoodItems,
      _favoriteDrinkItems,
      _favoriteSnackItems,
      _favoriteRestaurants,
      _favoriteRideLocations,
      _favoriteSendLocations,
    ]) {
      list.clear();
    }
    _loadLiveFavorites();
  }

  Future<void> _loadLiveFavorites() async {
    if (CustomerApiService.enableLocalFallback || !mounted) return;
    final api = CustomerApiService();
    final generation = ++_loadGeneration;
    final account = api.sessionGeneration;
    bool current() =>
        mounted &&
        generation == _loadGeneration &&
        account == api.sessionGeneration;
    setState(() {
      _isLoadingLive = true;
      _foodLoadFailed = false;
      _addressLoadFailed = false;
    });

    Future<void> loadFood() async {
      try {
        final favs = await api.getFavorites();
        if (!current()) return;
        final menuIds = favs
            .where((f) => f.targetType == 'MENU' && f.menuId.isNotEmpty)
            .map((f) => f.menuId)
            .toSet()
            .toList();
        final menus = <String, PublicMenuItem>{};
        for (var start = 0; start < menuIds.length; start += 50) {
          final batch = await api.getPublicMenus(
            ids: menuIds.skip(start).take(50).toList(),
          );
          if (!current()) return;
          for (final menu in batch) {
            menus[menu.id] = menu;
          }
        }
        final stores = favs.any((f) => f.targetType == 'STORE')
            ? {for (final store in await api.getStores()) store.id: store}
            : <String, PublicStore>{};
        if (!current()) return;
        final food = <Map<String, dynamic>>[];
        final drinks = <Map<String, dynamic>>[];
        final snacks = <Map<String, dynamic>>[];
        final restaurants = <Map<String, dynamic>>[];
        for (final fav in favs) {
          if (fav.targetType == 'MENU') {
            final m = menus[fav.menuId];
            final entry = <String, dynamic>{
              'favoriteId': fav.id,
              'menuId': fav.menuId,
              'storeId': m?.storeId ?? fav.storeId,
              'title': m?.name ?? 'Menu tidak tersedia',
              'desc': m?.storeName ?? '',
              'resto': m?.storeName ?? '',
              'price': m != null && m.price > 0
                  ? _formatRupiah(m.price)
                  : 'Harga tidak tersedia',
              'priceInt': m?.price,
              'category': m?.category ?? '',
              'customizationJson': m?.customizationJson ?? '',
              'stock': m?.stock,
              'unavailable': m?.canOrder != true,
              'missing': m == null,
              'storeAddress': m?.storeAddress,
              'storeLat': m?.storeLat,
              'storeLng': m?.storeLng,
              'image': m?.cardImageUrl ?? '',
              'galleryImageUrls': m?.galleryImageUrls ?? const <String>[],
              'isFav': true,
            };
            switch (m?.category) {
              case 'Minuman':
                drinks.add(entry);
              case 'Cemilan':
                snacks.add(entry);
              default:
                food.add(entry);
            }
          } else if (fav.targetType == 'STORE') {
            final s = stores[fav.storeId];
            restaurants.add({
              'favoriteId': fav.id,
              'storeId': fav.storeId,
              'name': s?.storeName ?? 'Restoran tidak tersedia',
              'category': s?.category ?? '',
              'rating': s?.ratingLabel ?? '',
              'distance': '',
              'duration': '',
              'image': s == null
                  ? ''
                  : (s.bannerUrl.isNotEmpty ? s.bannerUrl : s.logoUrl),
              'badge': s?.statusLabel ?? '',
              'missing': s == null,
              'isFav': true,
            });
          }
        }
        setState(() {
          _favoriteFoodItems
            ..clear()
            ..addAll(food);
          _favoriteDrinkItems
            ..clear()
            ..addAll(drinks);
          _favoriteSnackItems
            ..clear()
            ..addAll(snacks);
          _favoriteRestaurants
            ..clear()
            ..addAll(restaurants);
        });
      } catch (_) {
        if (current()) setState(() => _foodLoadFailed = true);
      }
    }

    Future<void> loadAddresses() async {
      try {
        await api.getToken();
        if (!current()) return;
        final addresses = api.hasSession
            ? await api.getSavedAddresses()
            : <SavedAddress>[];
        if (!current()) return;
        final ride = <Map<String, dynamic>>[];
        final send = <Map<String, dynamic>>[];
        for (final addr in addresses) {
          final entry = addr.toJson();
          final address = (entry['address'] ?? '').toString().trim();
          final label = (entry['label'] ?? '').toString().trim();
          final note = (entry['note'] ?? '').toString().trim();
          if (address.isEmpty) continue;
          ride.add({
            'label': label.isNotEmpty ? label : 'Alamat tersimpan',
            'pickup': 'Pilih titik jemput',
            'destination': address,
            'destLat': entry['lat'],
            'destLng': entry['lng'],
            'notes': note,
            'estimate': 'FlexRide',
            'distance': '',
          });
          send.add({
            'storeName': label.isNotEmpty ? label : 'Alamat tersimpan',
            'category': 'Alamat pengantaran',
            'address': address,
            'lat': entry['lat'],
            'lng': entry['lng'],
            'notes': note,
            'itemsCount': 'Tersimpan',
            'icon': Icons.location_on_rounded,
          });
        }
        setState(() {
          _favoriteRideLocations
            ..clear()
            ..addAll(ride);
          _favoriteSendLocations
            ..clear()
            ..addAll(send);
        });
      } catch (_) {
        if (current()) setState(() => _addressLoadFailed = true);
      }
    }

    await Future.wait([loadFood(), loadAddresses()]);
    if (current()) setState(() => _isLoadingLive = false);
  }

  void _toggleFavorite(
    List<Map<String, dynamic>> list,
    int index,
    String labelKey,
  ) {
    final item = list[index];
    final api = CustomerApiService();
    final account = api.sessionGeneration;
    if (CustomerApiService.enableLocalFallback && item['isFav'] != true) {
      setState(() => item['isFav'] = true);
      return;
    }
    showConfirmRemoveFavoriteDialog(
      context,
      itemName: item[labelKey]?.toString() ?? 'Item',
      onConfirm: () async {
        if (!mounted || account != api.sessionGeneration) return;
        if (CustomerApiService.enableLocalFallback) {
          setState(() => item['isFav'] = false);
          return;
        }
        final id = item['favoriteId']?.toString() ?? '';
        if (id.isEmpty || !_pendingRemovals.add(id)) return;
        try {
          await api.deleteFavorite(id);
          if (!mounted || account != api.sessionGeneration) return;
          setState(() => list.removeWhere((row) => row['favoriteId'] == id));
        } catch (_) {
          if (mounted && account == api.sessionGeneration) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Favorit belum terhapus. Coba lagi.'),
              ),
            );
          }
        } finally {
          _pendingRemovals.remove(id);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xFF9F88FD), Colors.white],
                stops: [0.0, 1.0],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 63,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: 16,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap:
                            widget.onBack ??
                            () => Navigator.of(context).maybePop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Image.asset(
                        AppAssets.logoWhite,
                        width: 95,
                        height: 63,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 80),
              children: [
                FavoritHeader(
                  selectedServiceIndex: _selectedServiceIndex,
                  onSelectService: (index) {
                    setState(() => _selectedServiceIndex = index);
                  },
                ),
                if (_selectedServiceIndex == 0
                    ? _foodLoadFailed
                    : _addressLoadFailed)
                  CatalogLoadError(
                    message: _selectedServiceIndex == 0
                        ? 'Favorit gagal dimuat.'
                        : 'Alamat tersimpan gagal dimuat.',
                    onRetry: _loadLiveFavorites,
                  ),
                if ((_selectedServiceIndex == 0 || !_isLoadingLive) &&
                    !(_selectedServiceIndex == 0
                        ? _foodLoadFailed &&
                              _favoriteFoodItems.isEmpty &&
                              _favoriteDrinkItems.isEmpty &&
                              _favoriteSnackItems.isEmpty &&
                              _favoriteRestaurants.isEmpty
                        : _addressLoadFailed && _favoriteRideLocations.isEmpty))
                  _buildServiceContent()
                else if (_isLoadingLive)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceContent() {
    switch (_selectedServiceIndex) {
      case 0:
        return FavoritFlexFoodSection(
          selectedFoodSubFilter: _selectedFoodSubFilter,
          isLoadingLive: _isLoadingLive,
          favoriteFoodItems: _favoriteFoodItems,
          favoriteDrinkItems: _favoriteDrinkItems,
          favoriteSnackItems: _favoriteSnackItems,
          favoriteRestaurants: _favoriteRestaurants,
          onSelectSubFilter: (idx) =>
              setState(() => _selectedFoodSubFilter = idx),
          onToggleFoodFavorite: (i) =>
              _toggleFavorite(_favoriteFoodItems, i, 'title'),
          onToggleDrinkFavorite: (i) =>
              _toggleFavorite(_favoriteDrinkItems, i, 'title'),
          onToggleSnackFavorite: (i) =>
              _toggleFavorite(_favoriteSnackItems, i, 'title'),
          onToggleRestoFavorite: (i) =>
              _toggleFavorite(_favoriteRestaurants, i, 'name'),
          onRefreshLive: _loadLiveFavorites,
        );
      case 1:
        return FavoritFlexRideSection(
          favoriteRideLocations: _favoriteRideLocations,
        );
      case 2:
      default:
        return FavoritFlexSendSection(
          favoriteSendLocations: _favoriteSendLocations,
        );
    }
  }
}
