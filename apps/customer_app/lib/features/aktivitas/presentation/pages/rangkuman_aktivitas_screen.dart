import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/food_review_field.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/constants/app_colors.dart';
import '../modules/receipt/activity_delivery_details.dart';
import '../modules/receipt/activity_loyalty_card.dart';
import '../modules/receipt/activity_payment_details.dart';
import '../modules/receipt/activity_rating_card.dart';

export '../modules/receipt/activity_delivery_details.dart';
export '../modules/receipt/activity_loyalty_card.dart';
export '../modules/receipt/activity_payment_details.dart';
export '../modules/receipt/activity_rating_card.dart';

class RangkumanAktivitasScreen extends StatefulWidget {
  final Map<String, dynamic> activity;
  final CustomerOrder? order;

  const RangkumanAktivitasScreen({
    super.key,
    required this.activity,
    this.order,
  });

  @override
  State<RangkumanAktivitasScreen> createState() =>
      _RangkumanAktivitasScreenState();
}

class _RangkumanAktivitasScreenState extends State<RangkumanAktivitasScreen> {
  late int _foodRating;
  late int _driverRating;
  bool _isSubmittingRating = false;
  bool _ratingSent = false;
  bool _checkingRating = false;
  bool _ratingUnavailable = false;
  String _publicFoodReview = '';
  bool get _isFood => (widget.activity['service'] ?? _order?.serviceType ?? '')
      .toString().toLowerCase().contains('food');
  CustomerOrder? _order;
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
    _order = widget.order ?? widget.activity['order'] as CustomerOrder?;
    _initRating();
    if (CustomerApiService.enableLocalFallback) {
      _isStoreFavorite = widget.activity['isFav'] == true;
    } else if (_storeId.isNotEmpty) {
      _loadStoreFavoriteState(_storeId);
    }
    _refreshOrderDetailIfNeeded();
  }

  void _initRating() {
    final existingDriverRating = _order?.ratingDriverScore ?? 0;
    final existingStoreRating = _order?.ratingStoreScore ?? 0;
    _ratingSent = existingDriverRating > 0 || existingStoreRating > 0;
    _foodRating = _ratingSent
        ? existingStoreRating
        : (widget.activity['foodRating'] as int? ?? 5);
    _driverRating = _ratingSent
        ? existingDriverRating
        : (widget.activity['driverRating'] as int? ?? 5);
  }

  @override
  void didUpdateWidget(covariant RangkumanAktivitasScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order != widget.order) {
      final previousId = _order?.id ?? oldWidget.activity['id'];
      final prevStoreId = _storeId;
      _order = widget.order ?? widget.activity['order'] as CustomerOrder?;
      if (previousId != _orderId || (_order?.ratingDriverScore ?? 0) > 0 ||
          (_order?.ratingStoreScore ?? 0) > 0) {
        _initRating();
      }
      if (previousId != _orderId) {
        _ratingUnavailable = false;
        _isSubmittingRating = false;
        _refreshOrderDetailIfNeeded();
      }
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
        final rawId = res['id'] ??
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

  Future<void> _refreshOrderDetailIfNeeded() async {
    if (CustomerApiService.enableLocalFallback) return;
    final id = _orderId;
    if (id.isEmpty || !CustomerApiService().hasSession) return;
    _checkingRating = (!_ratingSent || _ratingUnavailable) && _canSubmitRating;
    try {
      final detailed = await CustomerApiService().getOrder(id);
      if (!mounted || id != _orderId) return;
      final prevStoreId = _storeId;
      final nextStoreId = detailed.storeId.trim();
      setState(() {
        _order = detailed;
        if (detailed.ratingDriverScore > 0 || detailed.ratingStoreScore > 0) {
          _initRating();
          _ratingUnavailable = false;
        } else if (!_ratingSent) {
          _ratingUnavailable = false;
        }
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
    } catch (_) {
      if (mounted && id == _orderId && !_ratingSent) {
        _ratingUnavailable = true;
      }
    } finally {
      if (mounted && id == _orderId && _checkingRating) {
        setState(() => _checkingRating = false);
      }
    }
  }

  bool get _canSubmitRating {
    final st = (_order?.status ?? widget.activity['status'] ?? '')
        .toString()
        .toUpperCase();
    return st == 'COMPLETED' || st == 'DELIVERED';
  }

  String _statusSubtitle(String service) {
    final st = (_order?.status ?? widget.activity['status'] ?? '')
        .toString()
        .toUpperCase();
    switch (st) {
      case 'COMPLETED':
      case 'DELIVERED':
        if (service == 'FlexFood') return 'Makanan sudah diantar';
        if (service == 'FlexSend') return 'Titip belanja selesai';
        return 'Perjalanan selesai';
      case 'CANCELLED':
        return 'Pesanan dibatalkan';
      case 'CREATED':
        return 'Menunggu pembayaran / konfirmasi';
      case 'WAITING_STORE_CONFIRM':
        return 'Menunggu konfirmasi restoran';
      case 'STORE_PREPARING':
        return 'Restoran sedang menyiapkan pesanan';
      case 'SEARCHING_DRIVER':
        return 'Mencari mitra driver terdekat';
      case 'DRIVER_ASSIGNED':
        return 'Driver ditemukan & menuju lokasi';
      case 'DRIVER_AT_PICKUP':
        return service == 'FlexSend'
            ? 'Driver sedang membelanjakan pesanan'
            : (service == 'FlexFood'
                ? 'Driver sudah di restoran'
                : 'Driver tiba di titik jemput');
      case 'TALANGAN_CLAIMED':
        return 'Nota belanja tercatat & siap diantar';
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
        return st.isEmpty
            ? (service == 'FlexFood'
                ? 'Makanan sudah diantar'
                : (service == 'FlexSend'
                    ? 'Titip belanja selesai'
                    : 'Perjalanan selesai'))
            : 'Sedang dalam proses ($st)';
    }
  }

  @override
  Widget build(BuildContext context) {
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
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(28),
              ),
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
              padding:
                  const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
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
                        child: Image.asset(
                          _serviceWhiteAsset(
                            widget.activity['service'] as String? ?? 'FlexRide',
                          ),
                          width: 18,
                          height: 18,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.receipt_long_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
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
                                        ClipboardData(text: _orderCode));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'ID Transaksi berhasil disalin!'),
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

                  // Rating Card
                  if (_checkingRating)
                    const LinearProgressIndicator()
                  else if (_ratingUnavailable)
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _checkingRating = true);
                        _refreshOrderDetailIfNeeded();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Muat ulang rating'),
                    )
                  else
                    IgnorePointer(
                      ignoring: _isSubmittingRating,
                      child: ActivityRatingCard(
                        foodRating: _foodRating,
                        driverRating: _driverRating,
                        driverName: (_order?.driverName.isNotEmpty ?? false)
                            ? _order!.driverName
                            : (widget.activity['driver'] as String? ??
                                'Mitra Driver RideOn'),
                        driverAvatarUrl: (_order?.driverAvatarUrl.isNotEmpty ?? false)
                            ? _order!.driverAvatarUrl
                            : widget.activity['driverAvatarUrl'] as String?,
                        vehicleInfo: _buildVehicleInfo(),
                        serviceType: widget.activity['service'] as String? ??
                            'FlexRide',
                        isReadOnly: _orderId.isEmpty || _ratingSent || !_canSubmitRating,
                        onFoodRatingChanged: (v) => setState(() => _foodRating = v),
                        onDriverRatingChanged: (v) =>
                            setState(() => _driverRating = v),
                      ),
                    ),
                  if (_orderId.isNotEmpty &&
                      !_ratingUnavailable &&
                      !_checkingRating &&
                      !_ratingSent &&
                      _canSubmitRating &&
                      CustomerApiService().hasSession &&
                      !CustomerApiService.enableLocalFallback) ...[
                    const SizedBox(height: 10),
                    if (_isFood) ...[
                      FoodReviewField(onChanged: (value) => _publicFoodReview = value),
                      const SizedBox(height: 10),
                    ],
                    ElevatedButton.icon(
                      key: const ValueKey('btn_submit_activity_rating'),
                      onPressed: _isSubmittingRating
                          ? null
                          : () async {
                              if (_isSubmittingRating || _ratingSent) return;
                              final id = _orderId;
                              setState(() => _isSubmittingRating = true);
                              try {
                                await CustomerApiService().submitRating(
                                  id,
                                  driverScore: _driverRating,
                                  storeScore: _isFood ? _foodRating : null,
                                  publicFoodReview: _isFood ? _publicFoodReview : '',
                                );
                                if (!context.mounted || id != _orderId) return;
                                setState(() {
                                  _ratingSent = true;
                                  _isSubmittingRating = false;
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Rating berhasil dikirim!'),
                                  ),
                                );
                              } catch (e) {
                                if (!context.mounted || id != _orderId) return;
                                if (e is CustomerApiException && e.statusCode == 409) {
                                  setState(() {
                                    _ratingSent = true;
                                    _ratingUnavailable = true;
                                    _isSubmittingRating = false;
                                  });
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Pesanan ini sudah diberi rating.')),
                                  );
                                  await _refreshOrderDetailIfNeeded();
                                  return;
                                }
                                setState(() => _isSubmittingRating = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal kirim rating: $e'),
                                  ),
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6B48FC),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.star_rounded, size: 18),
                      label: Text(
                        _isSubmittingRating ? 'Mengirim...' : 'Kirim Rating',
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),

                  if (CustomerApiService.enableLocalFallback) ...[
                    const ActivityLoyaltyCard(),
                    const SizedBox(height: 20),
                  ],

                  // Detail Pengantaran
                  ActivityDeliveryDetails(
                    serviceType:
                        widget.activity['service'] as String? ?? 'FlexRide',
                    pickupLabel:
                        (widget.activity['service'] == 'FlexFood')
                            ? 'Alamat restoran'
                            : 'Titik penjemputan',
                    dropoffLabel:
                        (widget.activity['service'] == 'FlexRide')
                            ? 'Tujuan perjalanan'
                            : 'Alamat pengiriman',
                    restaurantAddress:
                        (_order?.pickupAddress.isNotEmpty ?? false)
                            ? _order!.pickupAddress
                            : (widget.activity['pickup'] as String? ??
                                widget.activity['title'] as String? ??
                                'Lokasi Penjemputan'),
                    destinationAddress:
                        (_order?.dropoffAddress.isNotEmpty ?? false)
                            ? _order!.dropoffAddress
                            : (widget.activity['destination'] as String? ??
                                'Alamat Pengantaran'),
                    distanceKm: _order?.distanceKm,
                  ),
                  const Divider(height: 32, color: Color(0xFFE2E8F0)),

                  // Pembelian & Pembayaran
                  ActivityPaymentDetails(
                    paymentMethod: widget.activity['metode'] as String? ??
                        'Bayar Pakai Cash',
                    order: _order,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _serviceWhiteAsset(String service) {
    switch (service.toLowerCase()) {
      case 'flexfood':
        return AppAssets.icFlexFoodWhite;
      case 'flexsend':
        return AppAssets.icFlexSendWhite;
      case 'flexride':
      default:
        return AppAssets.icFlexRideWhite;
    }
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
