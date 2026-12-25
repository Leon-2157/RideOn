import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/features/flexride/presentation/modules/shared/order_flow.dart';
import 'package:rideon/core/models/checkout_availability.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';

import '../header/flexfood_header.dart';
import 'restaurant_fallback_content.dart';
import 'restaurant_menu_card.dart';

class RestaurantView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onOpenCustomization;
  final ValueChanged<Map<String, dynamic>>? onSelectMenuItem;
  final VoidCallback onGoToCheckout;
  final ValueChanged<PublicStore>? onStoreLoaded;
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
    this.restaurantName = '',
    this.onStoreLoaded,
    this.storeId,
    this.activePromoCode,
    required this.cartQuantity,
    required this.subtotalPrice,
  });

  @override
  State<RestaurantView> createState() => _RestaurantViewState();
}

class _RestaurantViewState extends State<RestaurantView> {
  final _session = OrderSession();
  bool _isLoadingLive = false;
  String? _error;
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
      CustomerApiService.favoriteChangeNotifier.addListener(
        _onFavoritesChanged,
      );
      _loadLiveStoreDetail();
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
    if (!_session.current || _isLoadingLive) return;
    setState(() => _isLoadingLive = true);
    try {
      final targetId = widget.storeId;
      if (!OrderSession.validId(targetId)) {
        throw CustomerApiException('ID restoran tidak valid.');
      }
      final loadedStore = await api.getStoreDetail(targetId!);
      if (!mounted || !_session.current) return;
      if (loadedStore.id != targetId || loadedStore.storeName.trim().isEmpty) {
        throw CustomerApiException('Detail restoran tidak sesuai.');
      }
      setState(() {
        _store = loadedStore;
        _menus = loadedStore.menus.where((m) => m.storeId == targetId).toList();
        _isLoadingLive = false;
        _error = null;
      });
      widget.onStoreLoaded?.call(loadedStore);
      unawaited(_syncStoreFavoriteState());
      if (OrderLocation.validPoint(loadedStore.lat, loadedStore.lng)) {
        unawaited(_resolveStoreDistance(loadedStore.lat, loadedStore.lng));
      }
    } catch (error) {
      if (!mounted || !_session.current) return;
      setState(() {
        _error = error is CustomerApiException
            ? error.message
            : 'Periksa koneksi Anda.';
        _isLoadingLive = false;
      });
    }
  }

  Future<void> _resolveStoreDistance(double lat, double lng) async {
    final userPos = await OsmNominatimService.tryGetKnownUserPosition();
    if (userPos == null || !mounted) return;
    final km = const Distance().as(
      LengthUnit.Kilometer,
      userPos,
      LatLng(lat, lng),
    );
    setState(() {
      _distanceLabel = km < 1.0
          ? '${(km * 1000).round()} m garis lurus'
          : '${km.toStringAsFixed(1)} km garis lurus';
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
                  const CheckoutAvailabilityNotice(
                    service: CheckoutService.food,
                  ),
                  if (isFallback)
                    RestaurantFallbackContent(
                      restaurantName: widget.restaurantName,
                      onOpenCustomization: widget.onOpenCustomization,
                    )
                  else
                    _buildLiveContent(displayTitle),
                ],
              ),
            ),
          ),
          if (widget.cartQuantity > 0)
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
                    onTap: isFallback || _store != null
                        ? widget.onGoToCheckout
                        : null,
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
    if (_isLoadingLive) return const Center(child: CircularProgressIndicator());
    if (store == null) {
      return Column(
        children: [
          Text('Gagal memuat restoran. ${_error ?? ''}'),
          TextButton(
            onPressed: _loadLiveStoreDetail,
            child: const Text('Coba lagi'),
          ),
        ],
      );
    }
    final bannerPath = store.bannerUrl;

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
              fallbackIcon: Icons.storefront_outlined,
              width: double.infinity,
              height: 168,
              fit: BoxFit.cover,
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
        if (_menus.isEmpty)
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
              storeOpen: store.isOpen,
              formattedPrice: menu.price > 0
                  ? _formatRupiah(menu.price)
                  : 'Harga tidak tersedia',
              onAddTap: () {
                final menuMap = <String, dynamic>{
                  'menuId': menu.id,
                  'storeId': store.id,
                  'store': store,
                  'title': menu.name,
                  'desc': menu.description,
                  'price': _formatRupiah(menu.price),
                  'priceInt': menu.price,
                  'image': menu.coverImageUrl,
                  'galleryImageUrls': menu.galleryImageUrls,
                  'resto': displayTitle,
                  'category': menu.category,
                  'customizationJson': menu.customizationJson,
                  'storeLat': store.lat,
                  'storeLng': store.lng,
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
