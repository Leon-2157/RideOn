import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/features/home/presentation/modules/services_header/service_item_model.dart';
import 'package:rideon/features/home/presentation/modules/services_header/services_header_logic.dart';

import 'global_search_tiles.dart';

class GlobalSearchEmptyDiscovery extends StatelessWidget {
  final List<String> popularKeywords;
  final List<Map<String, dynamic>> savedAddresses;
  final ValueChanged<String> onApplyKeyword;
  final ValueChanged<ServiceItemModel> onOpenService;
  final ValueChanged<Map<String, dynamic>> onOpenSavedAddress;

  const GlobalSearchEmptyDiscovery({
    super.key,
    required this.popularKeywords,
    required this.savedAddresses,
    required this.onApplyKeyword,
    required this.onOpenService,
    required this.onOpenSavedAddress,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        GlobalSearchTiles.buildSectionTitle(
          'Saran pencarian',
          Icons.trending_up_rounded,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: popularKeywords.map((kw) {
            return GestureDetector(
              onTap: () => onApplyKeyword(kw),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2DCFE)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.search_rounded,
                      size: 14,
                      color: Color(0xFF6B48FC),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      kw,
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 22),
        GlobalSearchTiles.buildSectionTitle(
          'Akses Cepat Layanan',
          Icons.bolt_rounded,
        ),
        const SizedBox(height: 10),
        ...ServicesHeaderLogic.defaultServices.map(
          (s) => GlobalSearchTiles.buildServiceTile(
            s,
            onTap: () => onOpenService(s),
          ),
        ),
        if (savedAddresses.isNotEmpty) ...[
          const SizedBox(height: 20),
          GlobalSearchTiles.buildSectionTitle(
            'Tujuan Cepat dari Alamat Tersimpan',
            Icons.bookmark_rounded,
          ),
          const SizedBox(height: 8),
          ...savedAddresses.map(
            (addr) => GlobalSearchTiles.buildSavedAddressTile(
              addr,
              onTap: () => onOpenSavedAddress(addr),
            ),
          ),
        ],
      ],
    );
  }
}

class GlobalSearchNoResults extends StatelessWidget {
  final String query;
  final String rawText;
  final VoidCallback? onOpenFlexRide;

  const GlobalSearchNoResults({
    super.key,
    required this.query,
    required this.rawText,
    required this.onOpenFlexRide,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: const Color(0xFFEDE8FF),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 34,
                color: Color(0xFF6B48FC),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Tidak ditemukan hasil untuk "$query"',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Coba ketik nama makanan (Bakso, Nasi Goreng), nama jalan/tempat tujuan, layanan (FlexRide), atau Promo.',
              textAlign: TextAlign.center,
              style: GoogleFonts.roboto(
                fontSize: 12,
                color: const Color(0xFF6B6680),
              ),
            ),
            const SizedBox(height: 16),
            if (onOpenFlexRide != null)
              ElevatedButton.icon(
                onPressed: onOpenFlexRide,
                icon: const Icon(Icons.two_wheeler_rounded, size: 18),
                label: Text(
                  'Cari Rute FlexRide ke "$rawText"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6B48FC),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
