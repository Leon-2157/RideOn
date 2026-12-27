import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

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
      CustomerApiService.favoriteChangeNotifier
          .addListener(_onFavoritesChanged);
      _loadLiveFavorites();
    }
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier
        .removeListener(_onFavoritesChanged);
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

  static bool _isSnackCategory(String category) {
    return category.toLowerCase().contains('cemilan');
  }

  static bool _isDrinkCategory(String category, String name) {
    final combined = '${category.toLowerCase()} ${name.toLowerCase()}';
    return category.toLowerCase().contains('minum') ||
        category.toLowerCase().contains('drink') ||
        combined.contains('kopi') ||
        combined.contains('es teh') ||
        combined.contains('jus ');
  }

  bool _hasLoadedLiveOnce = false;

  Future<void> _loadLiveFavorites() async {
    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    if (mounted && !_hasLoadedLiveOnce && api.cachedFavorites == null) {
      setState(() => _isLoadingLive = true);
    }

    try {
      final savedAddrsFuture = OsmNominatimService.loadSavedAddresses();
      final favsFuture = api.getFavorites();
      final savedAddrs = await savedAddrsFuture;
      final favs = await favsFuture;
      final liveFoods = <Map<String, dynamic>>[];
      final liveDrinks = <Map<String, dynamic>>[];
      final liveSnacks = <Map<String, dynamic>>[];
      final liveRestos = <Map<String, dynamic>>[];

      if (favs.isNotEmpty) {
        final menusFuture = api.getPublicMenus();
        final storesFuture = api.getStores();
        final menus = await menusFuture;
        final stores = await storesFuture;
        final menuById = {for (final m in menus) m.id: m};
        final storeById = {for (final s in stores) s.id: s};

        for (final f in favs) {
          if (f.targetType == 'MENU' && menuById.containsKey(f.menuId)) {
            final m = menuById[f.menuId]!;
            final entry = <String, dynamic>{
              'favoriteId': f.id,
              'menuId': m.id,
              'storeId': m.storeId,
              'title': m.name,
              'desc': m.description.isNotEmpty ? m.description : m.storeName,
              'resto': m.storeName,
              'price': _formatRupiah(m.price),
              'priceInt': m.price,
              'category': m.category,
              'customizationJson': m.customizationJson,
              'storeLat': m.storeLat,
              'storeLng': m.storeLng,
              'image': m.photoUrl.isNotEmpty ? m.photoUrl : '',
              'isFav': true,
            };
            if (_isSnackCategory(m.category)) {
              liveSnacks.add(entry);
            } else if (_isDrinkCategory(m.category, m.name)) {
              liveDrinks.add(entry);
            } else {
              liveFoods.add(entry);
            }
          } else if (f.targetType == 'STORE' &&
              storeById.containsKey(f.storeId)) {
            final s = storeById[f.storeId]!;
            liveRestos.add({
              'favoriteId': f.id,
              'storeId': s.id,
              'name': s.storeName,
              'category': s.category.isNotEmpty ? s.category : 'Kuliner',
              'rating':
                  s.ratingAvg > 0 ? s.ratingAvg.toStringAsFixed(1) : 'Baru',
              'lat': s.lat,
              'lng': s.lng,
              'distance': '',
              'duration': '',
              'image': s.bannerUrl.isNotEmpty
                  ? s.bannerUrl
                  : (s.logoUrl.isNotEmpty ? s.logoUrl : ''),
              'badge': s.isOpen ? 'Buka' : 'Tutup',
              'isFav': true,
            });
          }
        }
      }

      final liveRideLocs = <Map<String, dynamic>>[];
      final liveSendLocs = <Map<String, dynamic>>[];
      for (final addr in savedAddrs) {
        final id = (addr['id'] ?? '').toString();
        final label = (addr['label'] ?? 'Alamat Tersimpan').toString().trim();
        final addressText = (addr['address'] ?? '').toString().trim();
        final note = (addr['note'] ?? '').toString().trim();
        final lat = (addr['lat'] as num?)?.toDouble() ?? 0;
        final lng = (addr['lng'] as num?)?.toDouble() ?? 0;
        if (addressText.isEmpty) continue;

        liveRideLocs.add({
          'addressId': id,
          'label': label.isNotEmpty ? label : 'Alamat Tersimpan',
          'pickup': 'Lokasi Saat Ini',
          'destination': addressText,
          'destLat': lat,
          'destLng': lng,
          'notes': note.isNotEmpty ? note : 'Alamat tersimpan di akun Anda',
          'estimate': 'FlexRide',
          'distance': 'Tersimpan',
          'isFav': true,
        });

        liveSendLocs.add({
          'addressId': id,
          'storeName': label.isNotEmpty ? label : 'Lokasi Tersimpan',
          'category': note.isNotEmpty ? note : 'Alamat Tersimpan',
          'address': addressText,
          'lat': lat,
          'lng': lng,
          'itemsCount': 'Tersimpan',
          'icon': Icons.location_on_rounded,
          'isFav': true,
        });
      }

      if (!mounted) return;
      setState(() {
        _favoriteFoodItems
          ..clear()
          ..addAll(liveFoods);
        _favoriteDrinkItems
          ..clear()
          ..addAll(liveDrinks);
        _favoriteSnackItems
          ..clear()
          ..addAll(liveSnacks);
        _favoriteRestaurants
          ..clear()
          ..addAll(liveRestos);
        _favoriteRideLocations
          ..clear()
          ..addAll(liveRideLocs);
        _favoriteSendLocations
          ..clear()
          ..addAll(liveSendLocs);
        _hasLoadedLiveOnce = true;
        _isLoadingLive = false;
      });

      if (liveRestos.isNotEmpty ||
          liveRideLocs.isNotEmpty ||
          liveSendLocs.isNotEmpty) {
        unawaited(_enrichLiveDistancesFromGps());
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingLive = false);
      }
    }
  }

  Future<void> _enrichLiveDistancesFromGps() async {
    final userPos = await OsmNominatimService.requestAndGetUserPosition();
    if (userPos == null || !mounted) return;
    const distCalc = Distance();
    setState(() {
      for (final resto in _favoriteRestaurants) {
        final lat = (resto['lat'] as num?)?.toDouble() ?? 0;
        final lng = (resto['lng'] as num?)?.toDouble() ?? 0;
        if (lat != 0 || lng != 0) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          resto['distance'] = km < 1.0
              ? '${(km * 1000).round()} m'
              : '${km.toStringAsFixed(1)} km';
          final minEst = (10 + km * 3).round().clamp(10, 45);
          resto['duration'] = '$minEst-${minEst + 5} mnt';
        }
      }
      for (final ride in _favoriteRideLocations) {
        final lat = (ride['destLat'] as num?)?.toDouble() ?? 0;
        final lng = (ride['destLng'] as num?)?.toDouble() ?? 0;
        if (lat != 0 || lng != 0) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          ride['distance'] = km < 1.0
              ? '${(km * 1000).round()} m'
              : '${km.toStringAsFixed(1)} km';
        }
      }
      for (final send in _favoriteSendLocations) {
        final lat = (send['lat'] as num?)?.toDouble() ?? 0;
        final lng = (send['lng'] as num?)?.toDouble() ?? 0;
        if (lat != 0 || lng != 0) {
          final km = distCalc.as(
            LengthUnit.Kilometer,
            userPos,
            LatLng(lat, lng),
          );
          send['itemsCount'] = km < 1.0
              ? '${(km * 1000).round()} m'
              : '${km.toStringAsFixed(1)} km';
        }
      }
    });
  }

  void _toggleMenuFavorite(List<Map<String, dynamic>> list, int index) {
    final item = list[index];
    if (item['isFav'] == true) {
      showConfirmRemoveFavoriteDialog(
        context,
        itemName: item['title'] as String? ?? 'Item',
        onConfirm: () {
          final favId = item['favoriteId']?.toString();
          if (favId != null &&
              favId.isNotEmpty &&
              !CustomerApiService.enableLocalFallback) {
            unawaited(
              CustomerApiService()
                  .deleteFavorite(favId)
                  .then<void>((_) {}, onError: (_) {}),
            );
          }
          setState(() {
            if (!CustomerApiService.enableLocalFallback) {
              list.removeAt(index);
            } else {
              list[index]['isFav'] = false;
            }
          });
        },
      );
    } else {
      final menuId = item['menuId']?.toString();
      final storeId = item['storeId']?.toString();
      if (menuId != null &&
          menuId.isNotEmpty &&
          !CustomerApiService.enableLocalFallback) {
        unawaited(
          CustomerApiService()
              .addFavorite(targetType: 'MENU', menuId: menuId, storeId: storeId)
              .then<void>((_) {}, onError: (_) {}),
        );
      }
      setState(() => list[index]['isFav'] = true);
    }
  }

  void _toggleRestoFavorite(int index) {
    final resto = _favoriteRestaurants[index];
    if (resto['isFav'] == true) {
      showConfirmRemoveFavoriteDialog(
        context,
        itemName: resto['name'] as String? ?? 'Restoran',
        onConfirm: () {
          final favId = resto['favoriteId']?.toString();
          if (favId != null &&
              favId.isNotEmpty &&
              !CustomerApiService.enableLocalFallback) {
            unawaited(
              CustomerApiService()
                  .deleteFavorite(favId)
                  .then<void>((_) {}, onError: (_) {}),
            );
          }
          setState(() {
            if (!CustomerApiService.enableLocalFallback) {
              _favoriteRestaurants.removeAt(index);
            } else {
              _favoriteRestaurants[index]['isFav'] = false;
            }
          });
        },
      );
    } else {
      final storeId = resto['storeId']?.toString();
      if (storeId != null &&
          storeId.isNotEmpty &&
          !CustomerApiService.enableLocalFallback) {
        unawaited(
          CustomerApiService()
              .addFavorite(targetType: 'STORE', storeId: storeId)
              .then<void>((_) {}, onError: (_) {}),
        );
      }
      setState(() => _favoriteRestaurants[index]['isFav'] = true);
    }
  }

  void _toggleSavedAddressFavorite(
    List<Map<String, dynamic>> primaryList,
    List<Map<String, dynamic>> mirrorList,
    int index,
    String titleKey,
    String fallbackTitle,
  ) {
    final item = primaryList[index];
    if (item['isFav'] == true) {
      showConfirmRemoveFavoriteDialog(
        context,
        itemName: item[titleKey] as String? ?? fallbackTitle,
        onConfirm: () {
          final addressId = item['addressId']?.toString() ?? '';
          if (addressId.isNotEmpty &&
              CustomerApiService().hasSession &&
              !CustomerApiService.enableLocalFallback) {
            unawaited(
              CustomerApiService()
                  .deleteAddress(addressId)
                  .then<void>((_) {}, onError: (_) {}),
            );
          }
          setState(() {
            if (!CustomerApiService.enableLocalFallback) {
              primaryList.removeAt(index);
              if (addressId.isNotEmpty) {
                mirrorList.removeWhere(
                  (e) => e['addressId']?.toString() == addressId,
                );
              }
            } else {
              primaryList[index]['isFav'] = false;
            }
          });
        },
      );
    } else {
      setState(() => primaryList[index]['isFav'] = true);
    }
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
                        onTap: widget.onBack ??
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
                _buildServiceContent(),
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
              _toggleMenuFavorite(_favoriteFoodItems, i),
          onToggleDrinkFavorite: (i) =>
              _toggleMenuFavorite(_favoriteDrinkItems, i),
          onToggleSnackFavorite: (i) =>
              _toggleMenuFavorite(_favoriteSnackItems, i),
          onToggleRestoFavorite: _toggleRestoFavorite,
          onRefreshLive: _loadLiveFavorites,
        );
      case 1:
        return FavoritFlexRideSection(
          favoriteRideLocations: _favoriteRideLocations,
          onToggleRideFavorite: (i) => _toggleSavedAddressFavorite(
            _favoriteRideLocations,
            _favoriteSendLocations,
            i,
            'label',
            'Rute',
          ),
        );
      case 2:
      default:
        return FavoritFlexSendSection(
          favoriteSendLocations: _favoriteSendLocations,
          onToggleSendFavorite: (i) => _toggleSavedAddressFavorite(
            _favoriteSendLocations,
            _favoriteRideLocations,
            i,
            'storeName',
            'Toko',
          ),
        );
    }
  }
}
