import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import '../modules/active_order_tracker/active_order_tracker_section.dart';
import '../modules/header_banner/header_banner_view.dart';
import '../modules/services_header/services_header_section.dart';
import '../modules/pilihan_terlaris/food_section_view.dart';
import '../modules/cek_promo/promo_section_view.dart';
import '../modules/rekomendasi_wisata/wisata_section_view.dart';
import '../modules/map/home_map.dart';
import 'global_search_screen.dart';
import 'promo_detail_screen.dart';
import 'wisata_detail_screen.dart';

export '../modules/active_order_tracker/active_order_tracker_section.dart';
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
///   3. [HomeMap] - Peta toko dan driver pesanan aktif
///   4. [PilihanTerlarisSection]   — Kartu makanan horizontal ungu
///   5. [CekPromoSection]          — Carousel promo diskon horizontal
///   6. [RekomendasiWisataSection] — Kartu wisata vertikal dengan badge Bestseller
///
/// Logika, data layer, dan widget tampilan detail masing-masing terisolasi rapi
/// dalam folder `presentation/modules/` masing-masing fitur.
class BerandaScreen extends StatefulWidget {
  final VoidCallback? onLoginTap;
  final VoidCallback? onProfileTap;
  final Function(int)? onServiceTap;
  final Function(FoodItemModel)? onFoodTap;
  final Function(FoodItemModel)? onFoodImageTap;
  final VoidCallback? onSearchTap;
  final bool isLoggedIn;
  final bool active;
  final String? userName;
  final String? photoUrl;
  final int? activeServiceIndex;
  final int refreshTick;
  final ValueChanged<CustomerOrder>? onActiveOrderTap;
  final List<CustomerOrder>? initialActiveOrders;
  final Future<List<CustomerOrder>> Function()? activeOrdersLoader;
  final Map<String, DriverLiveCoordinate>? initialDriverCoordinates;
  final bool? useLiveOsmForActiveOrders;

  const BerandaScreen({
    super.key,
    this.onLoginTap,
    this.onProfileTap,
    this.onServiceTap,
    this.onFoodTap,
    this.onFoodImageTap,
    this.onSearchTap,
    this.isLoggedIn = true,
    this.active = true,
    this.userName,
    this.photoUrl,
    this.activeServiceIndex,
    this.refreshTick = 0,
    this.onActiveOrderTap,
    this.initialActiveOrders,
    this.activeOrdersLoader,
    this.initialDriverCoordinates,
    this.useLiveOsmForActiveOrders,
  });

  @override
  State<BerandaScreen> createState() => _BerandaScreenState();
}

class _BerandaScreenState extends State<BerandaScreen> {
  double _statusBarOpacity = 0.0;
  int _localOrderRefreshTick = 0;

  Future<void> _openDefaultOrderTracking(CustomerOrder order) async {
    final svc = order.serviceType.trim().toUpperCase();
    Widget target;
    if (svc == 'FLEX_FOOD') {
      target = FlexFoodScreen(initialActiveOrder: order);
    } else if (svc == 'FLEX_SEND') {
      target = FlexSendScreen(initialActiveOrder: order);
    } else {
      target = FlexRideScreen(initialActiveOrder: order);
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => target),
    );
    if (mounted) {
      setState(() => _localOrderRefreshTick++);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final next = ((n.metrics.pixels - 120) / 80).clamp(0.0, 1.0);
    if ((next - _statusBarOpacity).abs() > 0.05) {
      setState(() => _statusBarOpacity = next);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final overlayStyle = (_statusBarOpacity >= 0.5
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light)
        .copyWith(statusBarColor: Colors.transparent);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: HeaderBannerView(
                    isLoggedIn: widget.isLoggedIn,
                    userName: widget.userName,
                    photoUrl: widget.photoUrl,
                    onLoginTap: widget.onLoginTap,
                    onProfileTap: widget.onProfileTap,
                    onSearchTap: widget.onSearchTap ??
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
                  child: ActiveOrderTrackerSection(
                    isLoggedIn: widget.isLoggedIn,
                    refreshTick: widget.refreshTick + _localOrderRefreshTick,
                    initialActiveOrders: widget.initialActiveOrders,
                    ordersLoader: widget.activeOrdersLoader,
                    initialDriverCoordinates: widget.initialDriverCoordinates,
                    useLiveOsmOverride: widget.useLiveOsmForActiveOrders,
                    onOrderTap: (order) {
                      if (widget.onActiveOrderTap != null) {
                        widget.onActiveOrderTap!(order);
                      } else {
                        _openDefaultOrderTracking(order);
                      }
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: HomeMap(active: widget.active, loggedIn: widget.isLoggedIn),
                ),
                SliverToBoxAdapter(
                  child: PilihanTerlarisSection(
                    onFoodTap: (food) {
                      if (widget.onFoodTap != null) {
                        widget.onFoodTap!(food);
                      } else {
                        widget.onServiceTap?.call(1);
                      }
                    },
                    onFoodImageTap: widget.onFoodImageTap != null
                        ? (food) => widget.onFoodImageTap!(food)
                        : null,
                  ),
                ),
                SliverToBoxAdapter(
                  child: CekPromoSection(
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
          if (topInset > 0 && _statusBarOpacity > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topInset,
              child: IgnorePointer(
                child: ColoredBox(
                  color: AppColors.white.withValues(alpha: _statusBarOpacity),
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }
}
