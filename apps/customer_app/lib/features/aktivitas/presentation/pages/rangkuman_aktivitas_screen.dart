import 'package:rideon/core/widgets/order_payment_panel.dart';
import 'package:rideon/core/widgets/order_rating_section.dart';
import 'package:rideon/features/flexfood/presentation/modules/tracking/food_tracking_view.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/send_bill.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import '../../../../core/constants/app_colors.dart';
import '../modules/receipt/activity_delivery_details.dart';
import '../modules/receipt/activity_loyalty_card.dart';
import '../modules/receipt/activity_payment_details.dart';

export '../modules/receipt/activity_delivery_details.dart';
export '../modules/receipt/activity_loyalty_card.dart';
export '../modules/receipt/activity_payment_details.dart';

class RangkumanAktivitasScreen extends StatefulWidget {
  final Map<String, dynamic> activity;
  final CustomerOrder? order;
  final int? sessionGeneration;

  const RangkumanAktivitasScreen({
    super.key,
    required this.activity,
    this.order,
    this.sessionGeneration,
  });

  @override
  State<RangkumanAktivitasScreen> createState() =>
      _RangkumanAktivitasScreenState();
}

class _RangkumanAktivitasScreenState extends State<RangkumanAktivitasScreen> {
  CustomerOrder? _order;
  late final int _generation;
  bool _checking = false;
  String? _orderError;

  bool get _current => _generation == CustomerApiService().sessionGeneration;
  bool _isStoreFavorite = false;
  String? _storeFavoriteId;
  String? _favoriteLoadedForStoreId;
  bool _isLoadingFavorite = false;
  bool _isTogglingFavorite = false;
  int _favoriteRequestSeq = 0;

  String get _orderId => _order?.id ?? (widget.activity['id'] ?? '').toString();
  String get _storeId => (_order?.storeId ?? '').trim();
  String get _orderCode {
    final fromOrder = _order?.orderCode ?? '';
    if (fromOrder.isNotEmpty) return fromOrder;
    return (widget.activity['orderCode'] ?? '-').toString();
  }

  String get _dateLabel =>
      (widget.activity['date'] ?? _order?.createdAt ?? '-').toString();

  @override
  void initState() {
    super.initState();
    _generation =
        widget.sessionGeneration ?? CustomerApiService().sessionGeneration;
    CustomerApiService().sessionChanges.addListener(_sessionChanged);
    _order = widget.order ?? widget.activity['order'] as CustomerOrder?;
    if (!_current) return;
    if (CustomerApiService.enableLocalFallback) {
      _isStoreFavorite = widget.activity['isFav'] == true;
    } else if (_storeId.isNotEmpty) {
      _loadStoreFavoriteState(_storeId);
    }
    _refreshOrderDetailIfNeeded();
  }

  void _sessionChanged() {
    if (!_current) setState(() => _favoriteRequestSeq++);
  }

