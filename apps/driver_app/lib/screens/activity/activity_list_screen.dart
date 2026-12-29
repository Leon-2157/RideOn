import 'dart:async';
import 'package:flutter/material.dart';
import '../../constants/app_colors.dart';
import '../../models/order_model.dart';
import '../../services/driver_api_service.dart';
import '../chat/chat_history_screen.dart';
import '../radar/radar_flex_food_screen.dart';
import '../radar/radar_flex_send_screen.dart';
import '../radar/radar_screen.dart';
import '../wallet/wallet_screen.dart';
import 'activity_food_detail_screen.dart';
import 'activity_ride_detail_screen.dart';
import 'activity_shopping_detail_screen.dart';

/// Model Item Aktivitas Pesanan Driver
class DriverActivityItem {
  final String id;
  final String orderId;
  final String title;
  final String subtitle;
  final String category; // 'FLEXFOOD', 'FLEXRIDE', 'FLEXSEND'
  final String routeSummary;
  final String dateText;
  final String earningText;
  final String statusText;
  final String rawStatus;
  final Color statusBgColor;
  final Color statusTextColor;
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final VoidCallback onTap;

  const DriverActivityItem({
    required this.id,
    required this.orderId,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.routeSummary,
    required this.dateText,
    required this.earningText,
    required this.statusText,
    this.rawStatus = 'COMPLETED',
    this.statusBgColor = const Color(0xFFE8F5E9),
    this.statusTextColor = const Color(0xFF2E7D32),
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.onTap,
  });
}

/// [ActivityListScreen]
/// Layar Riwayat Aktivitas & Pesanan Driver RideOn
/// Memadukan desain spesifikasi Figma (HalamanAktivitas) dengan struktur riwayat transaksi
/// aplikasi driver profesional (Filter kategori, rincian rute, status selesai, pendapatan bersih).
class ActivityListScreen extends StatefulWidget {
  final int initialTabIndex;
  final ValueChanged<int>? onTabSelected;

  const ActivityListScreen({
    super.key,
    this.initialTabIndex = 1, // Default tab: Aktivitas (index 1)
    this.onTabSelected,
  });

  @override
  State<ActivityListScreen> createState() => _ActivityListScreenState();
}

class _ActivityListScreenState extends State<ActivityListScreen> {
  late int _currentTabIndex;
  String _selectedCategory = 'ALL'; // 'ALL', 'FLEXFOOD', 'FLEXRIDE', 'FLEXSEND'
  List<DriverActivityItem> _liveItems = [];
  String? _liveTotalText;
  int _completedCount = 0;
  int _activeCount = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _currentTabIndex = widget.initialTabIndex;
    _loadHistoryFromApi();
    if (DriverApiService().hasSession) {
      _refreshTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _loadHistoryFromApi(),
      );
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadHistoryFromApi() async {
    if (!DriverApiService().hasSession) return;
    final driverId = await DriverApiService().getSavedDriverId();
    if (driverId == null || driverId.isEmpty) return;
    try {
      final orders = await DriverApiService().getDriverHistoryOrders(driverId);
      if (!mounted) return;
      final sorted = List<OrderModel>.from(orders)
        ..sort((a, b) {
          final aActive = !a.isCompleted && !a.isCancelled;
          final bActive = !b.isCompleted && !b.isCancelled;
          if (aActive != bActive) return aActive ? -1 : 1;
          return b.createdAt.compareTo(a.createdAt);
        });
      final mapped = sorted.map(_mapOrderToActivity).toList();
      final completedOrders = sorted.where((o) => o.isCompleted).toList();
      final activeOrders =
          sorted.where((o) => !o.isCompleted && !o.isCancelled).toList();
      final totalNet = completedOrders.fold<int>(
        0,
        (sum, o) => sum + (o.driverNetEarning > 0 ? o.driverNetEarning : o.deliveryFee),
      );
      setState(() {
        _liveItems = mapped;
        _completedCount = completedOrders.length;
        _activeCount = activeOrders.length;
        _liveTotalText = 'Rp ${_formatNumber(totalNet)}';
      });
    } catch (_) {
      // Keep current items if offline
    }
  }

