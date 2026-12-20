import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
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
    this.totalPrice = 37000,
    this.deliveryLabel = 'Rumah',
    this.deliveryAddress = 'Jl. Brawl No. 77',
    this.orderId,
  });

  @override
  State<FoodTrackingView> createState() => _FoodTrackingViewState();
}

class _FoodTrackingViewState extends State<FoodTrackingView> {
  int _trackingStep = 0;
  Timer? _timer;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  String _driverName = 'Muhammad Luthfi Fadil';
  String _driverPlate = 'BK 789 M';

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
    final id = widget.orderId ?? '';
    if (id.isNotEmpty &&
        CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback) {
      _startLiveTracking(id);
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
    if (Firebase.apps.isNotEmpty) {
      _rtdbSub = FirebaseDatabase.instance
          .ref('live_orders/$orderId')
          .onValue
          .listen((event) {
        final raw = event.snapshot.value;
        if (raw is Map && mounted) {
          final status = (raw['status'] ?? '').toString();
          final dName = (raw['driver_name'] ?? '').toString();
          final dPlate = (raw['driver_plate'] ?? '').toString();
          setState(() {
            if (status.isNotEmpty) _trackingStep = _mapBackendStatus(status);
            if (dName.isNotEmpty) _driverName = dName;
            if (dPlate.isNotEmpty) _driverPlate = dPlate;
          });
        }
      }, onError: (_) {});
    }
  }

  Future<void> _fetchOrderSnapshot(String orderId) async {
    try {
      final CustomerOrder order = await CustomerApiService().getOrder(orderId);
      if (!mounted) return;
      setState(() {
        _trackingStep = _mapBackendStatus(order.status);
        if (order.driverName.isNotEmpty) _driverName = order.driverName;
        if (order.driverPlate.isNotEmpty) _driverPlate = order.driverPlate;
      });
    } catch (_) {}
  }

