import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/home/presentation/pages/wisata_detail_screen.dart';
import 'wisata_card_item.dart';
import 'wisata_item_model.dart';
import 'wisata_section_logic.dart';

export 'wisata_card_item.dart';
export 'wisata_item_model.dart';
export 'wisata_section_logic.dart';

/// Section "Rekomendasi Wisata" (Temuan A3).
class RekomendasiWisataSection extends StatefulWidget {
  final List<WisataItemModel>? items;
  final Function(WisataItemModel wisata)? onWisataTap;

  const RekomendasiWisataSection({
    super.key,
    this.items,
    this.onWisataTap,
  });

  @override
  State<RekomendasiWisataSection> createState() =>
      _RekomendasiWisataSectionState();
}

class _RekomendasiWisataSectionState extends State<RekomendasiWisataSection> {
  static const List<Map<String, String>> _quickChips = [
    {'label': 'Terdekat', 'query': ''},
    {'label': 'Pantai', 'query': 'pantai'},
    {'label': 'Gunung', 'query': 'gunung'},
    {'label': 'Taman', 'query': 'taman'},
    {'label': 'Religi', 'query': 'masjid'},
  ];

  late List<WisataItemModel> _items;
  bool _isLoading = false;
  double? _userLat;
  double? _userLng;
  String _activeQuery = '';
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (widget.items != null) {
      _items = List<WisataItemModel>.from(widget.items!);
    } else if (CustomerApiService.enableLocalFallback) {
      _items = List<WisataItemModel>.from(WisataSectionLogic.defaultWisata);
    } else {
      final cached = CustomerApiService().cachedTourismDestinations;
      if (cached != null) {
        _items = cached
            .where((d) => d.isActive)
            .map(WisataItemModel.fromDestination)
            .toList();
        _isLoading = false;
      } else {
        _items = [];
        _isLoading = true;
      }
      _loadLiveTourism();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _ensureUserLocation() async {
    if (_userLat != null && _userLng != null) return;
    try {
      final pos = await OsmNominatimService.requestAndGetUserPosition();
      if (pos != null) {
        _userLat = pos.latitude;
        _userLng = pos.longitude;
        return;
      }
    } catch (_) {}
    try {
      final addrs = await OsmNominatimService.loadSavedAddresses();
      if (addrs.isNotEmpty) {
        final chosen = addrs.firstWhere(
          (a) => a['is_default'] == true,
          orElse: () => addrs.first,
        );
        final lat = (chosen['lat'] as num?)?.toDouble();
        final lng = (chosen['lng'] as num?)?.toDouble();
        if (lat != null && lng != null && (lat != 0 || lng != 0)) {
          _userLat = lat;
          _userLng = lng;
        }
      }
    } catch (_) {}
  }

  Future<void> _loadLiveTourism({String? query}) async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    final q = (query ?? _activeQuery).trim();
    final hasInitialCache =
        query == null && CustomerApiService().cachedTourismDestinations != null;
    if (mounted && !hasInitialCache && (_items.isEmpty || query != null)) {
      setState(() {
        _activeQuery = q;
        if (_items.isEmpty) _isLoading = true;
      });
    } else {
      _activeQuery = q;
    }
    try {
      if (query != null) {
        await _ensureUserLocation();
      }
      final double queryLat = _userLat ?? 5.1801;
      final double queryLng = _userLng ?? 97.1507;
      List<TourismDestination> destinations = const [];
      try {
        destinations = await CustomerApiService().getNearbyTourism(
          lat: queryLat,
          lng: queryLng,
          query: q,
        );
      } catch (_) {}
      if (destinations.isEmpty) {
        destinations = await CustomerApiService().getTourismDestinations();
      }
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = destinations
            .where((d) => d.isActive)
            .map(WisataItemModel.fromDestination)
            .toList();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _loadLiveTourism(query: val);
    });
  }

  @override
  Widget build(BuildContext context) {
    final displayItems = widget.items ?? _items;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: Row(
            children: [
              Image.asset(
                AppAssets.icWisata,
                width: 14,
                height: 14,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.place_rounded,
                        size: 10, color: Color(0xFF17152B)),
                    Transform.translate(
                      offset: const Offset(-3, 0),
                      child: const Icon(Icons.place_rounded,
                          size: 11, color: Color(0xFF17152B)),
                    ),
                    Transform.translate(
                      offset: const Offset(-6, 0),
                      child: const Icon(Icons.place_rounded,
                          size: 10, color: Color(0xFF17152B)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Rekomendasi wisata',
                style: GoogleFonts.roboto(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
            ],
          ),
        ),
        if (widget.items == null && !CustomerApiService.enableLocalFallback) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Container(
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFF6F4FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFDCD7FF)),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                onSubmitted: (v) => _loadLiveTourism(query: v),
                style: GoogleFonts.roboto(
                  fontSize: 12,
                  color: const Color(0xFF17152B),
                ),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: Color(0xFF6B48FC),
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            _loadLiveTourism(query: '');
                          },
                        )
                      : null,
                  hintText: 'Cari wisata (mis. gunung, pantai, taman)...',
                  hintStyle: GoogleFonts.roboto(
                    fontSize: 11.5,
                    color: const Color(0xFF7B7894),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 32,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _quickChips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final chip = _quickChips[idx];
                final q = chip['query']!;
                final selected =
                    _activeQuery.toLowerCase() == q.toLowerCase();
                return GestureDetector(
                  onTap: () {
                    _searchController.text = q;
                    _loadLiveTourism(query: q);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFFF6F4FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF6B48FC)
                            : const Color(0xFFDCD7FF),
                      ),
                    ),
                    child: Text(
                      chip['label']!,
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : const Color(0xFF4A4763),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF6B48FC),
              ),
            ),
          )
        else if (displayItems.isEmpty)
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
                    Icons.landscape_outlined,
                    color: Color(0xFF6B48FC),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Belum ada rekomendasi wisata saat ini.',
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
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: displayItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (_, index) {
              final wisata = displayItems[index];
              return WisataCardItem(
                item: wisata,
                onTap: () {
                  if (widget.onWisataTap != null) {
                    widget.onWisataTap!(wisata);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WisataDetailScreen(wisata: wisata),
                      ),
                    );
                  }
                },
              );
            },
          ),
      ],
    );
  }
}
