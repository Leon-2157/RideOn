import 'package:rideon/core/widgets/food_vouchers.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import '../header/flexfood_header.dart';
import 'restaurant_fallback_content.dart';
import 'restaurant_menu_card.dart';

class RestaurantView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onOpenCustomization;
  final ValueChanged<Map<String, dynamic>>? onSelectMenuItem;
  final VoidCallback onGoToCheckout;
  final String restaurantName;
  final String? storeId;
  final String? activePromoCode;
  final int cartQuantity;
  final int cartStoreCount;
  final int subtotalPrice;
  final VoidCallback? onOpenCart;

  const RestaurantView({
    super.key,
    required this.onBack,
    required this.onOpenCustomization,
    this.onSelectMenuItem,
    required this.onGoToCheckout,
    this.restaurantName = 'Banku City Resto & Cafe',
    this.storeId,
    this.activePromoCode,
    required this.cartQuantity,
    this.cartStoreCount = 0,
    required this.subtotalPrice,
    this.onOpenCart,
  });

  @override
  State<RestaurantView> createState() => _RestaurantViewState();
}

class _RestaurantViewState extends State<RestaurantView> {
  bool _isLoadingLive = false;
  PublicStore? _store;
  List<PublicMenuItem> _menus = [];
  String? _resolvedStoreId;
  String? _storeFavoriteId;
  bool _isStoreFavorite = false;
  bool _isTogglingFavorite = false;
  String? _distanceLabel;

  @override
  void initState() {
    super.initState();
    _resolvedStoreId = widget.storeId;
    if (!CustomerApiService.enableLocalFallback) {
      _hydrateCachedStore();
      CustomerApiService.favoriteChangeNotifier
          .addListener(_onFavoritesChanged);
      _loadLiveStoreDetail();
    }
  }

  void _hydrateCachedStore() {
    final api = CustomerApiService();
    String targetId = (_resolvedStoreId ?? '').trim();
    if (targetId.isEmpty && api.cachedStores != null) {
      final wanted = widget.restaurantName.trim().toLowerCase();
      for (final s in api.cachedStores!) {
        if (s.storeName.trim().toLowerCase() == wanted ||
            s.storeName.trim().toLowerCase().contains(wanted)) {
          targetId = s.id;
          break;
        }
      }
    }
    if (targetId.isEmpty) return;
    final detail = api.getCachedStoreDetail(targetId);
    if (detail != null) {
      _resolvedStoreId = detail.id;
      _store = detail;
      _menus = detail.menus;
    } else {
      final summary = api.cachedStores
          ?.cast<PublicStore?>()
          .firstWhere((s) => s?.id == targetId, orElse: () => null);
      if (summary != null) {
        _resolvedStoreId = summary.id;
        _store = summary;
      }
      if (api.cachedPublicMenus != null) {
        _menus = api.cachedPublicMenus!
            .where((m) => m.storeId == targetId)
            .toList();
      }
    }
    final cachedFavs = api.cachedFavorites;
    if (cachedFavs != null) {
      for (final f in cachedFavs) {
        if (f.targetType == 'STORE' && f.storeId == targetId) {
          _storeFavoriteId = f.id;
          _isStoreFavorite = f.id.isNotEmpty;
          break;
        }
      }
    }
  }

  @override
  void dispose() {
    CustomerApiService.favoriteChangeNotifier
        .removeListener(_onFavoritesChanged);
    super.dispose();
  }

  void _onFavoritesChanged() {
    if (!mounted ||
        CustomerApiService.enableLocalFallback ||
        _isTogglingFavorite) {
      return;
    }
    _syncStoreFavoriteState();
  }

  Future<void> _syncStoreFavoriteState() async {
    final sid = (_resolvedStoreId ?? '').trim();
    if (sid.isEmpty) return;
    try {
      final favs = await CustomerApiService().getFavorites();
      String? favId;
      for (final f in favs) {
        if (f.targetType == 'STORE' && f.storeId == sid) {
          favId = f.id;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _storeFavoriteId = favId;
        _isStoreFavorite = favId != null && favId.isNotEmpty;
      });
    } catch (_) {}
  }

  static String _formatRupiah(int amount) {
    final formatted = amount.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
    return 'Rp $formatted';
  }

  Future<void> _loadLiveStoreDetail() async {
    final api = CustomerApiService();
    if (mounted && _menus.isEmpty && _store == null) {
      setState(() => _isLoadingLive = true);
    }
    try {
      String targetId = (_resolvedStoreId ?? '').trim();
      if (targetId.isEmpty) {
        final stores = await api.getStores();
        final wanted = widget.restaurantName.trim().toLowerCase();
        for (final s in stores) {
          if (s.storeName.trim().toLowerCase() == wanted ||
              s.storeName.trim().toLowerCase().contains(wanted)) {
            targetId = s.id;
            break;
          }
        }
      }

      PublicStore? loadedStore;
      if (targetId.isNotEmpty) {
        loadedStore = await api.getStoreDetail(targetId);
      }

      String? favId;
      if (targetId.isNotEmpty) {
        try {
          final favs = await api.getFavorites();
          for (final f in favs) {
            if (f.targetType == 'STORE' && f.storeId == targetId) {
              favId = f.id;
              break;
            }
          }
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _resolvedStoreId = loadedStore?.id ?? targetId;
        _store = loadedStore;
        _menus = loadedStore?.menus ?? [];
        _storeFavoriteId = favId;
        _isStoreFavorite = favId != null && favId.isNotEmpty;
        _isLoadingLive = false;
      });

      if (loadedStore != null &&
          (loadedStore.lat != 0 || loadedStore.lng != 0)) {
        unawaited(_resolveStoreDistance(loadedStore.lat, loadedStore.lng));
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingLive = false);
    }
  }

