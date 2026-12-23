import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/flexfood/data/flexfood_catalog.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_item_model.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_logic.dart';
import 'package:rideon/features/home/presentation/modules/global_search/global_search_empty_views.dart';
import 'package:rideon/features/home/presentation/modules/global_search/global_search_tiles.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_item_model.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_section_logic.dart';
import 'package:rideon/features/home/presentation/modules/services_header/service_item_model.dart';
import 'package:rideon/features/home/presentation/modules/services_header/services_header_logic.dart';
import 'package:rideon/features/home/presentation/pages/promo_detail_screen.dart';
import 'package:rideon/features/home/presentation/pages/wisata_detail_screen.dart';

/// Kategori filter hasil pencarian global di Beranda.
enum SearchFilterTab {
  semua('Semua'),
  makanan('Makanan'),
  minuman('Minuman'),
  cemilan('Cemilan'),
  restoran('Restoran'),
  tujuan('Tujuan'),
  layanan('Layanan'),
  promo('Promo');

  final String label;
  const SearchFilterTab(this.label);
}

/// Halaman Pencarian Global Customer App (`Cari makanan, tujuan, layanan...`).
class GlobalSearchScreen extends StatefulWidget {
  final OsmNominatimService? nominatimService;
  final String initialQuery;
  final bool autofocus;

