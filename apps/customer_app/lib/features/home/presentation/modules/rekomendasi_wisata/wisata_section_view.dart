import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/catalog_load_error.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/services/customer_api_service.dart';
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

  const RekomendasiWisataSection({super.key, this.items, this.onWisataTap});

  @override
  State<RekomendasiWisataSection> createState() =>
      _RekomendasiWisataSectionState();
}

class _RekomendasiWisataSectionState extends State<RekomendasiWisataSection> {
  late List<WisataItemModel> _items;
  bool _isLoading = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.items != null) {
      _items = List<WisataItemModel>.from(widget.items!);
    } else if (CustomerApiService.enableLocalFallback) {
      _items = List<WisataItemModel>.from(WisataSectionLogic.defaultWisata);
    } else {
      _items = [];
      _isLoading = true;
      _loadLiveTourism();
    }
  }

  Future<void> _loadLiveTourism() async {
    if (widget.items != null || CustomerApiService.enableLocalFallback) return;
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      final destinations = await CustomerApiService().getTourismDestinations();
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
      setState(() {
        _isLoading = false;
        _loadFailed = true;
      });
    }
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
                    const Icon(
                      Icons.place_rounded,
                      size: 10,
                      color: Color(0xFF17152B),
                    ),
                    Transform.translate(
                      offset: const Offset(-3, 0),
                      child: const Icon(
                        Icons.place_rounded,
                        size: 11,
                        color: Color(0xFF17152B),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(-6, 0),
                      child: const Icon(
                        Icons.place_rounded,
                        size: 10,
                        color: Color(0xFF17152B),
                      ),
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
        else if (_loadFailed)
          CatalogLoadError(
            message: 'Rekomendasi wisata gagal dimuat.',
            onRetry: _loadLiveTourism,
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