  int _mapBackendStatus(String status) {
    switch (status.toUpperCase()) {
      case 'COMPLETED':
        return 3;
      case 'IN_TRANSIT':
      case 'DELIVERED':
      case 'ON_THE_WAY':
      case 'PICKED_UP':
        return 2;
      case 'SEARCHING_DRIVER':
      case 'DRIVER_ASSIGNED':
      case 'DRIVER_AT_PICKUP':
      case 'ARRIVED_AT_STORE':
      case 'STORE_PREPARING':
      case 'COOKING':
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

  void _openContactDriverSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2DCFE),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Hubungi $_driverName',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
              const SizedBox(height: 18),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE8FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.chat_bubble_rounded,
                      color: Color(0xFF6B48FC), size: 22),
                ),
                title: Text(
                  'Kirim Pesan Chat',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF17152B),
                  ),
                ),
                subtitle: Text(
                  'Gratis via koneksi internet aplikasi',
                  style: GoogleFonts.roboto(
                      fontSize: 11, color: const Color(0xFF6B6680)),
                ),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Color(0xFF6B6680)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (context) => ChatScreen(
                              showBackButton: true,
                              orderId: widget.orderId,
                            )),
                  );
                },
              ),
              const Divider(height: 1, color: Color(0xFFF1EEFF)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4F7DF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.phone_rounded,
                      color: Color(0xFF28A745), size: 22),
                ),
                title: Text(
                  'Panggilan Suara Driver',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF17152B),
                  ),
                ),
                subtitle: Text(
                  'Panggilan langsung ke driver pengantar',
                  style: GoogleFonts.roboto(
                      fontSize: 11, color: const Color(0xFF6B6680)),
                ),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Color(0xFF6B6680)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showGeneralDialog(
                    context: context,
                    barrierDismissible: true,
                    barrierLabel: 'VoiceCall',
                    barrierColor: Colors.black.withValues(alpha: 0.35),
                    transitionDuration: const Duration(milliseconds: 300),
                    pageBuilder: (dialogContext, anim1, anim2) {
                      return VoiceCallOverlay(
                        orderId: widget.orderId,
                        peerName: _driverName,
                      );
                    },
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showOrderCompletedDialog(BuildContext context) {
    int givenDriverRating = 0;
    int givenRestoRating = 0;

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'OrderCompletedDialog',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (dialogContext, anim1, anim2) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final hasRatedBoth = givenDriverRating > 0 && givenRestoRating > 0;

            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 26),
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Lingkaran centang hijau
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F9EE),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF6CE19B),
                              width: 2,
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.check_rounded,
                              color: Color(0xFF27AE60),
                              size: 30,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text(
                          'Pesanan Selesai!',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Makanan telah sampai dan diterima dengan baik.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Rincian Order Card
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9F8FD),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFE8E5F5),
                              width: 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildDetailRow('Restoran', widget.restaurantName),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                  'Menu', '${widget.cartQuantity}x ${widget.foodTitle}'),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                  'Driver', '$_driverName ($_driverPlate)'),
                              const SizedBox(height: 6),
                              _buildDetailRow('Alamat',
                                  '${widget.deliveryLabel} (${widget.deliveryAddress})'),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Divider(
                                  height: 1,
                                  color: Color(0xFFECEAF5),
                                ),
                              ),
                              Center(
                                child: Column(
                                  children: [
                                    Text(
                                      'Nomor Orderan',
                                      style: GoogleFonts.roboto(
                                        fontSize: 10.5,
                                        color: const Color(0xFF6B6680),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'ORD-FD-882194',
                                      style: GoogleFonts.poppins(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                        color: const Color(0xFF17152B),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Total Pembayaran',
                                      style: GoogleFonts.roboto(
                                        fontSize: 10.5,
                                        color: const Color(0xFF6B6680),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'Rp ${widget.totalPrice}',
                                      style: GoogleFonts.poppins(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF6B48FC),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 1. Bintang Penilaian Toko / Restoran
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Beri Nilai Restoran',
                              style: GoogleFonts.roboto(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            if (givenRestoRating > 0)
                              Text(
                                '$givenRestoRating / 5',
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(5, (index) {
                            final starIndex = index + 1;
                            final isFilled = starIndex <= givenRestoRating;
                            return GestureDetector(
                              onTap: () {
                                setDialogState(() {
                                  givenRestoRating = starIndex;
                                });
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  isFilled
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  size: 28,
                                  color: isFilled
                                      ? const Color(0xFFF1C40F)
                                      : const Color(0xFFC7BCFE),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 10),

                        // 2. Bintang Penilaian Driver
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Beri Nilai Driver',
                              style: GoogleFonts.roboto(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            if (givenDriverRating > 0)
                              Text(
                                '$givenDriverRating / 5',
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B48FC),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(5, (index) {
                            final starIndex = index + 1;
                            final isFilled = starIndex <= givenDriverRating;
                            return GestureDetector(
                              onTap: () {
                                setDialogState(() {
                                  givenDriverRating = starIndex;
                                });
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  isFilled
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  size: 28,
                                  color: isFilled
                                      ? const Color(0xFFF1C40F)
                                      : const Color(0xFFC7BCFE),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 16),

                        // Button Selesai (Aktif jika kedua bintang toko & driver sudah dinilai)
                        GestureDetector(
                          onTap: hasRatedBoth
                              ? () async {
                                  final orderId = widget.orderId ?? '';
                                  if (orderId.isNotEmpty &&
                                      CustomerApiService().hasSession &&
                                      !CustomerApiService.enableLocalFallback) {
                                    try {
                                      await CustomerApiService().submitRating(
                                        orderId,
                                        driverScore: givenDriverRating,
                                        storeScore: givenRestoRating,
                                      );
                                    } catch (_) {}
                                  }
                                  if (dialogContext.mounted) {
                                    Navigator.of(dialogContext).pop();
                                  }
                                  widget.onFinish();
                                }
                              : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            height: 44,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: hasRatedBoth
                                  ? const Color(0xFF17152B)
                                  : const Color(0xFFC4C2CF),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: hasRatedBoth
                                  ? [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.15),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                hasRatedBoth
                                    ? 'Selesai'
                                    : 'Beri Rating Restoran & Driver',
                                style: GoogleFonts.roboto(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            color: const Color(0xFF6B6680),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF17152B),
            ),
          ),
        ),
      ],
    );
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

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            child: FoodTrackingMap(
              trackingStep: _trackingStep,
              restaurantName: widget.restaurantName,
              deliveryAddress: widget.deliveryAddress,
              driverMarkerLabel: _driverMapMarkerLabel,
            ),
          ),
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
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Handle Bar
                          Center(
                            child: Container(
                              width: 44,
                              height: 4,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2DCFE),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Status Header & Live Progress
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF7F5FF),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: const Color(0xFFE2DCFE), width: 1),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isFinished
                                            ? const Color(0xFFD4F7DF)
                                            : const Color(0xFFEDE8FF),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        isFinished
                                            ? Icons.check_circle_rounded
                                            : Icons.delivery_dining_rounded,
                                        size: 22,
                                        color: isFinished
                                            ? const Color(0xFF28A745)
                                            : const Color(0xFF6B48FC),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            statusTitles[_trackingStep],
                                            style: GoogleFonts.poppins(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: const Color(0xFF17152B),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _currentDescription,
                                            style: GoogleFonts.roboto(
                                              fontSize: 11,
                                              color: const Color(0xFF6B6680),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: progressValues[_trackingStep],
                                    backgroundColor: const Color(0xFFE2DCFE),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      isFinished
                                          ? const Color(0xFF28A745)
                                          : const Color(0xFF6B48FC),
                                    ),
                                    minHeight: 6,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Driver Card (Luthfi Fadil + BK 789 M - Tanpa tombol ganda)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: const Color(0xFFE2DCFE), width: 1),
                            ),
                            child: Row(
                              children: [
                                Stack(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: const Color(0xFF6B48FC),
                                            width: 1.5),
                                        image: const DecorationImage(
                                          image: AssetImage(
                                              AppAssets.driverLuthfi),
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      bottom: 0,
                                      right: 0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 3, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: const Row(
                                          children: [
                                            Icon(Icons.star_rounded,
                                                size: 11,
                                                color: Color(0xFFFFB300)),
                                            Text(
                                              '4.9',
                                              style: TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF17152B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _driverName,
                                        style: GoogleFonts.poppins(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF17152B),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF1B1832),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              _driverPlate,
                                              style: const TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Honda Vario 160 Hitam',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.roboto(
                                                fontSize: 11,
                                                color: const Color(0xFF6B6680),
                                              ),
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
                          const SizedBox(height: 12),

                          // Rincian Pesanan Singkat Nyata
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

                          // Tombol Utama Profesional (Panjang lebih ringkas & proporsional)
                          Center(
                            child: SizedBox(
                              width: MediaQuery.of(context).size.width * 0.78,
                              child: ElevatedButton(
                                onPressed: isFinished
                                    ? () => _showOrderCompletedDialog(context)
                                    : () => _openContactDriverSheet(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isFinished
                                      ? const Color(0xFF28A745)
                                      : const Color(0xFF6B48FC),
                                  foregroundColor: Colors.white,
                                  elevation: 2,
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 12),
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
