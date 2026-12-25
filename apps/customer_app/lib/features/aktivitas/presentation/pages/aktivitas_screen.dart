import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import '../../../auth/presentation/pages/login_screen.dart';
import '../modules/activity_card/activity_card_widget.dart';
import 'rangkuman_aktivitas_screen.dart';

export 'rangkuman_aktivitas_screen.dart';

/// Halaman Aktivitas strictly based on Figma node [44:9005]:
/// - Aktivitas.png: List of transaction cards (FlexFood, FlexRide) with dates and prices
/// - Rangkuman Aktivitas.png & rate makanan driver.png: Dedicated full screen receipt & rating
class AktivitasScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final int refreshTick;

  const AktivitasScreen({super.key, this.onBack, this.refreshTick = 0});

  static Future<void> openOrder(
    BuildContext context,
    CustomerOrder order,
  ) async {
    final api = CustomerApiService();
    if (!api.hasSession ||
        order.id.isEmpty ||
        order.customerId != api.cachedUserId) {
      return;
    }
    final generation = api.sessionGeneration;
    final latest = api.latestOrder(order.id);
    if (latest != null &&
        latest.orderVersion > order.orderVersion &&
        latest.supersedes(order)) {
      order = latest;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RangkumanAktivitasScreen(
          activity: _AktivitasScreenState._mapOrderToActivity(order),
          order: order,
          sessionGeneration: generation,
        ),
      ),
    );
  }

  @override
  State<AktivitasScreen> createState() => _AktivitasScreenState();
}

class _AktivitasScreenState extends State<AktivitasScreen> {
  // 0: Semua, 1: FlexRide, 2: FlexFood, 3: FlexSend
  int _selectedFilterIndex = 0;
  bool _isLoadingLive = false;
  bool _loadFailed = false;
  bool _recoveryFailed = false;
  bool _nextFailed = false;
  bool _loadingNext = false;
  bool _expired = false;
  bool _wasSignedIn = false;
  String _scope = 'ALL';
  String? _nextCursor;
  int _request = 0;
  String? get _service =>
      const [null, 'FLEX_RIDE', 'FLEX_FOOD', 'FLEX_SEND'][_selectedFilterIndex];
  late List<Map<String, dynamic>> _activities;

  static List<Map<String, dynamic>> _fallbackActivities() => [
    {
      'service': 'FlexFood',
      'title': 'Nasi Goreng Mas Fuad',
      'items': '(1x Nasi goreng + telur mata sapi, 1x Es teh hijau)',
      'price': 'Rp 29.500',
      'date': '28, Sep 2026, 07:21',
      'icon': Icons.fastfood_rounded,
      'driver': 'Gufran Fadlurrahman',
      'vehicle': 'Honda supra | BL67SI',
      'metode': 'Bayar Pakai Cash',
      'isFav': false,
    },
    {
      'service': 'FlexRide',
      'title': 'Perjalanan Ojek Motor ke Area Pusat Kota',
      'semanticTitle': 'Perjalanan Ojek Motor',
      'items': '',
      'price': 'Rp 19.500',
      'date': '15, Jan 2026, 20:21',
      'icon': Icons.sports_motorsports_rounded,
      'driver': 'Pikri Haykal',
      'vehicle': 'Honda Vario 160 | BG 4563 R',
      'metode': 'Bayar Pakai Cash',
      'isFav': true,
      'pickup': 'Titik Jemput Pelanggan',
      'destination': 'Tujuan Pengantaran',
      'notes': 'Tunggu di gerbang',
    },
    {
      'service': 'FlexSend',
      'title': 'Titip Belanja di Pasar Tradisional Terdekat',
      'semanticTitle': 'Titip Belanja & Pengantaran',
      'items': '5 Barang belanjaan',
      'price': 'Rp 22.000',
      'date': '10, Jan 2026, 09:15',
      'icon': Icons.local_shipping_rounded,
      'driver': 'Luthfi Fadil',
      'vehicle': 'Honda Beat | BK 789 M',
      'metode': 'Bayar Pakai E-Wallet',
      'isFav': false,
    },
  ];