  String _formatNumber(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  DriverActivityItem _mapOrderToActivity(OrderModel o) {
    final cat = o.isFlexFood
        ? 'FLEXFOOD'
        : o.isFlexSend
            ? 'FLEXSEND'
            : 'FLEXRIDE';
    final title = o.isFlexFood
        ? 'Pesanan Makanan'
        : o.isFlexSend
            ? 'Titip Belanja'
            : 'Antar Penumpang';
    final icon = o.isFlexFood
        ? Icons.fastfood_rounded
        : o.isFlexSend
            ? Icons.shopping_bag_rounded
            : Icons.two_wheeler_rounded;
    final earning = o.driverNetEarning > 0 ? o.driverNetEarning : o.deliveryFee;

    final upperStatus = o.status.toUpperCase();
    String statusText;
    Color statusBg;
    Color statusFg;
    if (o.isCompleted) {
      statusText = 'Selesai';
      statusBg = const Color(0xFFE8F5E9);
      statusFg = const Color(0xFF2E7D32);
    } else if (o.isCancelled) {
      statusText = 'Dibatalkan';
      statusBg = const Color(0xFFFFEBEE);
      statusFg = const Color(0xFFC62828);
    } else if (upperStatus == 'DELIVERED') {
      statusText = 'Menunggu Konfirmasi';
      statusBg = const Color(0xFFFFF8E1);
      statusFg = const Color(0xFFF57F17);
    } else if (upperStatus == 'IN_TRANSIT') {
      statusText = 'Dalam Pengantaran';
      statusBg = const Color(0xFFE3F2FD);
      statusFg = const Color(0xFF1565C0);
    } else if (upperStatus == 'DRIVER_AT_PICKUP') {
      statusText = 'Di Titik Jemput';
      statusBg = const Color(0xFFFFF3E0);
      statusFg = const Color(0xFFE65100);
    } else if (upperStatus == 'DRIVER_ASSIGNED') {
      statusText = 'Sedang Berjalan';
      statusBg = const Color(0xFFEDE7F6);
      statusFg = const Color(0xFF6B48FC);
    } else {
      statusText = 'Diproses';
      statusBg = const Color(0xFFEDE7F6);
      statusFg = const Color(0xFF6B48FC);
    }

    final bool isActiveOrder = !o.isCompleted && !o.isCancelled;
    final earningPrefix = o.isCancelled ? '' : '+';

    return DriverActivityItem(
      id: o.id,
      orderId: o.orderCode.isNotEmpty
          ? o.orderCode
          : '#${o.id.substring(0, o.id.length.clamp(0, 7)).toUpperCase()}',
      title: title,
      subtitle: o.storeName.isNotEmpty ? o.storeName : o.customerName,
      category: cat,
      routeSummary: '${o.pickupAddress} → ${o.deliveryAddress}',
      dateText: o.createdAt,
      earningText: '$earningPrefix' 'Rp ${_formatNumber(earning)}',
      statusText: statusText,
      rawStatus: upperStatus,
      statusBgColor: statusBg,
      statusTextColor: statusFg,
      icon: icon,
      iconColor: const Color(0xFF6B48FC),
      iconBgColor: const Color(0xFFEDE7F6),
      onTap: () {
        if (isActiveOrder) {
          final isDelivering = upperStatus == 'IN_TRANSIT' ||
              upperStatus == 'ON_THE_WAY' ||
              upperStatus == 'PICKED_UP' ||
              upperStatus == 'DELIVERED';
          if (o.isFlexFood) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => RadarFlexFoodScreen(
                  orderId: o.id,
                  liveOrder: o,
                  initialOrderState: isDelivering
                      ? FlexFoodOrderState.delivering
                      : FlexFoodOrderState.pickupPin,
                ),
              ),
            );
            return;
          }
          if (o.isFlexSend) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => RadarFlexSendScreen(
                  orderId: o.id,
                  liveOrder: o,
                  initialOrderState: isDelivering
                      ? FlexSendOrderState.delivering
                      : FlexSendOrderState.shoppingChecklist,
                ),
              ),
            );
            return;
          }
          Navigator.of(context).pushReplacement(
            _createNavBarRoute(const RadarScreen()),
          );
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => o.isFlexFood
                ? const ActivityFoodDetailScreen()
                : o.isFlexSend
                    ? const ActivityShoppingDetailScreen()
                    : const ActivityRideDetailScreen(),
          ),
        );
      },
    );
  }

  void _onBottomNavTapped(int index) {
    if (index == _currentTabIndex) return;

    setState(() {
      _currentTabIndex = index;
    });

    if (widget.onTabSelected != null) {
      widget.onTabSelected!(index);
      return;
    }

    if (index == 0) {
      Navigator.of(context).pushReplacement(
        _createNavBarRoute(const RadarScreen()),
      );
    } else if (index == 2) {
      Navigator.of(context).pushReplacement(
        _createNavBarRoute(const WalletScreen()),
      );
    } else if (index == 3) {
      Navigator.of(context).pushReplacement(
        _createNavBarRoute(const ChatHistoryScreen()),
      );
    }
  }

  PageRouteBuilder<dynamic> _createNavBarRoute(Widget screen) {
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => screen,
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeInOut,
          ),
          child: child,
        );
      },
    );
  }

  List<DriverActivityItem> _getActivityItems() {
    return [
      // 1. Pesanan Makanan (FlexFood)
      DriverActivityItem(
        id: '1',
        orderId: '#12E4S67',
        title: 'Pesanan Makanan',
        subtitle: 'Orderan toko',
        category: 'FLEXFOOD',
        routeSummary: 'Waroeng Bamboe → Jl. Dumai, ARUN (Fikri)',
        dateText: 'Hari ini, 12:45 WIB',
        earningText: '+ Rp 15.000',
        statusText: 'Selesai',
        icon: Icons.fastfood_rounded,
        iconColor: const Color(0xFF6B48FC),
        iconBgColor: const Color(0xFFEDE7F6),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const ActivityFoodDetailScreen(),
            ),
          );
        },
      ),

      // 2. Antar Penumpang (FlexRide)
      DriverActivityItem(
        id: '2',
        orderId: '#12E4S67',
        title: 'Antar penumpang',
        subtitle: 'Ojek',
        category: 'FLEXRIDE',
        routeSummary: 'Titik Jemput → Tujuan Pelanggan',
        dateText: 'Hari ini, 11:20 WIB',
        earningText: '+ Rp 35.000',
        statusText: 'Selesai',
        icon: Icons.two_wheeler_rounded,
        iconColor: const Color(0xFF6B48FC),
        iconBgColor: const Color(0xFFEDE7F6),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const ActivityRideDetailScreen(),
            ),
          );
        },
      ),

      // 3. Titip Belanja (FlexSend Manual)
      DriverActivityItem(
        id: '3',
        orderId: '#12E4S67',
        title: 'Titip Belanja',
        subtitle: 'Titip Belanja',
        category: 'FLEXSEND',
        routeSummary: 'Pasar Pagi Batuphat & Apotik → Jl. Lauser (Gufran)',
        dateText: 'Hari ini, 09:15 WIB',
        earningText: '+ Rp 183.000',
        statusText: 'Selesai',
        icon: Icons.shopping_bag_rounded,
        iconColor: const Color(0xFF6B48FC),
        iconBgColor: const Color(0xFFEDE7F6),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const ActivityShoppingDetailScreen(),
            ),
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final allItems = _liveItems;
    final filteredItems = _selectedCategory == 'ALL'
        ? allItems
        : allItems.where((item) => item.category == _selectedCategory).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FC),
      body: Column(
        children: [
          // Header Bar dengan Curved Gradient Sesuai Figma
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF8B68FC),
                  Color(0xFFB4A1FF),
                  Color(0xFFEBE6FE),
                ],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  children: [
                    Center(
                      child: Text(
                        'Aktivitas',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.dark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Ringkasan Pendapatan & Order Hari Ini
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF6B48FC).withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_circle_outline_rounded,
                                    color: Color(0xFF6B48FC),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Hari Ini',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF7A7593),
                                        ),
                                      ),
                                      Text(
                                        _activeCount > 0
                                            ? '$_completedCount Selesai • $_activeCount Berjalan'
                                            : '$_completedCount Pesanan Selesai',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.dark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'Total Hasil',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF7A7593),
                                ),
                              ),
                              Text(
                                _liveTotalText ?? 'Rp 0',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF00A838),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Bar Filter Kategori (Semua, FlexFood, FlexRide, FlexSend)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildFilterChip('Semua (${allItems.length})', 'ALL'),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'FlexFood (${allItems.where((i) => i.category == 'FLEXFOOD').length})',
                    'FLEXFOOD',
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'FlexRide (${allItems.where((i) => i.category == 'FLEXRIDE').length})',
                    'FLEXRIDE',
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'FlexSend (${allItems.where((i) => i.category == 'FLEXSEND').length})',
                    'FLEXSEND',
                  ),
                ],
              ),
            ),
          ),

          // Daftar Kartu Aktivitas Driver
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadHistoryFromApi,
              color: const Color(0xFF6B48FC),
              child: filteredItems.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.45,
                          child: _buildEmptyState(),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      itemCount: filteredItems.length,
                      itemBuilder: (context, index) {
                        final item = filteredItems[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildRichActivityCard(item),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),

      // Bottom Navigation Bar Sesuai Figma
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.dark,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4, left: 12, right: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // 1. Radar
              _buildNavItem(
                index: 0,
                icon: Icons.radar,
                label: 'Radar',
              ),
              // 2. Aktivitas (Active)
              _buildNavItem(
                index: 1,
                icon: Icons.receipt_long_rounded,
                label: 'Aktivitas',
              ),
              // 3. Dompet
              _buildNavItem(
                index: 2,
                icon: Icons.account_balance_wallet_rounded,
                label: 'Dompet',
              ),
              // 4. Chat
              _buildNavItem(
                index: 3,
                icon: Icons.chat_bubble_rounded,
                label: 'chat',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String categoryKey) {
    final bool isSelected = _selectedCategory == categoryKey;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedCategory = categoryKey;
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6B48FC) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF6B48FC) : const Color(0xFFE2E0EE),
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF6B48FC).withValues(alpha: 0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF5A5672),
          ),
        ),
      ),
    );
  }

  Widget _buildRichActivityCard(DriverActivityItem item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFE8E2FF),
            borderRadius: BorderRadius.circular(18),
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
              // Baris Atas: Ikon Layanan, Judul, Subtitle, dan Order ID
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: item.iconBgColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      item.icon,
                      size: 22,
                      color: item.iconColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.dark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF6E6A8A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        item.orderId,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: item.statusBgColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.statusText,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: item.statusTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 12),
              const Divider(height: 1, color: Color(0xFFD6CEFA)),
              const SizedBox(height: 10),

              // Baris Tengah: Ringkasan Rute / Toko & Pelanggan
              Row(
                children: [
                  const Icon(
                    Icons.route_rounded,
                    size: 16,
                    color: Color(0xFF6B48FC),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.routeSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF4A4660),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // Baris Bawah: Waktu & Nominal Pendapatan Driver
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 14,
                          color: Color(0xFF86829D),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            item.dateText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF75718E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    children: [
                      Text(
                        item.earningText,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF00A838),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: Color(0xFF75718E),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFEDE7F6),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                size: 40,
                color: Color(0xFF6B48FC),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Belum Ada Riwayat',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.dark,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Aktivitas pesanan untuk kategori ini belum tersedia.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF7A7593),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final bool isActive = _currentTabIndex == index;
    final Color itemColor =
        isActive ? const Color(0xFFC6BCFF) : AppColors.white.withValues(alpha: 0.6);

    return Expanded(
      child: InkWell(
        onTap: () => _onBottomNavTapped(index),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 24,
                color: itemColor,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: itemColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
