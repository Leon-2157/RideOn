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
  final int subtotalPrice;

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
    required this.subtotalPrice,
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
      CustomerApiService.favoriteChangeNotifier
          .addListener(_onFavoritesChanged);
      _loadLiveStoreDetail();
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
    if (mounted) setState(() => _isLoadingLive = true);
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Restaurant Banner
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(
                      AppAssets.bankuBanner,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Restaurant Info Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              const Color(0xFF6B48FC).withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                restaurantName == 'Banku City Resto & Cafe'
                                    ? 'Banku City'
                                    : restaurantName,
                                style: GoogleFonts.poppins(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD4F7DF),
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFF28A745)),
                              ),
                              child: Text(
                                'Mitra Resmi Terverifikasi',
                                style: GoogleFonts.roboto(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1E7E34),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.star_rounded,
                                size: 16, color: Color(0xFFFFB300)),
                            const SizedBox(width: 4),
                            Text(
                              '4.8',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '(250+ ulasan)',
                              style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF6B6680)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Diskon 20% & Gratis Ongkir s/d Rp 10.000 (Min. Rp 40rb)',
                          style: GoogleFonts.roboto(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Menu Item 1: Nasi Goreng Spesial
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              const Color(0xFF6B48FC).withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            AppAssets.foodNasiGoreng,
                            width: 68,
                            height: 68,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Nasi Goreng Spesial',
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Nasi goreng + telur mata sapi',
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Rp 10.000',
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: onOpenCustomization,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF6B48FC)),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            child: Text(
                              '+Tambah',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF6B48FC),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Menu Item 2: Bakso Urat (Habis)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA6A3B3),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            AppAssets.foodBaksoUrat,
                            width: 68,
                            height: 68,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Bakso Urat',
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD4D4),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'HABIS HARI INI',
                                  style: GoogleFonts.roboto(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFD61F1F),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Rp 25.000',
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF817E91),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 6),
                          child: Text(
                            'Habis',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),
          if (isFallback || widget.cartQuantity > 0)
            Container(
              key: const Key('restaurant_cart_bar'),
              margin: const EdgeInsets.only(left: 16, right: 16, bottom: 24),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                    child: Text(
                      '${widget.cartQuantity} Pesanan ${_formatRupiah(widget.subtotalPrice)}',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: widget.onGoToCheckout,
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
        ],
      ),
    );
  }

  Widget _buildLiveContent(String displayTitle) {
    final store = _store;
    final bannerPath = (store?.bannerUrl.isNotEmpty ?? false)
        ? store!.bannerUrl
        : ((store?.logoUrl.isNotEmpty ?? false)
            ? store!.logoUrl
            : AppAssets.bankuBanner);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 168,
            width: double.infinity,
            child: RideOnNetworkImage(
              imageUrl: bannerPath,
              width: double.infinity,
              height: 168,
              fit: BoxFit.cover,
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