  const GlobalSearchScreen({
    super.key,
    this.nominatimService,
    this.initialQuery = '',
    this.autofocus = true,
  });

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );
  late final OsmNominatimService _nominatim =
      widget.nominatimService ?? OsmNominatimService.instance;

  SearchFilterTab _selectedTab = SearchFilterTab.semua;
  Timer? _debounceTimer;
  int _searchGeneration = 0;
  int _menuGeneration = 0;
  int _contextGeneration = 0;
  Timer? _menuTimer;
  final _loading = <String>{};
  final _failed = <String>{};
  static const _menusSource = 'menu';

  String? get _menuCategory => switch (_selectedTab) {
    SearchFilterTab.makanan ||
    SearchFilterTab.minuman ||
    SearchFilterTab.cemilan => _selectedTab.label,
    _ => null,
  };
  bool get _showMenuSource =>
      _selectedTab == SearchFilterTab.semua || _menuCategory != null;

  Iterable<String> get _visibleSources => switch (_selectedTab) {
    SearchFilterTab.semua => const [
      'menu',
      'restoran',
      'alamat',
      'wisata',
      'promo',
    ],
    SearchFilterTab.makanan ||
    SearchFilterTab.minuman ||
    SearchFilterTab.cemilan => const ['menu'],
    SearchFilterTab.restoran => const ['restoran'],
    SearchFilterTab.tujuan => const ['alamat', 'wisata', 'tempat daring'],
    SearchFilterTab.promo => const ['promo'],
    SearchFilterTab.layanan => const [],
  };
  bool _isLoadingOsm = false;
  List<OsmPlaceResult> _osmResults = const [];
  List<Map<String, dynamic>> _savedAddresses = const [];

  List<Map<String, dynamic>> _allFoods = CustomerApiService.enableLocalFallback
      ? FlexFoodCatalog.createAllFoodItems()
      : [];
  List<Map<String, dynamic>> _allRestaurants =
      CustomerApiService.enableLocalFallback
      ? List<Map<String, dynamic>>.from(FlexFoodCatalog.popularRestaurants)
      : [];
  List<PromoItemModel> _allPromos = CustomerApiService.enableLocalFallback
      ? List<PromoItemModel>.from(PromoLogic.defaultPromos)
      : [];
  List<WisataItemModel> _allWisata = CustomerApiService.enableLocalFallback
      ? List<WisataItemModel>.from(WisataSectionLogic.defaultWisata)
      : [];

  static const List<String> _popularKeywords = [
    'Bakso',
    'Nasi Goreng',
    'Kebab',
    'FlexRide',
    'Gratis Ongkir',
    'Rinjani',
    'Pasar',
    'Masjid',
  ];

  static const Map<String, List<String>> _serviceKeywords = {
    'flexride': [
      'flexride',
      'ride',
      'ojek',
      'motor',
      'mobil',
      'antar',
      'jemput',
      'perjalanan',
      'transportasi',
    ],
    'flexfood': [
      'flexfood',
      'food',
      'makan',
      'makanan',
      'minuman',
      'resto',
      'restoran',
      'kuliner',
      'lapar',
    ],
    'flexsend': [
      'flexsend',
      'send',
      'titip',
      'belanja',
      'kirim',
      'paket',
      'kurir',
      'toko',
      'pasar',
    ],
  };

  @override
  void initState() {
    super.initState();
    CustomerApiService().sessionChanges.addListener(_onSessionChanged);
    _loadContextData();
    _scheduleMenuSearch(_searchController.text.trim());
  }

  void _onSessionChanged() {
    _savedAddresses = const [];
    _searchController.clear();
    _onQueryChanged('');
    _loadContextData();
  }

  Future<void> _loadContextData() async {
    final api = CustomerApiService();
    final generation = ++_contextGeneration;
    final demo = CustomerApiService.enableLocalFallback;
    Future<void> load(
      String source,
      Future<VoidCallback> Function() fetch,
    ) async {
      setState(() {
        _loading.add(source);
        _failed.remove(source);
      });
      try {
        final publish = await fetch();
        if (!mounted || generation != _contextGeneration) return;
        setState(publish);
      } catch (_) {
        if (mounted && generation == _contextGeneration) {
          setState(() => _failed.add(source));
        }
      } finally {
        if (mounted && generation == _contextGeneration) {
          setState(() => _loading.remove(source));
        }
      }
    }

    await Future.wait([
      load('alamat', () async {
        await api.getToken();
        final saved = api.hasSession
            ? (await api.getSavedAddresses()).map((a) => a.toJson()).toList()
            : <Map<String, dynamic>>[];
        return () => _savedAddresses = saved;
      }),
      if (!demo) ...[
        load('restoran', () async {
          final stores = await api.getStores();
          return () => _allRestaurants = stores
              .map(
                (st) => <String, dynamic>{
                  'storeId': st.id,
                  'name': st.storeName,
                  'category': st.category,
                  'rating': st.ratingLabel,
                  'image': st.logoUrl.isNotEmpty ? st.logoUrl : st.bannerUrl,
                  'tag': st.statusLabel,
                  'badge': st.statusLabel,
                },
              )
              .toList();
        }),
        load('promo', () async {
          final promos = await api.getPromotions();
          return () => _allPromos = promos
              .where((p) => p.isActive)
              .map(PromoItemModel.fromPromotion)
              .toList();
        }),
        load('wisata', () async {
          final tourism = await api.getTourismDestinations();
          return () => _allWisata = tourism
              .where((d) => d.isActive)
              .map(WisataItemModel.fromDestination)
              .toList();
        }),
      ],
    ]);
  }

  void _scheduleMenuSearch(String query) {
    if (CustomerApiService.enableLocalFallback) return;
    _menuTimer?.cancel();
    final generation = ++_menuGeneration;
    final category = _menuCategory;
    final search = query.isNotEmpty && _showMenuSource;
    setState(() {
      _allFoods = [];
      _failed.remove(_menusSource);
      if (search) {
        _loading.add(_menusSource);
      } else {
        _loading.remove(_menusSource);
      }
    });
    if (!search) return;
    _menuTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final menus = await CustomerApiService().getPublicMenus(
          query: query,
          category: category,
        );
        if (!mounted || generation != _menuGeneration) return;
        setState(
          () => _allFoods = menus.map((m) {
            final formatted = m.price.toString().replaceAllMapped(
              RegExp(r'(\d)(?=(\d{3})+$)'),
              (x) => '${x[1]}.',
            );
            return <String, dynamic>{
              'menuId': m.id,
              'storeId': m.storeId,
              'title': m.name,
              'desc': m.description,
              'price': m.price > 0 ? 'Rp $formatted' : 'Harga tidak tersedia',
              'priceInt': m.price,
              'image': m.cardImageUrl,
              'galleryImageUrls': m.galleryImageUrls,
              'resto': m.storeName,
              'category': m.category,
              'customizationJson': m.customizationJson,
              'stock': m.stock,
              'storeAddress': m.storeAddress,
              'storeLat': m.storeLat,
              'storeLng': m.storeLng,
              'unavailable': !m.canOrder,
            };
          }).toList(),
        );
      } catch (_) {
        if (mounted && generation == _menuGeneration) {
          setState(() => _failed.add(_menusSource));
        }
      } finally {
        if (mounted && generation == _menuGeneration) {
          setState(() => _loading.remove(_menusSource));
        }
      }
    });
  }

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_onSessionChanged);
    _menuTimer?.cancel();
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String raw) {
    if (raw.trim().isEmpty) _selectedTab = SearchFilterTab.semua;
    _scheduleOsmSearch(raw.trim());
    _scheduleMenuSearch(raw.trim());
  }

  void _applyKeyword(String keyword) {
    _selectedTab = SearchFilterTab.semua;
    _searchController.text = keyword;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: keyword.length),
    );
    _onQueryChanged(keyword);
  }

  void _scheduleOsmSearch(String query) {
    _debounceTimer?.cancel();
    final gen = ++_searchGeneration;
    _failed.remove('tempat daring');

    if (_selectedTab != SearchFilterTab.tujuan ||
        query.length < 2 ||
        !_nominatim.available) {
      setState(() {
        _isLoadingOsm = false;
        _osmResults = const [];
      });
      return;
    }

    setState(() {
      _isLoadingOsm = true;
      _osmResults = const [];
    });

    _debounceTimer = Timer(const Duration(milliseconds: 450), () async {
      try {
        final results = await _nominatim.searchPlaces(query, limit: 8);
        if (!mounted || gen != _searchGeneration) return;
        setState(() => _osmResults = results);
      } catch (_) {
        if (mounted && gen == _searchGeneration) {
          setState(() => _failed.add('tempat daring'));
        }
      } finally {
        if (mounted && gen == _searchGeneration) {
          setState(() => _isLoadingOsm = false);
        }
      }
    });
  }

  bool _matchesQuery(String text, String q) =>
      q.isNotEmpty && text.toLowerCase().contains(q);

  bool _isPrefixMatch(String text, String q) {
    final words = text.toLowerCase().split(RegExp(r'[\s,\.-]+'));
    return words.any((w) => w.startsWith(q));
  }

  List<ServiceItemModel> _searchServices(String q) {
    if (q.isEmpty) return const [];
    final matches = ServicesHeaderLogic.defaultServices.where((service) {
      final titleMatch = service.title.toLowerCase().contains(q);
      final aliases = _serviceKeywords[service.routeKey] ?? const [];
      final aliasMatch = aliases.any((k) => k.contains(q) || q.contains(k));
      return titleMatch || aliasMatch;
    }).toList();

    matches.sort((a, b) {
      final aPref = _isPrefixMatch(a.title, q) ? 0 : 1;
      final bPref = _isPrefixMatch(b.title, q) ? 0 : 1;
      return aPref.compareTo(bPref);
    });
    return matches;
  }

  List<Map<String, dynamic>> _searchFoods(String q) {
    final items = CustomerApiService.enableLocalFallback
        ? FlexFoodCatalog.filterFoods(
            _allFoods,
            query: q,
            category: _menuCategory ?? 'Semua',
          )
        : List<Map<String, dynamic>>.of(_allFoods);
    items.sort((a, b) {
      final aPref = _isPrefixMatch(a['title'] as String? ?? '', q) ? 0 : 1;
      final bPref = _isPrefixMatch(b['title'] as String? ?? '', q) ? 0 : 1;
      return aPref.compareTo(bPref);
    });
    return items;
  }

  List<Map<String, dynamic>> _searchRestaurants(String q) {
    final restos = FlexFoodCatalog.filterRestaurants(_allRestaurants, query: q);
    restos.sort((a, b) {
      final aPref = _isPrefixMatch(a['name'] as String? ?? '', q) ? 0 : 1;
      final bPref = _isPrefixMatch(b['name'] as String? ?? '', q) ? 0 : 1;
      return aPref.compareTo(bPref);
    });
    return restos;
  }

  List<WisataItemModel> _searchWisata(String q) {
    if (q.isEmpty) return const [];
    return _allWisata.where((w) {
      return _matchesQuery(w.title, q) ||
          _matchesQuery(w.description, q) ||
          _matchesQuery(w.locationLabel, q) ||
          'wisata'.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _searchSavedAddresses(String q) {
    if (q.isEmpty) return const [];
    return _savedAddresses.where((addr) {
      final label = addr['label'] as String? ?? '';
      final address = addr['address'] as String? ?? '';
      return _matchesQuery(label, q) || _matchesQuery(address, q);
    }).toList();
  }

  List<PromoItemModel> _searchPromos(String q) {
    if (q.isEmpty) return const [];
    final bool genericPromoQuery =
        'promo'.contains(q) || 'diskon'.contains(q) || 'voucher'.contains(q);
    return _allPromos.where((p) {
      if (genericPromoQuery) return true;
      final title = p.title ?? '';
      final code = p.voucherCode ?? '';
      return _matchesQuery(title, q) ||
          _matchesQuery(code, q) ||
          _matchesQuery(p.storeName, q);
    }).toList();
  }

  void _openServiceByKey(String routeKey) {
    final Widget target = switch (routeKey) {
      'flexride' => const FlexRideScreen(),
      'flexfood' => const FlexFoodScreen(),
      _ => const FlexSendScreen(),
    };
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => target));
  }

  void _openDestinationInFlexRide(
    String destination, {
    double? lat,
    double? lng,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FlexRideScreen(
          initialDestination: destination,
          initialDropoffLat: lat,
          initialDropoffLng: lng,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final bool isEmptyQuery = query.isEmpty;

    final matchedServices = _searchServices(query);
    final matchedFoods = _searchFoods(query);
    final matchedRestaurants = _searchRestaurants(query);
    final matchedSaved = _searchSavedAddresses(query);
    final matchedWisata = _searchWisata(query);
    final matchedPromos = _searchPromos(query);

    final bool showServices =
        !isEmptyQuery &&
        (_selectedTab == SearchFilterTab.semua ||
            _selectedTab == SearchFilterTab.layanan) &&
        matchedServices.isNotEmpty;
    final bool showFoods =
        !isEmptyQuery && _showMenuSource && matchedFoods.isNotEmpty;
    final bool showRestos =
        !isEmptyQuery &&
        (_selectedTab == SearchFilterTab.semua ||
            _selectedTab == SearchFilterTab.restoran) &&
        matchedRestaurants.isNotEmpty;
    final bool showDestinationSection =
        !isEmptyQuery &&
        (_selectedTab == SearchFilterTab.semua ||
            _selectedTab == SearchFilterTab.tujuan) &&
        (matchedSaved.isNotEmpty ||
            matchedWisata.isNotEmpty ||
            _osmResults.isNotEmpty ||
            (_isLoadingOsm && query.length >= 2));
    final bool showPromos =
        !isEmptyQuery &&
        (_selectedTab == SearchFilterTab.semua ||
            _selectedTab == SearchFilterTab.promo) &&
        matchedPromos.isNotEmpty;

    final bool hasAnyResult =
        showServices ||
        showFoods ||
        showRestos ||
        showDestinationSection ||
        showPromos;

    final failed = _visibleSources.where(_failed.contains).toList();
    final loading = !isEmptyQuery && _visibleSources.any(_loading.contains);
    return Scaffold(
      backgroundColor: const Color(0xFFF9F8FD),
      body: Column(
        children: [
          _buildHeader(isEmptyQuery),
          if (loading) const LinearProgressIndicator(),
          if (failed.isNotEmpty)
            CatalogLoadError(
              message: 'Gagal memuat ${failed.join(', ')}.',
              onRetry: () {
                _loadContextData();
                _onQueryChanged(_searchController.text);
              },
            ),
          if (_selectedTab == SearchFilterTab.tujuan && !_nominatim.available)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Pencarian tempat daring belum tersedia. Alamat tersimpan dan wisata tetap bisa dicari.',
                textAlign: TextAlign.center,
              ),
            ),
          Expanded(
            child: isEmptyQuery
                ? GlobalSearchEmptyDiscovery(
                    popularKeywords: _popularKeywords,
                    savedAddresses: _savedAddresses,
                    onApplyKeyword: _applyKeyword,
                    onOpenService: (s) => _openServiceByKey(s.routeKey),
                    onOpenSavedAddress: (addr) {
                      final label =
                          addr['label'] as String? ?? 'Alamat Tersimpan';
                      final address = addr['address'] as String? ?? '';
                      _openDestinationInFlexRide(
                        address.isNotEmpty ? address : label,
                        lat: (addr['lat'] as num?)?.toDouble(),
                        lng: (addr['lng'] as num?)?.toDouble(),
                      );
                    },
                  )
                : (!hasAnyResult && (loading || failed.isNotEmpty)
                      ? const SizedBox.shrink()
                      : !hasAnyResult
                      ? GlobalSearchNoResults(
                          query: query,
                          rawText: _searchController.text.trim(),
                          onOpenFlexRide: _selectedTab != SearchFilterTab.tujuan
                              ? null
                              : () => _openDestinationInFlexRide(
                                  _searchController.text.trim(),
                                ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                          children: [
                            if (showServices) ...[
                              GlobalSearchTiles.buildSectionTitle(
                                'Layanan RideOn',
                                Icons.apps_rounded,
                              ),
                              const SizedBox(height: 8),
                              ...matchedServices.map(
                                (s) => GlobalSearchTiles.buildServiceTile(
                                  s,
                                  onTap: () => _openServiceByKey(s.routeKey),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (showFoods) ...[
                              GlobalSearchTiles.buildSectionTitle(
                                'Menu FlexFood',
                                Icons.lunch_dining_rounded,
                              ),
                              const SizedBox(height: 8),
                              ...matchedFoods.map(
                                (food) => GlobalSearchTiles.buildFoodTile(
                                  food,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => FlexFoodScreen(
                                        initialState:
                                            food['unavailable'] == true
                                            ? FlexFoodState.restaurant
                                            : FlexFoodState.grid,
                                        initialStoreId:
                                            food['storeId'] as String?,
                                        initialRestaurantName:
                                            food['resto'] as String?,
                                        initialFood: food['unavailable'] == true
                                            ? null
                                            : food,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (showRestos) ...[
                              GlobalSearchTiles.buildSectionTitle(
                                'Restoran Mitra',
                                Icons.storefront_rounded,
                              ),
                              const SizedBox(height: 8),
                              ...matchedRestaurants.map(
                                (resto) =>
                                    GlobalSearchTiles.buildRestaurantTile(
                                      resto,
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => FlexFoodScreen(
                                            initialState:
                                                FlexFoodState.restaurant,
                                            initialStoreId:
                                                resto['storeId'] as String?,
                                            initialRestaurantName:
                                                resto['name'] as String?,
                                          ),
                                        ),
                                      ),
                                    ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (showDestinationSection) ...[
                              GlobalSearchTiles.buildDestinationHeader(
                                isLoadingOsm: _isLoadingOsm,
                              ),
                              const SizedBox(height: 8),
                              ...matchedSaved.map((addr) {
                                final label =
                                    addr['label'] as String? ??
                                    'Alamat Tersimpan';
                                final address =
                                    addr['address'] as String? ?? '';
                                return GlobalSearchTiles.buildSavedAddressTile(
                                  addr,
                                  onTap: () => _openDestinationInFlexRide(
                                    address.isNotEmpty ? address : label,
                                    lat: (addr['lat'] as num?)?.toDouble(),
                                    lng: (addr['lng'] as num?)?.toDouble(),
                                  ),
                                );
                              }),
                              ...matchedWisata.map(
                                (w) => GlobalSearchTiles.buildWisataTile(
                                  w,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          WisataDetailScreen(wisata: w),
                                    ),
                                  ),
                                ),
                              ),
                              ..._osmResults.map(
                                (place) => GlobalSearchTiles.buildOsmTile(
                                  place,
                                  onTap: () => _openDestinationInFlexRide(
                                    place.formattedAddress,
                                    lat: place.lat,
                                    lng: place.lng,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (showPromos) ...[
                              GlobalSearchTiles.buildSectionTitle(
                                'Promo & Voucher',
                                Icons.local_offer_rounded,
                              ),
                              const SizedBox(height: 8),
                              ...matchedPromos.map(
                                (promo) => GlobalSearchTiles.buildPromoTile(
                                  promo,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          PromoDetailScreen(promo: promo),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        )),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isEmptyQuery) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFF9F88FD),
            Color(0xFFBAA7FD),
            Color(0xFFEFEAFF),
            Color(0xFFFFFFFF),
          ],
          stops: [0.0, 0.45, 0.85, 1.0],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 14),
          child: Column(
            children: [
              Row(
                children: [
                  GestureDetector(
                    key: const Key('btn_back_global_search'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Color(0xFF17152B),
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(21),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF17152B)
                                .withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF6B48FC),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              key: const Key('input_global_search'),
                              controller: _searchController,
                              autofocus: widget.autofocus,
                              onChanged: _onQueryChanged,
                              textInputAction: TextInputAction.search,
                              style: GoogleFonts.roboto(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF17152B),
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                hintText: 'Cari makanan, tujuan, layanan...',
                                hintStyle: GoogleFonts.roboto(
                                  fontSize: 12.5,
                                  color: const Color(0xFF9E9AA8),
                                ),
                              ),
                            ),
                          ),
                          if (_searchController.text.isNotEmpty)
                            GestureDetector(
                              key: const Key('btn_clear_global_search'),
                              onTap: () {
                                _searchController.clear();
                                _onQueryChanged('');
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Color(0xFF8E88A8),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (!isEmptyQuery) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 32,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tab in SearchFilterTab.values)
                          Builder(
                            builder: (context) {
                              final selected = _selectedTab == tab;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: GestureDetector(
                                  key: ValueKey('global_filter_${tab.name}'),
                                  onTap: () {
                                    if (_selectedTab == tab) return;
                                    _selectedTab = tab;
                                    _onQueryChanged(_searchController.text);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? const Color(0xFF17152B)
                                          : Colors.white.withValues(
                                              alpha: 0.85,
                                            ),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: selected
                                            ? const Color(0xFF17152B)
                                            : const Color(0xFFDAD2FE),
                                      ),
                                    ),
                                    child: Text(
                                      tab.label,
                                      style: GoogleFonts.poppins(
                                        fontSize: 11,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: selected
                                            ? Colors.white
                                            : const Color(0xFF17152B),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
