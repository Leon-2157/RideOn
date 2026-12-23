import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import 'package:rideon/core/widgets/driver_tracking_position.dart';
import 'package:rideon/features/flexride/presentation/modules/shared/order_flow.dart';

import '../header/flexfood_header.dart';
import 'food_completed_dialog.dart';
import 'food_contact_driver_sheet.dart';
import 'food_tracking_map.dart';

class FoodTrackingView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onFinish;
  final String restaurantName;
  final String foodTitle;
  final List<CustomerOrderItem> items;
  final int cartQuantity;
  final int totalPrice;
  final String deliveryLabel;
  final String deliveryAddress;
  final String? orderId;

  const FoodTrackingView({
    super.key,
    required this.onBack,
    required this.onFinish,
    this.restaurantName = 'Restoran Pilihan',
    this.foodTitle = 'Pesanan Anda',
    this.items = const [],
    this.cartQuantity = 1,
    this.totalPrice = 0,
    this.deliveryLabel = 'Alamat Pengantaran',
    this.deliveryAddress = '',
    this.orderId,
  });

  @override
  State<FoodTrackingView> createState() => _FoodTrackingViewState();
}

class _FoodTrackingViewState extends State<FoodTrackingView>
    with OrderFlow<FoodTrackingView> {
  int _trackingStep = 0;
  Timer? _timer;
  late String _driverName;
  late String _driverPlate;
  late String _driverVehicle;
  String _driverId = '';
  String _driverAvatarUrl = '';
  String _driverRating = '—';
  String _orderCode = '';
  String _orderStatus = 'CREATED';
  CustomerOrder? _snapshot;
  late String _deliveryAddress = widget.deliveryAddress;
  late List<CustomerOrderItem> _items = widget.items;
  String get _summary => _items.isEmpty
      ? '${widget.cartQuantity}x ${widget.foodTitle}'
      : _items.map((row) => '${row.qty}x ${row.itemName}').join(', ');

  static const List<String> statusTitles = [
    'Driver Menuju Restoran...',
    'Driver Menunggu Makanan...',
    'Driver Sedang Mengantar...',
    'Pesanan Telah Sampai!',
  ];

  static const List<double> progressValues = [0.25, 0.50, 0.80, 1.0];

  @override
  void initState() {
    super.initState();
    final isFallback = CustomerApiService.enableLocalFallback;
    _driverName = isFallback
        ? 'Muhammad Luthfi Fadil'
        : 'Mencari Mitra Driver...';
    _driverPlate = isFallback ? 'BK 789 M' : '';
    _driverVehicle = isFallback
        ? 'Honda Vario 160 Hitam'
        : 'Menunggu konfirmasi driver';
    _orderCode = isFallback ? 'ORD-FD-882194' : (widget.orderId ?? '-');

    final id = widget.orderId ?? '';
    if (!isFallback) {
      if (OrderSession.validId(id) && orderSession.signedIn) {
        activeOrderId = id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (watching(id, orderGeneration)) watchLiveOrder(id);
        });
      }
    } else {
      _startAutoSimulation();
    }
  }

  void _startAutoSimulation() {
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted) return;
      if (_trackingStep < 3) {
        setState(() => _trackingStep++);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void onOrderCancelled() {
    stopOrderTracking();
    clearOrder();
    setState(() => _orderStatus = 'CANCELLED');
  }

  @override
  void applyOrderSnapshot(CustomerOrder order) {
    setState(() {
      _snapshot = order;
      _orderStatus = order.status;
      if (order.dropoffAddress.isNotEmpty) {
        _deliveryAddress = order.dropoffAddress;
      }
      if (order.items.isNotEmpty) _items = order.items;
      _trackingStep = _mapBackendStatus(order.status);
      if (order.orderCode.isNotEmpty) _orderCode = order.orderCode;
      _driverId = order.driverId;
      _driverName = order.driverName.isEmpty
          ? 'Menunggu Mitra Driver'
          : order.driverName;
      _driverPlate = order.driverPlate;
      _driverVehicle = order.driverVehicleBrand;
      _driverAvatarUrl = order.driverAvatarUrl;
      _driverRating = order.driverRating > 0
          ? order.driverRating.toStringAsFixed(1)
          : '—';
    });
  }

  int _mapBackendStatus(String status) {
    switch (status.toUpperCase()) {
      case 'DELIVERED':
      case 'COMPLETED':
        return 3;
      case 'IN_TRANSIT':
      case 'ON_THE_WAY':
      case 'PICKED_UP':
        return 2;
      case 'STORE_PREPARING':
      case 'COOKING':
      case 'SEARCHING_DRIVER':
      case 'DRIVER_ASSIGNED':
      case 'DRIVER_AT_PICKUP':
      case 'ARRIVED_AT_STORE':
        return 1;
      case 'CREATED':
      case 'WAITING_STORE_CONFIRM':
      default:
        return 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _currentTitle {
    if (CustomerApiService.enableLocalFallback) {
      return statusTitles[_trackingStep];
    }
    switch (_orderStatus.toUpperCase()) {
      case 'CREATED':
        return 'Menunggu Pembayaran...';
      case 'WAITING_STORE_CONFIRM':
        return 'Menunggu Konfirmasi Restoran...';
      case 'STORE_PREPARING':
      case 'COOKING':
        return 'Restoran Sedang Menyiapkan...';
      case 'SEARCHING_DRIVER':
        return 'Mencari Mitra Driver...';
      case 'DRIVER_ASSIGNED':
        return 'Driver Menuju Restoran...';
      case 'DRIVER_AT_PICKUP':
      case 'ARRIVED_AT_STORE':
        return 'Driver Menunggu Makanan...';
      case 'IN_TRANSIT':
      case 'ON_THE_WAY':
      case 'PICKED_UP':
        return 'Driver Sedang Mengantar...';
      case 'DELIVERED':
      case 'COMPLETED':
        return 'Pesanan Telah Sampai!';
      case 'CANCELLED':
        return 'Pesanan Dibatalkan';
      default:
        return statusTitles[_trackingStep];
    }
  }

  String get _currentDescription {
    if (!CustomerApiService.enableLocalFallback) {
      final driverLabel = _driverId.isNotEmpty
          ? _driverName
          : 'Mitra Driver RideOn';
      switch (_orderStatus.toUpperCase()) {
        case 'CREATED':
          return 'Pesanan Anda tercatat. Menunggu verifikasi pembayaran untuk diteruskan ke ${widget.restaurantName}.';
        case 'WAITING_STORE_CONFIRM':
          return 'Pesanan telah dikirim ke ${widget.restaurantName}. Menunggu konfirmasi dari mitra restoran.';
        case 'STORE_PREPARING':
        case 'COOKING':
          return '${widget.restaurantName} sedang memasak dan menyiapkan pesanan Anda.';
        case 'SEARCHING_DRIVER':
          return 'Mencari mitra driver untuk menjemput pesanan di ${widget.restaurantName}.';
        case 'DRIVER_ASSIGNED':
          return '$driverLabel sedang menuju ${widget.restaurantName} untuk mengambil pesanan Anda.';
        case 'DRIVER_AT_PICKUP':
        case 'ARRIVED_AT_STORE':
          return '$driverLabel sudah berada di ${widget.restaurantName} menunggu pesanan siap.';
        case 'IN_TRANSIT':
        case 'ON_THE_WAY':
        case 'PICKED_UP':
          final duration = _snapshot?.durationMin ?? 0;
          return 'Makanan siap! $driverLabel sedang dalam perjalanan ke ${widget.deliveryLabel} ($_deliveryAddress).'
              '${duration > 0 ? ' Estimasi perjalanan $duration mnt.' : ''}';
        case 'DELIVERED':
        case 'COMPLETED':
          return '$driverLabel telah sampai di ${widget.deliveryLabel}! Silakan ambil pesanan Anda.';
        case 'CANCELLED':
          return 'Pesanan ini telah dibatalkan.';
      }
    }
    switch (_trackingStep) {
      case 0:
        return 'Driver $_driverName sedang menuju ${widget.restaurantName}. Estimasi tiba 4 mnt.';
      case 1:
        return 'Driver sudah di restoran. Makanan sedang disiapkan oleh ${widget.restaurantName}.';
      case 2:
        return 'Makanan siap! Driver sedang dalam perjalanan ke ${widget.deliveryLabel} ($_deliveryAddress).';
      case 3:
      default:
        return 'Driver telah sampai di ${widget.deliveryLabel}! Silakan ambil pesanan Anda.';
    }
  }

  String get _driverMapMarkerLabel {
    if (_trackingStep == 3) return 'Driver Sampai';
    if (CustomerApiService.enableLocalFallback) {
      return 'Luthfi (${4 - _trackingStep} mnt)';
    }
    if (_driverId.isEmpty) {
      return 'Menunggu Driver';
    }
    final firstWord = _driverName.trim().split(RegExp(r'\s+')).first;
    final label = firstWord.isNotEmpty ? firstWord : 'Driver';
    return '$label • Aktif';
  }

  @override
  Widget build(BuildContext context) {
    if (!CustomerApiService.enableLocalFallback &&
        (!orderSession.signedIn ||
            activeOrderId == null ||
            activeOrderId != widget.orderId)) {
      return Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: widget.onBack)),
        body: Center(
          child: Text(
            _orderStatus == 'CANCELLED'
                ? 'Pesanan Dibatalkan'
                : 'Pesanan tidak tersedia.',
          ),
        ),
      );
    }
    final isDemo = CustomerApiService.enableLocalFallback;
    final snapshot = _snapshot;
    final fix = tracking.fix;
    final bool isFinished = _trackingStep == 3;
    final VoidCallback primaryAction = isFinished
        ? () => showFoodOrderCompletedDialog(
            context,
            restaurantName: widget.restaurantName,
            menuSummary: _summary,
            driverName: _driverName,
            driverPlate: _driverPlate,
            deliveryLabel: widget.deliveryLabel,
            deliveryAddress: _deliveryAddress,
            orderCode: _orderCode,
            totalPrice: widget.totalPrice,
            orderId: widget.orderId,
            onFinish: widget.onFinish,
          )
        : () => showFoodContactDriverSheet(
            context,
            orderId: widget.orderId,
            driverId: _driverId,
            driverName: _driverName,
            driverAvatarUrl: _driverAvatarUrl,
            driverPlate: _driverPlate,
            driverVehicle: _driverVehicle,
            orderStatus: _orderStatus,
          );

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            child: FoodTrackingMap(
              trackingStep: _trackingStep,
              restaurantName: snapshot?.storeName.isNotEmpty == true
                  ? snapshot!.storeName
                  : widget.restaurantName,
              deliveryAddress: _deliveryAddress,
              driverMarkerLabel: _driverMapMarkerLabel,
              allowSimulation: isDemo,
              pickupLat: snapshot?.pickupLat,
              pickupLng: snapshot?.pickupLng,
              dropoffLat: snapshot?.dropoffLat,
              dropoffLng: snapshot?.dropoffLng,
              driverLat: fix?.lat,
              driverLng: fix?.lng,
            ),
          ),
          if (!isDemo)
            IgnorePointer(child: DriverTrackingPosition(tracking: tracking)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FlexFoodHeader(
              title: 'Status Pesanan',
              onBack: widget.onBack,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: CollapsibleMapSheet(
              backgroundColor: Colors.white,
              handleColor: const Color(0xFFB8B0DC),
              maxExpandedHeightFactor: 0.65,
              expandedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              collapsedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              collapsedChild: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _currentTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: isFinished
                                ? const Color(0xFF28A745)
                                : const Color(0xFF17152B),
                          ),
                        ),
                        Text(
                          '$_summary • Rp ${widget.totalPrice}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: primaryAction,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isFinished
                          ? const Color(0xFF28A745)
                          : const Color(0xFF6B48FC),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(84, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      isFinished ? 'Selesai' : 'Hubungi',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FoodTrackingStatusCard(
                    isFinished: isFinished,
                    title: _currentTitle,
                    description: _currentDescription,
                    progressValue: progressValues[_trackingStep],
                  ),
                  const SizedBox(height: 12),
                  FoodTrackingDriverCard(
                    driverAvatarUrl: _driverAvatarUrl,
                    driverName: _driverName,
                    driverRating: _driverRating,
                    driverPlate: _driverPlate,
                    driverVehicle: _driverVehicle,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFE2DCFE),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.receipt_long_rounded,
                          size: 18,
                          color: Color(0xFF6B48FC),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _summary,
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                        Text(
                          'Rp ${widget.totalPrice}',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: SizedBox(
                      width: MediaQuery.of(context).size.width * 0.78,
                      child: ElevatedButton(
                        onPressed: primaryAction,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isFinished
                              ? const Color(0xFF28A745)
                              : const Color(0xFF6B48FC),
                          foregroundColor: Colors.white,
                          elevation: 2,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isFinished
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.headset_mic_rounded,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isFinished
                                  ? 'Pesanan Diterima (Selesai)'
                                  : 'Hubungi Driver',
                              style: GoogleFonts.roboto(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
