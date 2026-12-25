import 'package:flutter/material.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';

import '../modules/header_banner/header_banner_view.dart';
import '../modules/services_header/services_header_section.dart';
import '../modules/pilihan_terlaris/food_section_view.dart';
import '../modules/cek_promo/promo_section_view.dart';
import '../modules/rekomendasi_wisata/wisata_section_view.dart';
import 'global_search_screen.dart';
import 'promo_detail_screen.dart';
import 'wisata_detail_screen.dart';

export '../modules/header_banner/header_banner_view.dart';
export '../modules/header_banner/search_bar_widget.dart';
export '../modules/header_banner/header_banner_logic.dart';
export '../modules/services_header/services_header_section.dart';
export '../modules/pilihan_terlaris/food_section_view.dart';
export '../modules/cek_promo/promo_section_view.dart';
export '../modules/rekomendasi_wisata/wisata_section_view.dart';

/// Entry point koordinator halaman Beranda.
///
/// File ini hanya bertindak sebagai orchestrator modular:
///   1. [HeaderBannerView]        — Banner atas, search bar, login / user avatar
///   2. [ServicesHeaderSection]    — Baris layanan FlexRide / FlexFood / FlexSend
///   3. [PilihanTerlarisSection]   — Kartu makanan horizontal ungu
///   4. [CekPromoSection]          — Carousel promo diskon horizontal
///   5. [RekomendasiWisataSection] — Kartu wisata vertikal dengan badge Bestseller
///
/// Logika, data layer, dan widget tampilan detail masing-masing terisolasi rapi
/// dalam folder `presentation/modules/` masing-masing fitur.
class BerandaScreen extends StatefulWidget {
  final VoidCallback? onLoginTap;
  final VoidCallback? onProfileTap;
  final Function(int)? onServiceTap;
  final Function(FoodItemModel)? onFoodTap;
  final VoidCallback? onSearchTap;
  final bool isLoggedIn;
  final String? userName;
  final String? photoUrl;
  final int? activeServiceIndex;

  const BerandaScreen({
    super.key,
    this.onLoginTap,
    this.onProfileTap,
    this.onServiceTap,
    this.onFoodTap,
    this.onSearchTap,
    this.isLoggedIn = true,
    this.userName,
    this.photoUrl,
    this.activeServiceIndex,
  });

  @override
  State<BerandaScreen> createState() => _BerandaScreenState();
}

class _BerandaScreenState extends State<BerandaScreen> {
  int _refresh = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppColors.white,
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _refresh++);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: HeaderBannerView(
                key: ValueKey(_refresh),
                isLoggedIn: widget.isLoggedIn,
                userName: widget.userName,
                photoUrl: widget.photoUrl,
                onLoginTap: widget.onLoginTap,
                onProfileTap: widget.onProfileTap,
                onSearchTap:
                    widget.onSearchTap ??
                    () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const GlobalSearchScreen(),
                        ),
                      );
                    },
                activeServiceIndex: widget.activeServiceIndex,
                onServiceTap: widget.onServiceTap,
              ),
            ),
            SliverToBoxAdapter(
              child: CheckoutAvailabilityNotice(key: ValueKey(_refresh)),
            ),
            SliverToBoxAdapter(
              child: PilihanTerlarisSection(
                key: ValueKey(_refresh),
                onFoodTap: (food) {
                  if (widget.onFoodTap != null) {
                    widget.onFoodTap!(food);
                  } else {
                    widget.onServiceTap?.call(1);
                  }
                },
              ),
            ),
            SliverToBoxAdapter(
              child: CekPromoSection(
                key: ValueKey(_refresh),
                onPromoTap: (promo) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PromoDetailScreen(promo: promo),
                    ),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: RekomendasiWisataSection(
                key: ValueKey(_refresh),
                onWisataTap: (wisata) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WisataDetailScreen(wisata: wisata),
                    ),
                  );
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }
}