  @override
  void initState() {
    super.initState();
    _activities = CustomerApiService.enableLocalFallback
        ? _fallbackActivities()
        : [];
    if (!CustomerApiService.enableLocalFallback) {
      final api = CustomerApiService();
      _wasSignedIn = api.hasSession;
      api.sessionChanges.addListener(_onSessionChange);
      _loadLiveOrders();
    }
  }

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_onSessionChange);
    super.dispose();
  }

  void _onSessionChange() {
    final signedIn = CustomerApiService().hasSession;
    _request++;
    setState(() {
      _expired = !signedIn && _wasSignedIn;
      _wasSignedIn = signedIn;
      _activities = [];
      _isLoadingLive = _loadingNext = _loadFailed = _nextFailed =
          _recoveryFailed = false;
      _nextCursor = null;
    });
    _loadLiveOrders();
  }

  @override
  void didUpdateWidget(covariant AktivitasScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick &&
        !CustomerApiService.enableLocalFallback) {
      _loadLiveOrders();
    }
  }

  static String _formatOrderDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Tanggal tidak tercatat';
    final parsed = DateTime.tryParse(trimmed)?.toLocal();
    if (parsed == null) return trimmed;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}, $hh:$mm';
  }

  Future<void> _loadLiveOrders({bool next = false, bool reset = false}) async {
    final api = CustomerApiService();
    if (!api.hasSession || CustomerApiService.enableLocalFallback) return;
    final cursor = next ? _nextCursor : null;
    if (next && (cursor == null || _loadingNext || _isLoadingLive)) return;
    final generation = api.sessionGeneration;
    final request = ++_request;
    final scope = _scope;
    final service = _service;
    bool current() =>
        mounted && request == _request && generation == api.sessionGeneration;
    setState(() {
      _loadingNext = next;
      _isLoadingLive = !next;
      _nextFailed = false;
      if (!next) {
        _loadFailed = _recoveryFailed = false;
        _nextCursor = null;
        if (reset) _activities = [];
      }
    });
    if (!next) {
      // Recovery is independent of the history cursor, filter and request result.
      unawaited(
        api.recoverActiveOrder().then<void>(
          (_) {},
          onError: (Object _) {
            if (current()) setState(() => _recoveryFailed = true);
          },
        ),
      );
    }
    try {
      final page = await api.getOrderHistory(
        scope: scope,
        service: service,
        cursor: cursor,
      );
      if (!current()) return;
      final seen = next
          ? _activities.map((row) => row['id']).toSet()
          : <Object?>{};
      setState(() {
        _activities = [
          if (next) ..._activities,
          for (final order in page.orders)
            if (seen.add(order.id)) _mapOrderToActivity(order),
        ];
        _nextCursor = page.nextCursor;
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        if (next) {
          _nextFailed = true;
        } else {
          _loadFailed = true;
        }
      });
    } finally {
      if (current()) setState(() => _isLoadingLive = _loadingNext = false);
    }
  }

  // A cancellation can finish while the history page is still in flight.
  static Map<String, dynamic> _currentActivity(Map<String, dynamic> row) {
    final order = row['order'] as CustomerOrder?;
    if (order == null) return row;
    final latest = CustomerApiService().latestOrder(order.id);
    return latest != null &&
            latest.orderVersion > order.orderVersion &&
            latest.supersedes(order)
        ? _mapOrderToActivity(latest)
        : row;
  }

  static Map<String, dynamic> _mapOrderToActivity(CustomerOrder o) {
    final st = o.serviceType.toUpperCase();
    String service = 'FlexRide';
    IconData icon = Icons.sports_motorsports_rounded;
    if (st == 'FLEX_FOOD') {
      service = 'FlexFood';
      icon = Icons.fastfood_rounded;
    } else if (st == 'FLEX_SEND') {
      service = 'FlexSend';
      icon = Icons.local_shipping_rounded;
    }
    final priceText = o.totalCustomerPay.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    final vehicleParts = <String>[
      if (o.driverVehicleBrand.trim().isNotEmpty) o.driverVehicleBrand.trim(),
      if (o.driverPlate.trim().isNotEmpty) o.driverPlate.trim(),
    ];
    final vehicleLabel = vehicleParts.isNotEmpty
        ? vehicleParts.join(' | ')
        : (o.vehicleType.isNotEmpty ? o.vehicleType : '-');
    return {
      'id': o.id,
      'order': o,
      'orderCode': o.orderCode.isNotEmpty ? o.orderCode : o.id,
      'status': o.status,
      'service': service,
      'title': o.storeName.isNotEmpty
          ? o.storeName
          : (o.dropoffAddress.isNotEmpty
                ? '${o.pickupAddress} -> ${o.dropoffAddress}'
                : 'Pesanan $service'),
      'items': o.isActive
          ? o.status == 'CREATED' && o.paymentMethod == 'QRIS'
                ? 'Cek pembayaran'
                : 'Lanjutkan pesanan • ${o.status}'
          : o.items.isNotEmpty
          ? o.items.map((i) => '${i.qty}x ${i.itemName}').join(', ')
          : o.status,
      'price': o.hasCustomerTotal ? 'Rp $priceText' : 'Total belum tersedia',
      'date': _formatOrderDate(o.createdAt),
      'icon': icon,
      'driver': o.driverName.isNotEmpty
          ? o.driverName
          : 'Nama driver tidak tercatat',
      'driverAvatarUrl': o.driverAvatarUrl,
      'vehicle': vehicleLabel,
      'metode': o.paymentMethod,
      'isFav': false,
      'pickup': o.pickupAddress,
      'destination': o.dropoffAddress,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.white,
      body: Column(
        children: [
          // Header gradient horizontal lavender (#9F88FD) ke putih (#FFFFFF) presisi Figma node [44:9005]
          Container(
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
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 63,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Tombol Back Figma Squircle 34x34 persis seperti di header favorit
                    Positioned(
                      left: 16,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap:
                            widget.onBack ??
                            () => Navigator.of(context).maybePop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),

                    // Centered RideOn Logo
                    Center(
                      child: Image.asset(
                        AppAssets.logoWhite,
                        width: 95,
                        height: 63,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Filter Segmented Chips (Semua | FlexRide | FlexFood | FlexSend)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildFilterTab(0, 'Semua', Icons.all_inclusive_rounded),
                  const SizedBox(width: 8),
                  _buildFilterTab(
                    1,
                    'FlexRide',
                    Icons.sports_motorsports_rounded,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterTab(2, 'FlexFood', Icons.lunch_dining_rounded),
                  const SizedBox(width: 8),
                  _buildFilterTab(3, 'FlexSend', Icons.local_shipping_rounded),
                ],
              ),
            ),
          ),

          if (!CustomerApiService.enableLocalFallback &&
              CustomerApiService().hasSession)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<String>(
                key: const Key('activity-scope'),
                value: _scope,
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('Semua status')),
                  DropdownMenuItem(
                    value: 'ACTIVE',
                    child: Text('Sedang berjalan'),
                  ),
                  DropdownMenuItem(
                    value: 'HISTORY',
                    child: Text('Riwayat akhir'),
                  ),
                ],
                onChanged: (scope) {
                  if (scope == null || scope == _scope) return;
                  setState(() => _scope = scope);
                  _loadLiveOrders(reset: true);
                },
              ),
            ),
          if (_loadFailed)
            TextButton.icon(
              onPressed: _isLoadingLive ? null : _loadLiveOrders,
              icon: const Icon(Icons.refresh),
              label: const Text('Gagal memuat pesanan. Coba lagi'),
            ),
          if (_recoveryFailed)
            TextButton.icon(
              onPressed: _isLoadingLive ? null : _loadLiveOrders,
              icon: const Icon(Icons.refresh),
              label: const Text('Pesanan aktif belum bisa diperiksa'),
            ),
          Expanded(
            child: ValueListenableBuilder<CustomerOrder?>(
              valueListenable: CustomerApiService().activeOrder,
              builder: (context, active, _) {
                final api = CustomerApiService();
                if (!CustomerApiService.enableLocalFallback &&
                    !api.hasSession) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _expired
                              ? 'Sesi berakhir. Masuk kembali.'
                              : 'Masuk untuk melihat aktivitas.',
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const LoginScreen(),
                            ),
                          ),
                          child: const Text('Masuk'),
                        ),
                      ],
                    ),
                  );
                }
                if (active?.customerId != api.cachedUserId ||
                    _scope == 'HISTORY') {
                  active = null;
                }
                final filteredActivities =
                    [
                      if (active != null) _mapOrderToActivity(active),
                      for (final row in _activities)
                        if (active == null || row['id'] != active.id)
                          _currentActivity(row),
                    ].where((act) {
                      final o = act['order'] as CustomerOrder?;
                      if (o != null &&
                          ((_scope == 'ACTIVE' && !o.isActive) ||
                              (_scope == 'HISTORY' && !o.isTerminal))) {
                        return false;
                      }
                      return switch (_selectedFilterIndex) {
                        1 => act['service'] == 'FlexRide',
                        2 => act['service'] == 'FlexFood',
                        3 => act['service'] == 'FlexSend',
                        _ => true,
                      };
                    }).toList();

                if (_isLoadingLive && filteredActivities.isEmpty) {
                  return const Center(
                    child: CircularProgressIndicator(color: Color(0xFF6B48FC)),
                  );
                }

                if (filteredActivities.isEmpty && _loadFailed) {
                  return const SizedBox.shrink();
                }
                if (filteredActivities.isEmpty && _nextCursor == null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.receipt_long_rounded,
                            size: 52,
                            color: Color(0xFFDDD5FE),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _scope == 'ACTIVE'
                                ? 'Tidak ada pesanan berjalan'
                                : 'Belum ada riwayat pesanan',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pesanan FlexRide, FlexFood, dan FlexSend yang kamu buat akan tampil otomatis di sini.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                  itemCount:
                      filteredActivities.length + (_nextCursor != null ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    if (index == filteredActivities.length) {
                      return Center(
                        child: TextButton(
                          key: const Key('activity-next'),
                          onPressed: _loadingNext
                              ? null
                              : () => _loadLiveOrders(next: true),
                          child: Text(
                            _loadingNext
                                ? 'Memuat…'
                                : _nextFailed
                                ? 'Gagal memuat halaman. Coba lagi'
                                : 'Muat lebih banyak',
                          ),
                        ),
                      );
                    }
                    final act = filteredActivities[index];
                    final bool isFav = act['isFav'] == true;
                    return ActivityCardWidget(
                      activity: act,
                      onToggleFavorite: !CustomerApiService.enableLocalFallback
                          ? null
                          : () {
                              setState(() {
                                act['isFav'] = !isFav;
                              });
                            },
                      onTap: () async {
                        final order = act['order'] as CustomerOrder?;
                        if (order != null) {
                          await AktivitasScreen.openOrder(context, order);
                          if (mounted) _loadLiveOrders();
                          return;
                        }
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => RangkumanAktivitasScreen(
                              activity: act,
                              order: act['order'] as CustomerOrder?,
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTab(int index, String title, IconData icon) {
    final bool isSelected = _selectedFilterIndex == index;
    return GestureDetector(
      onTap: () {
        if (index == _selectedFilterIndex) return;
        setState(() => _selectedFilterIndex = index);
        _loadLiveOrders(reset: true);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6B48FC) : const Color(0xFFF2EFFF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF6B48FC)
                : const Color(0xFFDDD5FE),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? Colors.white : const Color(0xFF6B48FC),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF17152B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
