import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/app_colors.dart';
import '../../models/order_model.dart';
import '../../services/driver_api_service.dart';
import '../../services/webrtc_call_service.dart';
import '../../widgets/driver_live_map.dart';
import '../../widgets/incoming_call_dialog.dart';
import '../account_settings/account_settings_screen.dart';
import '../activity/activity_list_screen.dart';
import '../chat/call_screen.dart';
import '../chat/chat_detail_screen.dart';
import '../chat/chat_history_screen.dart';
import '../wallet/wallet_screen.dart';

/// Enum Status Alur Pemesanan FlexFood Sesuai Figma
enum FlexFoodOrderState {
  searching, // Figma: radar driver.png (Pencarian order)
  incoming, // Figma: pemesanan makanan.png (Order baru masuk & countdown)
  pickupPin, // Figma: konfirmasi kode toko.png (Verifikasi PIN 4092 di resto)
  delivering, // Figma: pengataran.png (Menuju lokasi antar pelanggan)
  completed, // Figma: iPhone 14 & 15 Pro - 20.png (Dialog selesaikan orderan)
}

/// [RadarFlexFoodScreen]
/// Implementasi Layar Radar & Pemesanan FlexFood Driver sesuai desain Figma:
/// - Figma/HalamanRadarFlexFood/radar driver.png
/// - Figma/HalamanRadarFlexFood/pemesanan makanan.png
/// - Figma/HalamanRadarFlexFood/konfirmasi kode toko.png
/// - Figma/HalamanRadarFlexFood/pengataran.png
/// - Figma/HalamanRadarFlexFood/iPhone 14 & 15 Pro - 20.png
class RadarFlexFoodScreen extends StatefulWidget {
  final String driverName;
  final String plateNumber;
  final String? orderId;
  final OrderModel? liveOrder;
  final bool initialIsOnline;
  final FlexFoodOrderState initialOrderState;
  final bool enableRadarAnimation;
  final ValueChanged<int>? onTabSelected;
  final Future<void> Function(String address)? onOpenMaps;

  const RadarFlexFoodScreen({
    super.key,
    this.driverName = 'Joni utama',
    this.plateNumber = 'BK 4892 ABC',
    this.orderId,
    this.liveOrder,
    this.initialIsOnline = true,
    this.initialOrderState = FlexFoodOrderState.searching,
    this.enableRadarAnimation = true,
    this.onTabSelected,
    this.onOpenMaps,
  });

  @override
  State<RadarFlexFoodScreen> createState() => _RadarFlexFoodScreenState();
}

