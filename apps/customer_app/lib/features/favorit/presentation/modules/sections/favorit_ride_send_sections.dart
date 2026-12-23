import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/adaptive_scroll_text.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';

import 'favorit_flexfood_section.dart';

class FavoritFlexRideSection extends StatelessWidget {
  final List<Map<String, dynamic>> favoriteRideLocations;

  const FavoritFlexRideSection({
    super.key,
    required this.favoriteRideLocations,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Row(
            children: [
              const Icon(
                Icons.route_rounded,
                size: 16,
                color: Color(0xFF6B48FC),
              ),
              const SizedBox(width: 6),
              Text(
                'Alamat tersimpan untuk FlexRide',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
            ],
          ),
        ),
        if (favoriteRideLocations.isEmpty)
          FavoritEmptyState(
            icon: Icons.route_rounded,
            title: 'Belum ada alamat tersimpan untuk FlexRide',
            subtitle: 'Tambahkan alamat Rumah, Kantor, atau tujuan favoritmu di menu Pengaturan -> Lokasi Anda.',
            ctaLabel: 'Buka FlexRide',
            onCtaTap: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const FlexRideScreen()));
            },
          )
        else
          Transform.translate(
            offset: const Offset(0, -25),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: favoriteRideLocations.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final loc = favoriteRideLocations[index];

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFE8E5F5),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE8FF),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.two_wheeler_rounded,
                                  size: 13,
                                  color: Color(0xFF6B48FC),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  loc['label'] as String,
                                  style: GoogleFonts.poppins(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${loc['estimate']} • ${loc['distance']}',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF2E7D32),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              const SizedBox(height: 2),
                              const Icon(
                                Icons.radio_button_checked_rounded,
                                size: 14,
                                color: Color(0xFF6B48FC),
                              ),
                              Container(
                                width: 1.5,
                                height: 24,
                                color: const Color(0xFFDDD5FE),
                              ),
                              const Icon(
                                Icons.location_on_rounded,
                                size: 14,
                                color: Color(0xFFFF5252),
                              ),
                            ],
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Jemput',
                                  style: GoogleFonts.roboto(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                                AdaptiveScrollText(
                                  loc['pickup'] as String,
                                  maxVisibleLines: 2,
                                  style: GoogleFonts.roboto(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Tujuan',
                                  style: GoogleFonts.roboto(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFFF5252),
                                  ),
                                ),
                                AdaptiveScrollText(
                                  loc['destination'] as String,
                                  maxVisibleLines: 2,
                                  style: GoogleFonts.roboto(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Divider(color: Color(0xFFF0EDFB), height: 1),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.sticky_note_2_rounded,
                            size: 13,
                            color: Color(0xFF8C87A0),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Catatan: ${loc['notes']}',
                              style: GoogleFonts.roboto(
                                fontSize: 10.5,
                                color: const Color(0xFF6B6680),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => FlexRideScreen(
                                    initialState:
                                        CustomerApiService.enableLocalFallback
                                        ? FlexRideState.vehicleSelect
                                        : FlexRideState.inputLocation,
                                    initialPickup:
                                        CustomerApiService.enableLocalFallback
                                        ? loc['pickup'] as String
                                        : null,
                                    initialDestination:
                                        loc['destination'] as String,
                                    initialDropoffLat: (loc['destLat'] as num?)
                                        ?.toDouble(),
                                    initialDropoffLng: (loc['destLng'] as num?)
                                        ?.toDouble(),
                                    initialNote: loc['notes'] as String,
                                    initialVehicle: 'Flex Motor',
                                    initialVehiclePrice:
                                        CustomerApiService.enableLocalFallback
                                        ? 14000
                                        : null,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6B48FC),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Pesan Rute Ini',
                                    style: GoogleFonts.roboto(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class FavoritFlexSendSection extends StatelessWidget {
  final List<Map<String, dynamic>> favoriteSendLocations;

  const FavoritFlexSendSection({
    super.key,
    required this.favoriteSendLocations,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Row(
            children: [
              const Icon(
                Icons.store_mall_directory_rounded,
                size: 16,
                color: Color(0xFF6B48FC),
              ),
              const SizedBox(width: 6),
              Text(
                'Alamat pengantaran FlexSend',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
            ],
          ),
        ),
        if (favoriteSendLocations.isEmpty)
          FavoritEmptyState(
            icon: Icons.store_mall_directory_rounded,
            title: 'Belum ada alamat tersimpan untuk FlexSend',
            subtitle:
                'Simpan alamat pengantaran di menu Pengaturan → Lokasi Anda.',
            ctaLabel: 'Buka FlexSend',
            onCtaTap: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const FlexSendScreen()));
            },
          )
        else
          Transform.translate(
            offset: const Offset(0, -25),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: favoriteSendLocations.length,
              separatorBuilder: (context, index) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final store = favoriteSendLocations[index];

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFE8E5F5),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE8FF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          store['icon'] as IconData,
                          size: 22,
                          color: const Color(0xFF6B48FC),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store['storeName'] as String,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              store['category'] as String,
                              style: GoogleFonts.roboto(
                                fontSize: 11,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${store['address']} • ${store['itemsCount']}',
                              style: GoogleFonts.roboto(
                                fontSize: 10,
                                color: const Color(0xFF6B6680),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const SizedBox(height: 8),
                          GestureDetector(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => FlexSendScreen(
                                    initialDropoffAddress:
                                        store['address'] as String?,
                                    initialDropoffLabel:
                                        store['storeName'] as String?,
                                    initialDropoffLat: (store['lat'] as num?)
                                        ?.toDouble(),
                                    initialDropoffLng: (store['lng'] as num?)
                                        ?.toDouble(),
                                    initialDropoffNotes:
                                        store['notes'] as String?,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6B48FC),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Gunakan alamat',
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
