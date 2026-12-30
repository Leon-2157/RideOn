import 'package:rideon/core/widgets/driver_search_guard.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';
import '../header/flexfood_header.dart';
import 'food_completed_dialog.dart';
import 'food_contact_driver_sheet.dart';
import 'food_tracking_map.dart';

class FoodTrackingView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onFinish;
  final String restaurantName;
  final String foodTitle;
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
    this.cartQuantity = 1,
    this.totalPrice = 0,
    this.deliveryLabel = 'Alamat Pengantaran',
    this.deliveryAddress = '',
    this.orderId,
  });

  @override
  State<FoodTrackingView> createState() => _FoodTrackingViewState();
}

class _FoodTrackingViewState extends State<FoodTrackingView> with DriverSearchGuard<FoodTrackingView> {
  @override
  bool get isSearching => !CustomerApiService.enableLocalFallback &&
      _driverId.isEmpty && const {
        'CREATED', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING', 'COOKING', 'SEARCHING_DRIVER',
      }.contains(_orderStatus.toUpperCase());

  @override
  String? get searchOrderId => widget.orderId;

  @override
  void onSearchCancelled() => widget.onBack();

  int _trackingStep = 0;
  Timer? _timer;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverSub;
  StreamSubscription<DatabaseEvent>? _rtdbCallSub;
  late String _driverName;
  late String _driverPlate;
  late String _driverVehicle;
  String _driverId = '';
  String _trackedDriverId = '';
  double? _pickupLat;
  double? _pickupLng;
  double? _dropoffLat;
  double? _dropoffLng;
  double? _driverLat;
  double? _driverLng;
  double? _driverHeading;
  String _driverAvatarUrl = '';
  String _driverRating = '4.9';
  String _orderCode = '';
  String _orderStatus = 'CREATED';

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
    _driverName = isFallback ? 'Muhammad Luthfi Fadil' : 'Mencari Mitra Driver...';
    _driverPlate = isFallback ? 'BK 789 M' : '';
    _driverVehicle = isFallback ? 'Honda Vario 160 Hitam' : 'Menunggu konfirmasi driver';
    _orderCode = isFallback ? 'ORD-FD-882194' : (widget.orderId ?? '-');