  Future<void> _resolveStoreDistance(double lat, double lng) async {
    final userPos = await OsmNominatimService.requestAndGetUserPosition();
    if (userPos == null || !mounted) return;
    final km = const Distance().as(
      LengthUnit.Kilometer,
      userPos,
      LatLng(lat, lng),
    );
    setState(() {
      _distanceLabel = km < 1.0
          ? '${(km * 1000).round()} m'
          : '${km.toStringAsFixed(1)} km';
    });
  }

  Future<void> _toggleStoreFavorite() async {
    if (_isTogglingFavorite) return;
    final api = CustomerApiService();
    if (CustomerApiService.enableLocalFallback) {
      setState(() => _isStoreFavorite = !_isStoreFavorite);
      return;
    }
    final sid = (_resolvedStoreId ?? '').trim();
    if (sid.isEmpty) return;

    setState(() => _isTogglingFavorite = true);
    try {
      if (_isStoreFavorite && (_storeFavoriteId ?? '').isNotEmpty) {
        await api.deleteFavorite(_storeFavoriteId!);
        if (!mounted) return;
        setState(() {
          _isStoreFavorite = false;
          _storeFavoriteId = null;
          _isTogglingFavorite = false;
        });
      } else {
        final res = await api.addFavorite(targetType: 'STORE', storeId: sid);
        if (!mounted) return;
        setState(() {
          _isStoreFavorite = true;
          _storeFavoriteId = (res['id'] ?? '').toString();
          _isTogglingFavorite = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isTogglingFavorite = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui favorit restoran: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isFallback = CustomerApiService.enableLocalFallback;
    final String displayTitle = _store?.storeName.isNotEmpty == true
        ? _store!.storeName
        : widget.restaurantName;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          FlexFoodHeader(title: displayTitle, onBack: widget.onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: isFallback
                  ? RestaurantFallbackContent(
                      restaurantName: widget.restaurantName,
                      onOpenCustomization: widget.onOpenCustomization,
                    )
                  : _buildLiveContent(displayTitle),
            ),
          ),
          if (isFallback || widget.cartQuantity > 0)
            SafeArea(
              top: false,
              child: Container(
                key: const Key('restaurant_cart_bar'),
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
                            '${widget.cartQuantity} Pesanan ${_formatRupiah(widget.subtotalPrice)}',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          if (widget.cartStoreCount > 1)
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
                      onTap: widget.onOpenCart ?? widget.onGoToCheckout,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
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

  Widget _buildLiveContent(String displayTitle) {
    final store = _store;
    final hasCustomBanner = store?.bannerUrl.isNotEmpty ?? false;
    final bannerPath = hasCustomBanner
        ? store!.bannerUrl
        : ((store?.logoUrl.isNotEmpty ?? false)
            ? store!.logoUrl
            : AppAssets.bankuBanner);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 168,
            width: double.infinity,
            color: hasCustomBanner ? Colors.transparent : const Color(0xFFF5F3FF),
            child: RideOnNetworkImage(
              imageUrl: bannerPath,
              width: double.infinity,
              height: 168,
              fit: hasCustomBanner ? BoxFit.cover : BoxFit.contain,
              fallbackAsset: AppAssets.bankuBanner,
            ),
          ),
        ),
        const SizedBox(height: 14),
        RestaurantLiveInfoCard(
          store: store,
          displayTitle: displayTitle,
          isStoreFavorite: _isStoreFavorite,
          distanceLabel: _distanceLabel,
          activePromoCode: widget.activePromoCode,
          onToggleStoreFavorite: _toggleStoreFavorite,
        ),
        const SizedBox(height: 16),
        if ((_resolvedStoreId??'').isNotEmpty) RestaurantVouchers(_resolvedStoreId!),
        if (_isLoadingLive)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFF6B48FC)),
            ),
          )
        else if (_menus.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F6FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5DEFF)),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.restaurant_menu_rounded,
                  size: 36,
                  color: Color(0xFFB5A5FE),
                ),
                const SizedBox(height: 10),
                Text(
                  'Belum ada menu tersedia',
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Mitra restoran ini belum menambahkan daftar menu aktif.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.roboto(
                    fontSize: 11.5,
                    color: const Color(0xFF6B6680),
                  ),
                ),
              ],
            ),
          )
        else
          for (final menu in _menus) ...[
            RestaurantLiveMenuItemCard(
              menu: menu,
              formattedPrice: _formatRupiah(menu.price),
              onAddTap: () {
                final menuMap = <String, dynamic>{
                  'menuId': menu.id,
                  'storeId': menu.storeId.isNotEmpty
                      ? menu.storeId
                      : (_resolvedStoreId ?? ''),
                  'title': menu.name,
                  'desc': menu.description,
                  'rating': menu.ratingAvg,
                  'price': _formatRupiah(menu.price),
                  'priceInt': menu.price,
                  'image': menu.photoUrl,
                  'resto': displayTitle,
                  'category': menu.category,
                  'customizationJson': menu.customizationJson,
                  'storeLat': _store?.lat ?? 0.0,
                  'storeLng': _store?.lng ?? 0.0,
                };
                if (widget.onSelectMenuItem != null) {
                  widget.onSelectMenuItem!(menuMap);
                } else {
                  widget.onOpenCustomization();
                }
              },
            ),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 80),
      ],
    );
  }
}