class _RadarFlexFoodScreenState extends State<RadarFlexFoodScreen>
    with SingleTickerProviderStateMixin {
  late bool _isOnline;
  late FlexFoodOrderState _orderState;
  int _currentTabIndex = 0; // Default: Tab 0 (Radar)

  // Radar Animation Controller
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // Countdown timer untuk orderan masuk
  int _countdownSeconds = 16;
  Timer? _countdownTimer;
  Timer? _orderStatusPollTimer;
  StreamSubscription<DatabaseEvent>? _orderRtdbSub;
  WebRtcCallService? _incomingCallWatcher;
  bool _incomingCallDialogOpen = false;

  // Data Resto & Pengantaran asli dari widget.liveOrder
  String get _storeName {
    final live = widget.liveOrder;
    if (live != null && live.storeName.isNotEmpty) return live.storeName;
    if (live != null && live.pickupAddress.isNotEmpty) return live.pickupAddress;
    return 'Resto Mitra RideOn';
  }

  String get _customerAddress {
    final live = widget.liveOrder;
    if (live == null || live.deliveryAddress.isEmpty) return '-';
    final name = live.customerName.trim();
    if (name.isNotEmpty &&
        !live.deliveryAddress.toLowerCase().contains(name.toLowerCase())) {
      return '${live.deliveryAddress} ($name)';
    }
    return live.deliveryAddress;
  }

  String get _earningText {
    final live = widget.liveOrder;
    if (live == null) return 'Rp 0';
    final amount = live.driverNetEarning > 0
        ? live.driverNetEarning
        : (live.deliveryFee > 0 ? live.deliveryFee : 0);
    final str = amount.toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i != 0) buffer.write('.');
    }
    return 'Rp ${buffer.toString().split('').reversed.join()}';
  }

  String get _tripDetails {
    final live = widget.liveOrder;
    if (live != null && live.distanceKm > 0) {
      final mins = (live.distanceKm * 2.5).ceil().clamp(3, 90);
      return 'Total Jarak Tempuh: ${live.distanceKm.toStringAsFixed(1)} km Estimasi: $mins menit';
    }
    return 'Total Jarak Tempuh: -';
  }

  String get _pinCode {
    final live = widget.liveOrder;
    final seed = (live?.orderCode.isNotEmpty == true)
        ? live!.orderCode
        : (widget.orderId ?? live?.id ?? '');
    final clean =
        seed.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.isEmpty) return '-';
    int h = 0;
    for (final code in clean.codeUnits) {
      h = (h * 31 + code) & 0x7fffffff;
    }
    final pin = (1000 + (h % 9000)).toString();
    return pin.split('').join(' ');
  }

  String get _orderId {
    final live = widget.liveOrder;
    if (live != null && live.orderCode.isNotEmpty) return 'ID : ${live.orderCode}';
    final id = widget.orderId ?? live?.id ?? '';
    return id.isNotEmpty ? 'ID : #$id' : '-';
  }

  @override
  void initState() {
    super.initState();
    _isOnline = widget.initialIsOnline;
    _orderState = widget.initialOrderState;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    if (widget.enableRadarAnimation) {
      _pulseController.repeat();
    }

    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeOut,
    );

    if (_orderState == FlexFoodOrderState.incoming &&
        widget.enableRadarAnimation) {
      _startCountdown();
    }
    _startOrderStatusSync();
    _startIncomingCallWatcher();
  }

  void _startIncomingCallWatcher() {
    final oid = (widget.orderId ?? widget.liveOrder?.id ?? '').trim();
    if (oid.isEmpty || Firebase.apps.isEmpty) return;
    _incomingCallWatcher?.stopListeningIncomingCalls();
    _incomingCallWatcher = WebRtcCallService();
    _incomingCallWatcher!.listenIncomingCalls(
      orderId: oid,
      selfRole: 'DRIVER',
      onIncomingCall: (_) {
        if (!mounted || _incomingCallDialogOpen) return;
        _incomingCallDialogOpen = true;
        final caller = widget.liveOrder?.customerName.trim().isNotEmpty == true
            ? widget.liveOrder!.customerName.trim()
            : 'Pelanggan RideOn';
        showDriverIncomingCallDialog(
          context,
          orderId: oid,
          callerName: caller,
        ).whenComplete(() {
          _incomingCallDialogOpen = false;
        });
      },
      onCallEnded: () {
        if (_incomingCallDialogOpen && mounted) {
          _incomingCallDialogOpen = false;
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        }
      },
    );
  }

  void _startOrderStatusSync() {
    final oid = (widget.orderId ?? widget.liveOrder?.id ?? '').trim();
    if (oid.isEmpty || !DriverApiService().hasSession) return;

    void handleRemoteStatus(String rawStatus) {
      if (!mounted) return;
      final st = rawStatus.trim().toUpperCase();
      if (st == 'COMPLETED' && _orderState != FlexFoodOrderState.completed) {
        _orderStatusPollTimer?.cancel();
        _orderRtdbSub?.cancel();
        setState(() => _orderState = FlexFoodOrderState.completed);
      } else if (st == 'CANCELLED') {
        _orderStatusPollTimer?.cancel();
        _orderRtdbSub?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pesanan dibatalkan oleh pelanggan.')),
        );
        Navigator.of(context).maybePop();
      }
    }

    if (Firebase.apps.isNotEmpty) {
      try {
        _orderRtdbSub?.cancel();
        _orderRtdbSub = FirebaseDatabase.instance
            .ref('live_orders/$oid')
            .onValue
            .listen((event) {
          final raw = event.snapshot.value;
          if (raw is Map && raw['status'] != null) {
            handleRemoteStatus(raw['status'].toString());
          }
        }, onError: (_) {});
      } catch (_) {}
    }

    _orderStatusPollTimer?.cancel();
    _orderStatusPollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!mounted || _orderState == FlexFoodOrderState.completed) {
        _orderStatusPollTimer?.cancel();
        return;
      }
      try {
        final latest = await DriverApiService().getOrder(oid);
        handleRemoteStatus(latest.status);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _countdownTimer?.cancel();
    _orderStatusPollTimer?.cancel();
    _orderRtdbSub?.cancel();
    unawaited(_incomingCallWatcher?.stopListeningIncomingCalls());
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownSeconds = 16;
    if (!widget.enableRadarAnimation) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_countdownSeconds > 1) {
          _countdownSeconds--;
        } else {
          timer.cancel();
          _orderState = FlexFoodOrderState.searching;
        }
      });
    });
  }

  void _toggleOnlineStatus(bool value) {
    setState(() {
      _isOnline = value;
      if (!_isOnline) {
        _orderState = FlexFoodOrderState.searching;
        _countdownTimer?.cancel();
        _pulseController.stop();
      } else if (widget.enableRadarAnimation) {
        _pulseController.repeat();
      }
    });
  }

  void _acceptOrder() {
    _countdownTimer?.cancel();
    setState(() {
      _orderState = FlexFoodOrderState.pickupPin;
    });
  }

  void _rejectOrder() {
    _countdownTimer?.cancel();
    setState(() {
      _orderState = FlexFoodOrderState.searching;
    });
  }

  void _verifyPinAndPickup() {
    if (widget.orderId != null && DriverApiService().hasSession) {
      unawaited(
        DriverApiService()
            .updateOrderStatus(widget.orderId!, 'IN_TRANSIT')
            .then((_) {}, onError: (_) {}),
      );
    }
    setState(() {
      _orderState = FlexFoodOrderState.delivering;
    });
  }

  Future<void> _completeOrder() async {
    if (widget.orderId != null && DriverApiService().hasSession) {
      try {
        await DriverApiService().updateOrderStatus(widget.orderId!, 'DELIVERED');
      } catch (_) {}
      try {
        await DriverApiService().completeOrder(widget.orderId!);
      } catch (_) {}
      if (!mounted) return;
    }
    setState(() {
      _orderState = FlexFoodOrderState.completed;
    });
  }

  void _dismissCompletedOrder() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _orderState = FlexFoodOrderState.searching;
    });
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

    if (index == 1) {
      Navigator.of(context).pushReplacement(
        _createNavBarRoute(const ActivityListScreen()),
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

  bool get _isHandlingOrder =>
      _orderState == FlexFoodOrderState.incoming ||
      _orderState == FlexFoodOrderState.pickupPin ||
      _orderState == FlexFoodOrderState.delivering;

  @override
  Widget build(BuildContext context) {
    final bool lockOrder = _isHandlingOrder;
    return PopScope(
      canPop: !lockOrder,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && lockOrder) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selesaikan pesanan terlebih dahulu sebelum keluar.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // 1. Layer Peta Satelit / Background Radar
          Positioned.fill(
            child: _buildMapBackground(),
          ),

          // 4. Header Top Cards (Driver Profile & GPS SIAP)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTopHeaderRow(),
                    const SizedBox(height: 12),
                    _buildOnlineStatusCard(),
                  ],
                ),
              ),
            ),
          ),

          // 5. Floating Bottom Content sesuai State
          Positioned(
            left: 0,
            right: 0,
            bottom: (lockOrder ? 16.0 : 70.0) +
                MediaQuery.of(context).padding.bottom,
            child: _buildBottomOrderContent(),
          ),

          // 6. Dialog Penyelesaian Orderan (Figma: iPhone 14 & 15 Pro - 20.png)
          if (_orderState == FlexFoodOrderState.completed)
            Positioned.fill(
              child: _buildCompletionDialog(),
            ),

          // 7. Bottom Navigation Bar (disembunyikan saat fokus mengerjakan orderan)
          if (!lockOrder)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildBottomNavigationBar(),
            ),
        ],
      ),
      ),
    );
  }

  /// 1. Tampilan Background Peta Realtime (OpenStreetMap)
  Widget _buildMapBackground() {
    return Stack(
      fit: StackFit.expand,
      children: [
        DriverLiveMap(
          pickupLat: widget.liveOrder?.pickupLat,
          pickupLng: widget.liveOrder?.pickupLng,
          dropoffLat: widget.liveOrder?.dropoffLat,
          dropoffLng: widget.liveOrder?.dropoffLng,
          showRoute: _orderState != FlexFoodOrderState.searching,
        ),

        // Pin Titik Pengemudi (Pusat Radar)
        Center(
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: const Color(0xFF00FF66),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00FF66).withValues(alpha: 0.6),
                  blurRadius: 10,
                  spreadRadius: 3,
                ),
              ],
            ),
          ),
        ),

        // POI Marker 1: Resto
        if (_orderState == FlexFoodOrderState.searching)
          Positioned(
            left: 24,
            bottom: 230,
            child: _buildPoiMarker(
              title: _storeName,
              icon: Icons.restaurant_rounded,
              color: const Color(0xFFFF9800),
            ),
          ),

        // POI Marker 2: Warung Kopi / Cek Dewan
        if (_orderState == FlexFoodOrderState.searching)
          Positioned(
            right: 20,
            bottom: 210,
            child: _buildPoiMarker(
              title: 'Warung m... cek dewan\nBaru dilihat',
              icon: Icons.coffee_rounded,
              color: const Color(0xFFFF9800),
            ),
          ),
      ],
    );
  }

  /// Marker POI Khusus Resto/Cafe di Peta
  Widget _buildPoiMarker({
    required String title,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Icon(
            icon,
            color: Colors.white,
            size: 16,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  /// 2. Animasi Gelombang Radar Konsentris
  Widget _buildRadarPulseAnimation() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        final progress = _pulseAnimation.value;
        return SizedBox(
          width: 320,
          height: 320,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Ring 1 (Terdalam)
              Container(
                width: 110 + (progress * 40),
                height: 110 + (progress * 40),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF6B48FC).withValues(
                      alpha: (1.0 - progress) * 0.7,
                    ),
                    width: 2.5,
                  ),
                ),
              ),
              // Ring 2 (Tengah)
              Container(
                width: 170 + (progress * 50),
                height: 170 + (progress * 50),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF00FF66).withValues(
                      alpha: (1.0 - progress) * 0.6,
                    ),
                    width: 2.0,
                  ),
                ),
              ),
              // Ring 3 (Terluar)
              Container(
                width: 230 + (progress * 60),
                height: 230 + (progress * 60),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF6B48FC).withValues(
                      alpha: (1.0 - progress) * 0.45,
                    ),
                    width: 1.5,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 3. Hotspot Badge "Area sibuk"
  Widget _buildBusyAreaBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF17152B).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFFFFB300).withValues(alpha: 0.7),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: Color(0xFFFFB300),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.signal_cellular_alt_rounded,
              color: Color(0xFF17152B),
              size: 14,
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Area sibuk',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  /// 4. Top Header Row: Profile Pill & GPS SIAP
  Widget _buildTopHeaderRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Driver Profile Pill (Bisa ditap ke Account Settings)
        InkWell(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const AccountSettingsScreen(),
              ),
            );
          },
          borderRadius: BorderRadius.circular(30),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF6B48FC).withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/driver_avatar.png',
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.person, color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.driverName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      widget.plateNumber,
                      style: const TextStyle(
                        color: Color(0xFFC6BCFF),
                        fontWeight: FontWeight.w600,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),

        // GPS SIAP Indicator Pill
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFBCA6FF),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'GPS SIAP',
                style: TextStyle(
                  color: Color(0xFF17152B),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              SizedBox(width: 6),
              Icon(
                Icons.location_on_rounded,
                color: Color(0xFF6B48FC),
                size: 16,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Kartu Status Online / Offline
  Widget _buildOnlineStatusCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFA58BFF),
            Color(0xFFBCA6FF),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6B48FC).withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _isOnline
                    ? AppColors.onlineGreen.withValues(alpha: 0.35)
                    : Colors.grey.shade300,
                width: 1.5,
              ),
            ),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: _isOnline
                    ? AppColors.onlineGreen
                    : const Color(0xFF888888),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isOnline ? 'Status: Online' : 'Status: Offline',
                  style: TextStyle(
                    color: _isOnline
                        ? AppColors.onlineGreenDark
                        : const Color(0xFF17152B),
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _isOnline ? 'Geser tombol untuk off' : 'Geser tombol untuk on',
                  style: const TextStyle(
                    color: Color(0xFF33296B),
                    fontWeight: FontWeight.w500,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: _isOnline,
            onChanged: _toggleOnlineStatus,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.onlineGreen,
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: Colors.grey.shade400,
          ),
        ],
      ),
    );
  }

  /// 5. Bottom Order Content Sesuai State
  Widget _buildBottomOrderContent() {
    if (!_isOnline) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF17152B).withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(30),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.power_settings_new_rounded,
                  color: Color(0xFFC6BCFF), size: 18),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Anda sedang Offline. Aktifkan status untuk bekerja.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    switch (_orderState) {
      case FlexFoodOrderState.searching:
        return _buildSearchingFloatingPill();
      case FlexFoodOrderState.incoming:
        return _buildIncomingFoodOrderModal();
      case FlexFoodOrderState.pickupPin:
        return _buildStorePinModal();
      case FlexFoodOrderState.delivering:
        return _buildDeliveringCard();
      case FlexFoodOrderState.completed:
        return const SizedBox.shrink();
    }
  }

  /// State Searching: Floating Pill "Mencari orderan terbaik..."
  Widget _buildSearchingFloatingPill() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: InkWell(
        onTap: () {
          // Hanya menunggu orderan nyata dari backend (simulasi dummy dinonaktifkan)
        },
        borderRadius: BorderRadius.circular(30),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: widget.enableRadarAnimation
                    ? const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                      )
                    : const Icon(
                        Icons.radar,
                        size: 18,
                        color: Color(0xFF6B48FC),
                      ),
              ),
              const SizedBox(width: 14),
              const Flexible(
                child: Text(
                  'Mencari orderan terbaik...',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFF17152B),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// State Incoming: Modal Orderan Makanan Masuk (pemesanan makanan.png)
  Widget _buildIncomingFoodOrderModal() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF6B48FC),
            Color(0xFF8B6EF8),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),

          // Badge "ORDERAN BARU MASUK!"
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF17152B),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'ORDERAN BARU MASUK!',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Header Row: PESAN MAKANAN & Countdown Detik
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'PESAN MAKANAN',
                  style: TextStyle(
                    color: Color(0xFF6B48FC),
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
              Text(
                '$_countdownSeconds Detik',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Card 1: Pendapatan Bersih
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pendapatan Bersih',
                        style: TextStyle(
                          color: Color(0xFF00A859),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _earningText,
                        style: const TextStyle(
                          color: Color(0xFF00A859),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F8F0),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF00A859).withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Text(
                    'Non-Tunai (E-Wallet)',
                    style: TextStyle(
                      color: Color(0xFF00A859),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Card 2: Lokasi Resto & Antar Customer
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Titik Resto
                Row(
                  children: [
                    const Icon(
                      Icons.radio_button_checked,
                      color: Color(0xFF00A859),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _storeName,
                        style: const TextStyle(
                          color: Color(0xFF17152B),
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    _buildKlikMapsButton(
                      key: const Key('btn_maps_resto'),
                      onTap: () => _openMaps(_storeName),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Titik Antar
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_rounded,
                      color: Color(0xFF6B48FC),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _customerAddress,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF555555),
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    _buildKlikMapsButton(
                      key: const Key('btn_maps_destination'),
                      onTap: () => _openMaps(_customerAddress),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(color: Color(0xFFEEEEEE)),
                const SizedBox(height: 4),

                // Total Jarak & Estimasi
                Text(
                  _tripDetails,
                  style: const TextStyle(
                    color: Color(0xFF777777),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Bottom Action Buttons: SKIP>> & Terima Order Belanja
          Row(
            children: [
              // SKIP Button
              Expanded(
                flex: 2,
                child: InkWell(
                  onTap: _rejectOrder,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(
                      child: Text(
                        'SKIP>>',
                        style: TextStyle(
                          color: Color(0xFF6B48FC),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Terima Order Belanja Button
              Expanded(
                flex: 3,
                child: InkWell(
                  onTap: _acceptOrder,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF17152B),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(
                      child: Text(
                        'Terima Order Belanja',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Tombol Hijau "Klik Maps" Sesuai Desain Figma
  Widget _buildKlikMapsButton({
    required VoidCallback onTap,
    Key? key,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFD5F5E3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Klik Maps',
            style: TextStyle(
              color: Color(0xFF008744),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  /// Buka aplikasi Google Maps atau peta eksternal langsung menuju alamat target
  Future<void> _openMaps(String address) async {
    if (widget.onOpenMaps != null) {
      await widget.onOpenMaps!(address);
      return;
    }

    final encoded = Uri.encodeComponent(address);
    final geoUri = Uri.parse('geo:0,0?q=$encoded');
    final googleMapsAppUri = Uri.parse('google.navigation:q=$encoded');
    final googleMapsWebUri =
        Uri.parse('https://www.google.com/maps/search/?api=1&query=$encoded');

    try {
      if (await canLaunchUrl(googleMapsAppUri)) {
        await launchUrl(googleMapsAppUri, mode: LaunchMode.externalApplication);
        return;
      }
      if (await canLaunchUrl(geoUri)) {
        await launchUrl(geoUri, mode: LaunchMode.externalApplication);
        return;
      }
      if (await canLaunchUrl(googleMapsWebUri)) {
        await launchUrl(googleMapsWebUri, mode: LaunchMode.externalApplication);
        return;
      }
      await launchUrl(googleMapsWebUri);
    } catch (e) {
      debugPrint('Tidak dapat membuka Google Maps: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Tidak dapat membuka Google Maps untuk: $address'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  /// State Pickup PIN: Modal Konfirmasi Kode Toko PIN 4092 (konfirmasi kode toko.png)
  Widget _buildStorePinModal() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF6B48FC),
            Color(0xFF8B6EF8),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),

          // Spinner Indikator Loading
          SizedBox(
            width: 32,
            height: 32,
            child: widget.enableRadarAnimation
                ? const CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  )
                : const Icon(
                    Icons.check_circle_outline,
                    color: Colors.white,
                    size: 28,
                  ),
          ),
          const SizedBox(height: 14),

          // Card 1: TUNJUKKAN / SEBUTKAN PIN KE KASIR TOKO & Digit 4 0 9 2
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Text(
                  'TUNJUKKAN / SEBUTKAN PIN KE KASIR TOKO',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF17152B),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _pinCode,
                  style: const TextStyle(
                    color: Color(0xFF17152B),
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 8.0,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Kasir wajib memasukkan 4 angka ini sebelum diserahkan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF666666),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Card 2: Rincian Menu Makanan (asli dari widget.liveOrder.items)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.liveOrder != null &&
                    widget.liveOrder!.items.isNotEmpty)
                  ...widget.liveOrder!.items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${item.qty}x ${item.name}',
                        style: const TextStyle(
                          color: Color(0xFF17152B),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                else
                  Text(
                    widget.liveOrder?.storeName.isNotEmpty == true
                        ? 'Pesanan di ${widget.liveOrder!.storeName}'
                        : 'Rincian menu belum tersedia',
                    style: const TextStyle(
                      color: Color(0xFF17152B),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _orderId,
                    style: const TextStyle(
                      color: Color(0xFF777777),
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Tombol Konfirmasi Kasir
          InkWell(
            onTap: _verifyPinAndPickup,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: BoxDecoration(
                color: const Color(0xFF17152B),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Center(
                child: Text(
                  'Kasir Sudah Verifikasi PIN & Makanan Diterima',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// State Delivering: Floating Card Lokasi Pengantaran (pengataran.png)
  Widget _buildDeliveringCard() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1A34).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.2),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Card Putih: Lokasi Pengataran
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lokasi pengataran',
                        style: TextStyle(
                          color: Color(0xFF17152B),
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _customerAddress,
                        style: const TextStyle(
                          color: Color(0xFF555555),
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildKlikMapsButton(
                  key: const Key('btn_maps_delivering'),
                  onTap: () => _openMaps(_customerAddress),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Teks Keterangan Pelanggan
          const Text(
            'Setelah Customer mengkonfirmasi pesanan di terima otomatis bali ke radar.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 12,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 16),

          // Tombol Aksi Telepon & Chat Lingkaran Sesuai Figma
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Tombol Call Hijau Lingkaran Putih
              InkWell(
                key: const Key('btn_call_customer'),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => CallScreen(
                        customerName: widget.liveOrder?.customerName.isNotEmpty == true
                            ? widget.liveOrder!.customerName
                            : (widget.liveOrder?.customerName.isNotEmpty == true
                                ? widget.liveOrder!.customerName
                                : 'Pelanggan'),
                        avatarInitials: 'F',
                        orderId: widget.orderId,
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(28),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.phone,
                    color: Color(0xFF00A859),
                    size: 26,
                  ),
                ),
              ),
              const SizedBox(width: 24),

              // Tombol Chat Ungu Lingkaran
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => ChatDetailScreen(
                        customerName:
                            (widget.liveOrder?.customerName.isNotEmpty == true
                                ? widget.liveOrder!.customerName
                                : 'Pelanggan'),
                        avatarInitials: 'F',
                        orderId: widget.orderId,
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(28),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: Color(0xFFC6BCFF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat_bubble,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Tombol Selesaikan Pengantaran
          InkWell(
            onTap: _completeOrder,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'SELESAIKAN PENGANTARAN',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 6. Dialog Penyelesaian Orderan (Figma: iPhone 14 & 15 Pro - 20.png)
  Widget _buildCompletionDialog() {
    return Container(
      color: Colors.black.withValues(alpha: 0.65),
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon Checklist Hijau Lingkaran
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F8F0),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF00A859).withValues(alpha: 0.3),
                    width: 3,
                  ),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF00A859),
                  size: 36,
                ),
              ),
              const SizedBox(height: 16),

              // Title "Selesaikan Orderan"
              const Text(
                'Selesaikan Orderan',
                style: TextStyle(
                  color: Color(0xFF17152B),
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
              const SizedBox(height: 8),

              // Subtitle
              const Text(
                'Barang telah diantarkan dengan selamat, tekan tombol selesai untuk kembali keradar dan mencari orderan baru.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF666666),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),

              // Card Transaksi
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    _buildDialogRow('ID Transaksi', _orderId),
                    const SizedBox(height: 8),
                    _buildDialogRow(
                      'Tanggal & Jam',
                      widget.liveOrder?.createdAt.isNotEmpty == true
                          ? widget.liveOrder!.createdAt
                          : 'Hari ini',
                    ),
                    const SizedBox(height: 8),
                    _buildDialogRow('Biaya', _earningText, isBold: true),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Tombol Selesai
              InkWell(
                onTap: _dismissCompletedOrder,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(
                    child: Text(
                      'Selesai',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDialogRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF777777),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: const Color(0xFF17152B),
              fontSize: isBold ? 14 : 12,
              fontWeight: isBold ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  /// 7. Bottom Navigation Bar Sesuai Desain Figma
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
              _buildNavItem(
                index: 0,
                icon: Icons.radar,
                label: 'Radar',
              ),
              _buildNavItem(
                index: 1,
                icon: Icons.receipt_long_rounded,
                label: 'Aktivitas',
              ),
              _buildNavItem(
                index: 2,
                icon: Icons.account_balance_wallet_rounded,
                label: 'Dompet',
              ),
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