    final id = widget.orderId ?? '';
    if (!isFallback) {
      if (id.isNotEmpty && CustomerApiService().hasSession) {
        _startLiveTracking(id);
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

  void _startLiveTracking(String orderId) {
    _fetchOrderSnapshot(orderId);
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _fetchOrderSnapshot(orderId),
    );
    _rtdbCallSub?.cancel();
    _rtdbCallSub = WebRtcCallService.listenIncomingCalls(
      orderId: orderId,
      localRole: 'CUSTOMER',
      onIncomingCall: (_) {
        if (!mounted) return;
        VoiceCallOverlay.showIncomingCallDialog(
          context,
          orderId: orderId,
          callerLabel: _driverName,
        );
      },
    );
    if (Firebase.apps.isNotEmpty) {
      _rtdbSub = FirebaseDatabase.instance
          .ref('live_orders/$orderId')
          .onValue
          .listen((event) {
        final raw = event.snapshot.value;
        if (raw is Map && mounted) {
          final status = (raw['status'] ?? '').toString();
          final dId = (raw['driver_id'] ?? '').toString();
          final dName = (raw['driver_name'] ?? '').toString();
          final dPlate = (raw['driver_plate'] ?? '').toString();
          final dVehicle = (raw['driver_vehicle_brand'] ?? '').toString();
          final dAvatar = (raw['driver_avatar_url'] ?? '').toString();
          final hadDriverId = _driverId;
          setState(() {
            if (status.isNotEmpty) {
              _orderStatus = status;
              _trackingStep = _mapBackendStatus(status);
            }
            if (dId.isNotEmpty) _driverId = dId;
            if (dName.isNotEmpty) _driverName = dName;
            if (dPlate.isNotEmpty) _driverPlate = dPlate;
            if (dVehicle.isNotEmpty) _driverVehicle = dVehicle;
            if (dAvatar.isNotEmpty) _driverAvatarUrl = dAvatar;
          });
          if (dId.isNotEmpty) {
            _subscribeDriverLocation(dId);
          }
          final needsProfileSync = dId.isNotEmpty &&
              (dId != hadDriverId ||
                  _driverName.isEmpty ||
                  _driverName == 'Mencari Mitra Driver...');
          if (needsProfileSync && dName.isEmpty) {
            unawaited(_fetchOrderSnapshot(orderId));
          }
        }
      }, onError: (_) {});
    }
  }

  Future<void> _fetchOrderSnapshot(String orderId) async {
    try {
      final CustomerOrder order = await CustomerApiService().getOrder(orderId);
      if (!mounted) return;
      setState(() {
        _orderStatus = order.status;
        _trackingStep = _mapBackendStatus(order.status);
        if (order.orderCode.isNotEmpty) _orderCode = order.orderCode;
        if (order.driverId.isNotEmpty) _driverId = order.driverId;
        if (order.driverName.isNotEmpty) _driverName = order.driverName;
        if (order.driverPlate.isNotEmpty) _driverPlate = order.driverPlate;
        if (order.driverVehicleBrand.isNotEmpty) {
          _driverVehicle = order.driverVehicleBrand;
        }
        if (order.driverAvatarUrl.isNotEmpty) {
          _driverAvatarUrl = order.driverAvatarUrl;
        }
        if (order.driverRating > 0) {
          _driverRating = order.driverRating.toStringAsFixed(1);
        }
        if (order.pickupLat != 0 || order.pickupLng != 0) {
          _pickupLat = order.pickupLat;
          _pickupLng = order.pickupLng;
        }
        if (order.dropoffLat != 0 || order.dropoffLng != 0) {
          _dropoffLat = order.dropoffLat;
          _dropoffLng = order.dropoffLng;
        }
      });
      if (order.driverId.isNotEmpty) {
        _subscribeDriverLocation(order.driverId);
      }
    } catch (_) {}
  }

  void _subscribeDriverLocation(String driverId) {
    if (Firebase.apps.isEmpty ||
        driverId.isEmpty ||
        _trackedDriverId == driverId) {
      return;
    }
    _trackedDriverId = driverId;
    _rtdbDriverSub?.cancel();
    _rtdbDriverSub = FirebaseDatabase.instance
        .ref('driver_locations/$driverId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        final heading = (raw['heading'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          setState(() {
            _driverLat = lat;
            _driverLng = lng;
            if (heading != null && heading.isFinite) {
              _driverHeading = heading;
            }
          });
        }
      }
    }, onError: (_) {});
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
    _pollTimer?.cancel();
    _rtdbSub?.cancel();
    _rtdbDriverSub?.cancel();
    _rtdbCallSub?.cancel();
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
      final driverLabel = _driverId.isNotEmpty ? _driverName : 'Mitra Driver RideOn';
      switch (_orderStatus.toUpperCase()) {
        case 'CREATED':
          return 'Pesanan Anda tercatat. Menunggu verifikasi pembayaran untuk diteruskan ke ${widget.restaurantName}.';
        case 'WAITING_STORE_CONFIRM':
          return 'Pesanan telah dikirim ke ${widget.restaurantName}. Menunggu konfirmasi dari mitra restoran.';
        case 'STORE_PREPARING':
        case 'COOKING':
          return '${widget.restaurantName} sedang memasak dan menyiapkan pesanan Anda.';
        case 'SEARCHING_DRIVER':
          return 'Mencari mitra driver terdekat untuk menjemput pesanan di ${widget.restaurantName}.';
        case 'DRIVER_ASSIGNED':
          return '$driverLabel sedang menuju ${widget.restaurantName} untuk mengambil pesanan Anda.';
        case 'DRIVER_AT_PICKUP':
        case 'ARRIVED_AT_STORE':
          return '$driverLabel sudah berada di ${widget.restaurantName} menunggu pesanan siap.';
        case 'IN_TRANSIT':
        case 'ON_THE_WAY':
        case 'PICKED_UP':
          return 'Makanan siap! $driverLabel sedang dalam perjalanan ke ${widget.deliveryLabel} (${widget.deliveryAddress}).';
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
        return 'Makanan siap! Driver sedang dalam perjalanan ke ${widget.deliveryLabel} (${widget.deliveryAddress}).';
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
    final bool isFinished = _trackingStep == 3;
    final VoidCallback primaryAction = isFinished
        ? () => showFoodOrderCompletedDialog(
              context,
              restaurantName: widget.restaurantName,
              cartQuantity: widget.cartQuantity,
              foodTitle: widget.foodTitle,
              driverName: _driverName,
              driverPlate: _driverPlate,
              deliveryLabel: widget.deliveryLabel,
              deliveryAddress: widget.deliveryAddress,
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

    return guardBack(Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            child: FoodTrackingMap(
              trackingStep: _trackingStep,
              restaurantName: widget.restaurantName,
              deliveryAddress: widget.deliveryAddress,
              driverMarkerLabel: _driverMapMarkerLabel,
              pickupLat: _pickupLat,
              pickupLng: _pickupLng,
              dropoffLat: _dropoffLat,
              dropoffLng: _dropoffLng,
              driverLat: _driverLat,
              driverLng: _driverLng,
              driverHeading: _driverHeading,
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FlexFoodHeader(
              title: 'Status Pesanan',
              onBack: isSearching ? confirmCancellation : widget.onBack,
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
                          '${widget.cartQuantity}x ${widget.foodTitle} • Rp ${widget.totalPrice}',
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
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: const Color(0xFFE2DCFE), width: 0.8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.receipt_long_rounded,
                            size: 18, color: Color(0xFF6B48FC)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${widget.cartQuantity}x ${widget.foodTitle}',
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
                  if (!isFinished &&
                      const {'IN_TRANSIT', 'ON_THE_WAY', 'PICKED_UP'}.contains(_orderStatus.toUpperCase()) &&
                      (widget.orderId?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 10),
                    Center(
                      child: SizedBox(
                        width: MediaQuery.of(context).size.width * 0.78,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final id = widget.orderId ?? '';
                            if (!CustomerApiService.enableLocalFallback &&
                                id.isNotEmpty &&
                                CustomerApiService().hasSession) {
                              try {
                                await CustomerApiService().completeOrder(id);
                              } catch (e) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Gagal menyelesaikan pesanan: $e',
                                    ),
                                  ),
                                );
                                return;
                              }
                            }
                            if (!mounted) return;
                            setState(() {
                              _orderStatus = 'COMPLETED';
                              _trackingStep = 3;
                            });
                            if (!context.mounted) return;
                            showFoodOrderCompletedDialog(
                              context,
                              restaurantName: widget.restaurantName,
                              cartQuantity: widget.cartQuantity,
                              foodTitle: widget.foodTitle,
                              driverName: _driverName,
                              driverPlate: _driverPlate,
                              deliveryLabel: widget.deliveryLabel,
                              deliveryAddress: widget.deliveryAddress,
                              orderCode: _orderCode,
                              totalPrice: widget.totalPrice,
                              orderId: widget.orderId,
                              onFinish: widget.onFinish,
                            );
                          },
                          icon: const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 18,
                          ),
                          label: Text(
                            'Pesanan Selesai (Sudah Diterima)',
                            style: GoogleFonts.roboto(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF28A745),
                            side: const BorderSide(
                              color: Color(0xFF28A745),
                              width: 1.2,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ));
  }
}