  @override
  void dispose() {
    CustomerApiService().sessionChanges.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant RangkumanAktivitasScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) return;
    if (oldWidget.order != widget.order) {
      final incoming = widget.order;
      if (incoming != null &&
          _order?.id == incoming.id &&
          !incoming.supersedes(_order!)) {
        return;
      }
      _checking = false;
      _orderError = null;
      final prevStoreId = _storeId;
      _order = widget.order ?? widget.activity['order'] as CustomerOrder?;
      if (!CustomerApiService.enableLocalFallback && _storeId != prevStoreId) {
        _isStoreFavorite = false;
        _storeFavoriteId = null;
        _favoriteLoadedForStoreId = null;
        _isLoadingFavorite = false;
        _favoriteRequestSeq++;
        if (_storeId.isNotEmpty) {
          _loadStoreFavoriteState(_storeId);
        }
      }
    }
  }

  Future<void> _loadStoreFavoriteState(String storeId) async {
    if (CustomerApiService.enableLocalFallback) return;
    final sid = storeId.trim();
    if (sid.isEmpty || _favoriteLoadedForStoreId == sid) return;
    final api = CustomerApiService();
    if (!api.hasSession) return;
    _favoriteLoadedForStoreId = sid;
    final seq = ++_favoriteRequestSeq;
    _isLoadingFavorite = true;
    try {
      final favs = await api.getFavorites();
      if (!mounted || seq != _favoriteRequestSeq || _storeId != sid) return;
      String? favId;
      for (final f in favs) {
        if (f.targetType == 'STORE' && f.storeId == sid) {
          favId = f.id;
          break;
        }
      }
      setState(() {
        _storeFavoriteId = favId;
        _isStoreFavorite = favId != null && favId.isNotEmpty;
        _isLoadingFavorite = false;
      });
    } catch (_) {
      if (seq == _favoriteRequestSeq) {
        _favoriteLoadedForStoreId = null;
        if (mounted) {
          setState(() => _isLoadingFavorite = false);
        } else {
          _isLoadingFavorite = false;
        }
      }
    }
  }

  Future<void> _toggleStoreFavorite() async {
    if (_isTogglingFavorite || _isLoadingFavorite) return;
    if (CustomerApiService.enableLocalFallback) {
      final next = !_isStoreFavorite;
      setState(() {
        _isStoreFavorite = next;
        try {
          widget.activity['isFav'] = next;
        } catch (_) {}
      });
      return;
    }
    final sid = _storeId;
    if (sid.isEmpty) return;
    final api = CustomerApiService();
    if (!api.hasSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Masuk ke akun terlebih dahulu untuk menyimpan restoran favorit.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final seq = ++_favoriteRequestSeq;
    setState(() => _isTogglingFavorite = true);
    try {
      if (_isStoreFavorite) {
        String? favId = _storeFavoriteId;
        if (favId == null || favId.isEmpty) {
          final favs = await api.getFavorites();
          for (final f in favs) {
            if (f.targetType == 'STORE' && f.storeId == sid) {
              favId = f.id;
              break;
            }
          }
        }
        if (favId != null && favId.isNotEmpty) {
          await api.deleteFavorite(favId);
        }
        if (!mounted || seq != _favoriteRequestSeq) return;
        setState(() {
          _isStoreFavorite = false;
          _storeFavoriteId = null;
          _isTogglingFavorite = false;
        });
      } else {
        final res = await api.addFavorite(targetType: 'STORE', storeId: sid);
        if (!mounted || seq != _favoriteRequestSeq) return;
        final rawId =
            res['id'] ??
            (res['favorite'] is Map ? (res['favorite'] as Map)['id'] : null);
        setState(() {
          _isStoreFavorite = true;
          _storeFavoriteId = (rawId ?? '').toString();
          _isTogglingFavorite = false;
        });
      }
    } catch (e) {
      if (!mounted || seq != _favoriteRequestSeq) return;
      setState(() => _isTogglingFavorite = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui favorit restoran: $e')),
      );
    }
  }

  Future<void> _confirmCancel() async {
    if (_checking || !_current || _order?.isActive != true) return;
    final id = _orderId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batalkan pesanan ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya, batalkan'),
          ),
        ],
      ),
    );
    if (confirmed == true &&
        mounted &&
        _current &&
        id == _orderId &&
        _order?.isActive == true) {
      await _refreshOrderDetailIfNeeded(cancel: true);
    }
  }

  Future<void> _refreshOrderDetailIfNeeded({bool cancel = false}) async {
    if (CustomerApiService.enableLocalFallback || !_current || _checking) {
      return;
    }
    final id = _orderId;
    final api = CustomerApiService();
    if (id.isEmpty || !api.hasSession) return;
    setState(() {
      _checking = true;
      _orderError = null;
    });
    try {
      final CustomerOrder detailed;
      if (cancel) {
        await api.cancelOrder(id);
        if (!mounted || !_current || id != _orderId) return;
        detailed = api.latestOrder(id) ?? await api.getOrder(id);
      } else {
        detailed = await api.getOrder(id);
      }
      _applyOrderDetail(detailed);
    } catch (_) {
      if (!mounted || !_current || id != _orderId) return;
      final latest = api.latestOrder(id);
      setState(() {
        if (latest != null && (_order == null || latest.supersedes(_order!))) {
          _order = latest;
        }
        _orderError = cancel
            ? 'Pembatalan belum dikonfirmasi. Periksa status pesanan.'
            : 'Gagal memperbarui status pesanan.';
      });
    } finally {
      if (mounted && _current && id == _orderId) {
        setState(() => _checking = false);
      }
    }
  }

  void _applyOrderDetail(CustomerOrder detailed) {
    if (!mounted || !_current || detailed.id != _orderId) return;
    final api = CustomerApiService();
    if (!api.hasSession ||
        (detailed.customerId.isNotEmpty &&
            detailed.customerId != api.cachedUserId) ||
        (_order != null && !detailed.supersedes(_order!))) {
      return;
    }
    final prevStoreId = _storeId;
    final nextStoreId = detailed.storeId.trim();
    setState(() {
      _order = detailed;
      _orderError = null;
      if (nextStoreId != prevStoreId) {
        _isStoreFavorite = false;
        _storeFavoriteId = null;
        _favoriteLoadedForStoreId = null;
        _isLoadingFavorite = nextStoreId.isNotEmpty;
        _favoriteRequestSeq++;
      }
    });
    if (nextStoreId.isNotEmpty) {
      _loadStoreFavoriteState(nextStoreId);
    }
  }

  bool _canTrack(CustomerOrder order) =>
      order.isActive &&
      order.status != 'CREATED' &&
      order.status != 'DELIVERED' &&
      const {
        'FLEX_FOOD',
        'RIDE_MOBIL',
        'RIDE_MOTOR',
        'FLEX_SEND',
      }.contains(order.serviceType);

  Future<void> _resumeTracking() async {
    if (_checking || !_current) return;
    final id = _orderId;
    await _refreshOrderDetailIfNeeded();
    final order = _order;
    if (!mounted ||
        !_current ||
        _orderError != null ||
        order == null ||
        order.id != id ||
        order.customerId != CustomerApiService().cachedUserId ||
        !_canTrack(order)) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) {
          if (order.serviceType == 'FLEX_FOOD') {
            void leave() => Navigator.of(context).maybePop();
            return FoodTrackingView(
              orderId: order.id,
              key: ValueKey(order.id),
              onBack: leave,
              onFinish: leave,
              restaurantName: order.storeName.isEmpty
                  ? 'Restoran'
                  : order.storeName,
              items: order.items,
              totalPrice: order.totalCustomerPay,
              deliveryAddress: order.dropoffAddress,
            );
          }
          if (order.serviceType == 'FLEX_SEND') {
            return FlexSendScreen(resumedOrder: order);
          }
          return FlexRideScreen(resumedOrder: order);
        },
      ),
    );
    if (mounted && _current) await _refreshOrderDetailIfNeeded();
  }

  String _statusSubtitle(String service) {
    final st = (_order?.status ?? widget.activity['status'] ?? '')
        .toString()
        .toUpperCase();
    switch (st) {
      case 'DELIVERED':
        return 'Sudah diantar, menunggu penyelesaian';
      case 'COMPLETED':
        if (service == 'FlexFood') return 'Makanan sudah diantar';
        if (service == 'FlexSend') return 'Titip belanja selesai';
        return 'Perjalanan selesai';
      case 'CANCELLED':
        return 'Pesanan dibatalkan';
      case 'EXPIRED':
        return 'Pesanan kedaluwarsa';
      case 'REJECTED':
        return 'Pesanan ditolak';
      case 'FAILED':
        return 'Pesanan gagal';
      case 'CREATED':
        return 'Menunggu pembayaran / konfirmasi';
      case 'WAITING_STORE_CONFIRM':
        return 'Menunggu konfirmasi restoran';
      case 'STORE_PREPARING':
        return 'Restoran sedang menyiapkan pesanan';
      case 'SEARCHING_DRIVER':
        return 'Mencari mitra driver';
      case 'DRIVER_ASSIGNED':
        return 'Driver ditemukan & menuju lokasi';
      case 'DRIVER_AT_PICKUP':
        return service == 'FlexSend'
            ? 'Driver sedang membelanjakan pesanan'
            : (service == 'FlexFood'
                  ? 'Driver sudah di restoran'
                  : 'Driver tiba di titik jemput');
      case 'TALANGAN_CLAIMED':
        return 'Klaim talangan tercatat';
      case 'IN_TRANSIT':
      case 'ON_WAY':
      case 'DELIVERING':
        return service == 'FlexRide'
            ? 'Sedang dalam perjalanan ke tujuan'
            : 'Driver sedang mengantar pesanan';
      case 'ACCEPTED':
      case 'COOKING':
      case 'SHOPPING':
        return 'Sedang dalam proses';
      default:
        return st.isEmpty ? 'Status belum tersedia' : st;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPreview = CustomerApiService.enableLocalFallback;
    final snapshot = _order;
    if (!_current ||
        (!isPreview &&
            (!CustomerApiService().hasSession ||
                (snapshot != null &&
                    snapshot.customerId.isNotEmpty &&
                    snapshot.customerId !=
                        CustomerApiService().cachedUserId)))) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Sesi telah berubah. Masuk kembali.')),
      );
    }
    return Scaffold(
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
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            color: Color(0xFF1E143E),
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Rangkuman Aktivitas',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E143E),
                          ),
                        ),
                      ),
                      if (CustomerApiService.enableLocalFallback ||
                          _storeId.isNotEmpty)
                        IconButton(
                          key: const Key('btn_activity_favorite_store'),
                          icon: Icon(
                            _isStoreFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: _isStoreFavorite
                                ? const Color(0xFF6B48FC)
                                : const Color(0xFF1E143E),
                            size: 24,
                          ),
                          onPressed: (_isTogglingFavorite || _isLoadingFavorite)
                              ? null
                              : _toggleStoreFavorite,
                        ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Scrollable Receipt Content
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Transaction Meta Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.restaurant_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.activity['service'] as String,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            Text(
                              _statusSubtitle(
                                widget.activity['service'] as String? ??
                                    'FlexRide',
                              ),
                              style: GoogleFonts.roboto(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _dateLabel,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.roboto(
                                fontSize: 11,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Transaksi $_orderCode',
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.roboto(
                                      fontSize: 11,
                                      color: const Color(0xFF17152B),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () {
                                    Clipboard.setData(
                                      ClipboardData(text: _orderCode),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'ID Transaksi berhasil disalin!',
                                        ),
                                        duration: Duration(seconds: 1),
                                      ),
                                    );
                                  },
                                  child: const Icon(
                                    Icons.copy_rounded,
                                    size: 13,
                                    color: Color(0xFF17152B),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  if (!isPreview && _orderId.isNotEmpty) ...[
                    if (_orderError != null) Text(_orderError!),
                    if (_checking) const LinearProgressIndicator(),
                    if (snapshot == null ||
                        snapshot.isActive ||
                        _orderError != null)
                      Wrap(
                        spacing: 6,
                        children: [
                          if (snapshot != null && _canTrack(snapshot))
                            FilledButton.tonalIcon(
                              onPressed: _checking ? null : _resumeTracking,
                              icon: const Icon(Icons.location_searching),
                              label: const Text('Lanjutkan pelacakan'),
                            ),
                          TextButton.icon(
                            onPressed: _checking
                                ? null
                                : _refreshOrderDetailIfNeeded,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Perbarui status'),
                          ),
                          if (snapshot?.isActive == true)
                            TextButton(
                              onPressed: _checking ? null : _confirmCancel,
                              child: const Text('Batalkan pesanan'),
                            ),
                        ],
                      ),
                  ],
                  if (snapshot != null) ...[
                    if (DateTime.tryParse(snapshot.completedAt)?.toLocal()
                        case final completed?)
                      Text(
                        'Selesai: ${MaterialLocalizations.of(context).formatMediumDate(completed)}, ${TimeOfDay.fromDateTime(completed).format(context)}',
                      ),
                    if (snapshot.serviceType == 'FLEX_FOOD')
                      Text(
                        snapshot.storeName.isEmpty
                            ? 'Nama restoran saat transaksi tidak tercatat'
                            : snapshot.storeName,
                      ),
                    if (snapshot.driverId.isNotEmpty ||
                        snapshot.driverName.isNotEmpty)
                      Text(
                        snapshot.driverName.isEmpty
                            ? 'Nama driver saat transaksi tidak tercatat'
                            : 'Driver: ${snapshot.driverName}',
                      ),
                    if (snapshot.driverPlate.isNotEmpty ||
                        snapshot.driverVehicleBrand.isNotEmpty)
                      Text(_buildVehicleInfo()),
                    if (snapshot.ratingSource == 'LEGACY' &&
                        snapshot.status == 'COMPLETED')
                      const Text(
                        'Ulasan arsip. Tidak dihitung dalam rata-rata terverifikasi.',
                      ),
                    OrderRatingSection(
                      order: snapshot,
                      onSaved: _refreshOrderDetailIfNeeded,
                    ),
                  ],
                  const SizedBox(height: 18),

                  if (CustomerApiService.enableLocalFallback) ...[
                    const ActivityLoyaltyCard(),
                    const SizedBox(height: 20),
                  ],

                  // Detail Pengantaran
                  ActivityDeliveryDetails(
                    pickupLabel: (widget.activity['service'] == 'FlexFood')
                        ? 'Alamat restoran'
                        : 'Titik penjemputan',
                    dropoffLabel: (widget.activity['service'] == 'FlexRide')
                        ? 'Tujuan perjalanan'
                        : 'Alamat pengiriman',
                    restaurantAddress:
                        (_order?.pickupAddress.isNotEmpty ?? false)
                        ? _order!.pickupAddress
                        : (isPreview
                              ? (widget.activity['pickup'] ??
                                        widget.activity['title'] ??
                                        'Lokasi Penjemputan')
                                    .toString()
                              : 'Alamat tidak tercatat'),
                    destinationAddress:
                        (_order?.dropoffAddress.isNotEmpty ?? false)
                        ? _order!.dropoffAddress
                        : (isPreview
                              ? (widget.activity['destination'] ??
                                        'Alamat Pengantaran')
                                    .toString()
                              : 'Alamat tidak tercatat'),
                    distanceKm: _order?.distanceKm,
                  ),
                  const Divider(height: 32, color: Color(0xFFE2E8F0)),

                  if (snapshot != null && snapshot.serviceType == 'FLEX_SEND')
                    SendBill(
                      order: snapshot,
                      refresh: _refreshOrderDetailIfNeeded,
                    ),
                  if (snapshot != null &&
                      snapshot.paymentMethod == 'QRIS' &&
                      snapshot.isActive &&
                      snapshot.serviceType != 'FLEX_SEND' &&
                      snapshot.paymentStatus != 'PAID')
                    OrderPaymentPanel(
                      key: ValueKey((
                        snapshot.id,
                        snapshot.orderVersion,
                        snapshot.totalCustomerPay,
                        snapshot.status,
                        snapshot.paymentStatus,
                      )),
                      bill: snapshot,
                      service: snapshot.serviceType,
                      onBillChanged: _applyOrderDetail,
                    ),
                  ActivityPaymentDetails(
                    paymentMethod: (widget.activity['metode'] ?? '').toString(),
                    order: snapshot,
                    showBreakdown: snapshot?.serviceType != 'FLEX_SEND',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _buildVehicleInfo() {
    final o = _order;
    if (o != null) {
      final parts = <String>[
        if (o.driverVehicleBrand.trim().isNotEmpty) o.driverVehicleBrand.trim(),
        if (o.driverPlate.trim().isNotEmpty) o.driverPlate.trim(),
      ];
      if (parts.isNotEmpty) return parts.join(' | ');
      if (o.vehicleType.trim().isNotEmpty) return o.vehicleType.trim();
    }
    return widget.activity['vehicle'] as String? ?? '-';
  }
}
