import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../services/location_service.dart';
import '../../constants/app_colors.dart';
import '../../models/order_model.dart';
import '../../services/driver_api_service.dart';
import '../../services/driver_service.dart';
import '../../services/driver_call_manager.dart';
import '../../services/webrtc_call_service.dart';
import '../../widgets/driver_avatar_image.dart';
import '../../widgets/driver_live_map.dart';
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
  final ValueNotifier<Position?>? driverPosition;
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
    this.driverPosition,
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

  String _pickupPin = '';
  bool _refreshing = false;
  bool _isCompletingOrder = false;
  bool _isDeliveringCardCollapsed = false;
  double _deliveringDragDelta = 0.0;
  final _location = LocationService();
  Position? _position;

  String get _oid => (widget.orderId ?? widget.liveOrder?.id ?? '').trim();

  String get _mapTarget {
    final live = widget.liveOrder;
    final delivery = _orderState == FlexFoodOrderState.delivering;
    final lat = delivery ? live?.dropoffLat : live?.pickupLat;
    final lng = delivery ? live?.dropoffLng : live?.pickupLng;
    if (lat != null && lng != null && (lat != 0 || lng != 0)) {
      return '$lat,$lng';
    }
    if (delivery) return live?.deliveryAddress ?? _customerAddress;
    return live != null && live.pickupAddress.isNotEmpty
        ? live.pickupAddress
        : _storeName;
  }

  void _syncLocation() {
    if (mounted) setState(() => _position = widget.driverPosition?.value);
  }

  final _driverService = DriverService();
  DateTime? _lastLocationSync;

  Future<void> _trackFromActivity() async {
    final allowed = await _location.checkAndRequestPermission();
    if (!mounted || !allowed) return;
    _location.startLocationUpdates(
      distanceFilter: 3,
      intervalSeconds: 3,
      onLocationChanged: (p) {
        if (!mounted) return;
        if (DateTime.now().difference(p.timestamp).inSeconds > 60) return;
        setState(() => _position = p);
        // The main radar already publishes GPS when its notifier is active.
        if (widget.driverPosition?.value != null ||
            !_isOnline ||
            (_orderState != FlexFoodOrderState.pickupPin &&
                _orderState != FlexFoodOrderState.delivering)) {
          return;
        }
        final api = DriverApiService();
        final driverId = api.cachedDriverId;
        if (!api.hasSession || driverId == null || driverId.isEmpty) return;
        unawaited(_driverService.updateDriverLocation(
          driverId: driverId,
          latitude: p.latitude,
          longitude: p.longitude,
          heading: p.heading.isFinite ? p.heading : 0,
          isOnline: true,
          serviceType: 'FLEX_FOOD',
        ));
        final now = DateTime.now();
        if (_lastLocationSync == null ||
            now.difference(_lastLocationSync!).inSeconds >= 30) {
          _lastLocationSync = now;
          unawaited(api.updateDriverStatus(driverId,
              lastLat: p.latitude, lastLng: p.longitude)
              .then<void>((_) {}, onError: (_) {}));
        }
      },
    );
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
    _pickupPin = widget.liveOrder?.pickupPin ?? '';
    _position = widget.driverPosition?.value;
    widget.driverPosition?.addListener(_syncLocation);
    if ((widget.driverPosition == null || _position == null) &&
        _oid.isNotEmpty &&
        DriverApiService().hasSession) {
      unawaited(_trackFromActivity());
    }

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    if (widget.enableRadarAnimation) {
      _pulseController.repeat();
    }

    if (_orderState == FlexFoodOrderState.incoming &&
        widget.enableRadarAnimation) {
      _startCountdown();
    }
    _startOrderStatusSync();
    _startIncomingCallWatcher();
    DriverApiService().profileRevision.addListener(_onProfileUpdated);
  }

  void _onProfileUpdated() {
    if (mounted) setState(() {});
  }

  String get _effectiveDriverName {
    final cached = DriverApiService().cachedUserName;
    if (DriverApiService().hasSession && cached != null && cached.isNotEmpty) {
      return cached;
    }
    return widget.driverName;
  }

  String get _effectivePlateNumber {
    final cached = DriverApiService().cachedVehiclePlate;
    if (DriverApiService().hasSession && cached != null && cached.isNotEmpty) {
      return cached;
    }
    return widget.plateNumber;
  }

  String? get _effectiveAvatarUrl {
    final cached = DriverApiService().cachedAvatarUrl;
    return (cached != null && cached.isNotEmpty) ? cached : null;
  }

  void _startIncomingCallWatcher() {
    final oid = _oid;
    if (oid.isEmpty || Firebase.apps.isEmpty) return;
    _incomingCallWatcher?.stopListeningIncomingCalls();
    _incomingCallWatcher = WebRtcCallService();
    String? incomingCallerRole;
    String? incomingCallerName;
    _incomingCallWatcher!.listenIncomingCalls(
      orderId: oid,
      selfRole: 'DRIVER',
      onIncomingCallData: (data) {
        incomingCallerRole = (data['caller_role'] ?? '').toString().toUpperCase();
        incomingCallerName = (data['caller_name'] ?? '').toString().trim();
      },
      onIncomingCall: (callerRole) {
        if (!mounted || _incomingCallDialogOpen) return;
        _incomingCallDialogOpen = true;
        final role = (incomingCallerRole ?? callerRole).toUpperCase();
        final caller = DriverCallManager.resolveCallerName(
          callerRole: role,
          rawCallerName: incomingCallerName,
          storeName: widget.liveOrder?.storeName,
          customerName: widget.liveOrder?.customerName,
        );
        DriverCallManager.instance
            .showIncomingCallDialogIfIdle(
              context,
              orderId: oid,
              callerName: caller,
              callerRole: role,
            )
            .whenComplete(() {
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
    final oid = _oid;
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
        setState(() => _orderState = FlexFoodOrderState.searching);
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      }
    }

    Future<void> refresh() async {
      if (!mounted || _refreshing || _orderState == FlexFoodOrderState.completed) {
        return;
      }
      _refreshing = true;
      try {
        final latest = await DriverApiService().getOrder(oid);
        if (!mounted || latest.id != oid) return;
        if (_orderState == FlexFoodOrderState.pickupPin) {
          if (latest.foodPickedUp) {
            setState(() => _orderState = FlexFoodOrderState.delivering);
          } else if (latest.pickupPin != _pickupPin) {
            setState(() => _pickupPin = latest.pickupPin);
          }
        }
        handleRemoteStatus(latest.status);
      } catch (_) {
        // Keep the current destination until the API confirms pickup.
      } finally {
        _refreshing = false;
      }
    }

    unawaited(refresh());
    if (Firebase.apps.isNotEmpty) {
      try {
        _orderRtdbSub?.cancel();
        _orderRtdbSub = FirebaseDatabase.instance
            .ref('live_orders/$oid')
            .onValue
            .listen((event) {
          final raw = event.snapshot.value;
          if (raw is Map && raw['status'] != null) {
            if (raw['status'] == 'IN_TRANSIT') {
              unawaited(refresh());
            } else {
              handleRemoteStatus(raw['status'].toString());
            }
          }
        }, onError: (_) {});
      } catch (_) {}
    }

    _orderStatusPollTimer?.cancel();
    _orderStatusPollTimer = Timer.periodic(
      const Duration(seconds: 5), (_) => unawaited(refresh()),
    );
  }

  @override
  void dispose() {
    DriverApiService().profileRevision.removeListener(_onProfileUpdated);
    widget.driverPosition?.removeListener(_syncLocation);
    _location.stopLocationUpdates();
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

  Future<void> _completeOrder() async {
    if (_isCompletingOrder) return;
    setState(() => _isCompletingOrder = true);
    try {
      if (widget.orderId != null && DriverApiService().hasSession) {
        try {
          await DriverApiService()
              .updateOrderStatus(widget.orderId!, 'DELIVERED')
              .timeout(const Duration(seconds: 10));
        } catch (_) {}
        try {
          await DriverApiService()
              .completeOrder(widget.orderId!)
              .timeout(const Duration(seconds: 10));
        } catch (_) {}
        if (!mounted) return;
      }
      setState(() {
        _orderState = FlexFoodOrderState.completed;
      });
    } finally {
      if (mounted) {
        setState(() => _isCompletingOrder = false);
      }
    }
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
    final delivery = _orderState == FlexFoodOrderState.delivering;
    final pickup = _orderState == FlexFoodOrderState.pickupPin ||
        _orderState == FlexFoodOrderState.incoming;
    final hasDriverPos = _position != null &&
        (_position!.latitude != 0.0 || _position!.longitude != 0.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        DriverLiveMap(
          driverLat: _position?.latitude,
          driverLng: _position?.longitude,
          driverHeading: _position?.heading,
          pickupLat: (pickup || (delivery && !hasDriverPos))
              ? widget.liveOrder?.pickupLat
              : null,
          pickupLng: (pickup || (delivery && !hasDriverPos))
              ? widget.liveOrder?.pickupLng
              : null,
          dropoffLat: delivery ? widget.liveOrder?.dropoffLat : null,
          dropoffLng: delivery ? widget.liveOrder?.dropoffLng : null,
          showRoute: pickup || delivery,
          pickupIcon: Icons.storefront_rounded,
          pickupColor: const Color(0xFFFF6D00),
        ),

        if (_orderState == FlexFoodOrderState.searching)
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

  /// 4. Top Header Row: Profile Pill & GPS SIAP
  Widget _buildTopHeaderRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Driver Profile Pill (Bisa ditap ke Account Settings)
        InkWell(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => AccountSettingsScreen(
                  initialDriverName: _effectiveDriverName,
                  initialPlateNumber: _effectivePlateNumber,
                  initialAvatarUrl: _effectiveAvatarUrl,
                ),
              ),
            );
            if (mounted) setState(() {});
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
                    child: DriverAvatarImage(
                      avatarUrl: _effectiveAvatarUrl,
                      size: 38,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _effectiveDriverName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      _effectivePlateNumber,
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
            onChanged: _isHandlingOrder ? null : _toggleOnlineStatus,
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
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.58,
          ),
          child: SingleChildScrollView(child: _buildStorePinModal()),
        );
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
                      onTap: () => _openMaps(_mapTarget),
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

  /// Navigasi dilakukan penuh di dalam peta RideOn (tanpa alih ke Google Maps).
  Widget _buildKlikMapsButton({
    required VoidCallback onTap,
    Key? key,
  }) {
    return const SizedBox.shrink();
  }

  /// Navigasi dilakukan sepenuhnya di dalam peta RideOn (seperti Grab/Gojek).
  Future<void> _openMaps(String address) async {
    if (widget.onOpenMaps != null) {
      await widget.onOpenMaps!(address);
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Rute ditampilkan di peta RideOn: $address'),
          duration: const Duration(seconds: 2),
        ),
      );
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

          Row(
            children: [
              const Icon(Icons.storefront_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Menuju $_storeName',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              _buildKlikMapsButton(
                key: const Key('btn_maps_resto'),
                onTap: () => _openMaps(_mapTarget),
              ),
            ],
          ),
          const SizedBox(height: 12),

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
                  _pickupPin.isEmpty ? '—' : _pickupPin,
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

          Text(
            _pickupPin.isEmpty
                ? 'Menunggu PIN dari server…'
                : 'Menunggu verifikasi PIN oleh kasir',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// State Delivering: Floating Card Lokasi Pengantaran (Collapsible)
  Widget _buildDeliveringCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            _isDeliveringCardCollapsed ? 12 : 16,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1A34).withValues(alpha: 0.9),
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
              // Interactive Drag Handle (tap atau swipe turun/naik)
              GestureDetector(
                key: const Key('delivering_sheet_drag_handle'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(
                  () =>
                      _isDeliveringCardCollapsed = !_isDeliveringCardCollapsed,
                ),
                onVerticalDragStart: (_) => _deliveringDragDelta = 0.0,
                onVerticalDragUpdate: (d) =>
                    _deliveringDragDelta += d.delta.dy,
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0.0;
                  if (v > 150 || _deliveringDragDelta > 24) {
                    if (!_isDeliveringCardCollapsed) {
                      setState(() => _isDeliveringCardCollapsed = true);
                    }
                  } else if (v < -150 || _deliveringDragDelta < -24) {
                    if (_isDeliveringCardCollapsed) {
                      setState(() => _isDeliveringCardCollapsed = false);
                    }
                  }
                  _deliveringDragDelta = 0.0;
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: Colors.white54,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),

              if (_isDeliveringCardCollapsed)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.location_pin,
                        color: Color(0xFFEB5757),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _customerAddress,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF17152B),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _isCompletingOrder ? null : _completeOrder,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00C853),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          minimumSize: const Size(70, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: _isCompletingOrder
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Selesai',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5,
                                ),
                              ),
                      ),
                    ],
                  ),
                )
              else ...[
          // Card Putih: Lokasi Pengantaran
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
                        'Lokasi pengantaran',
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
                  onTap: () => _openMaps(_mapTarget),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Teks Keterangan Pelanggan
          const Text(
            'Setelah Customer mengkonfirmasi pesanan diterima, otomatis kembali ke radar.',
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
                            : 'Pelanggan',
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
          const SizedBox(height: 14),

          // Tombol Selesaikan Pengantaran
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              onPressed: _isCompletingOrder ? null : _completeOrder,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C853),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isCompletingOrder
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'SELESAIKAN PENGANTARAN',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        letterSpacing: 0.5,
                      ),
                    ),
            ),
          ),
              ],
            ],
          ),
        ),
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
