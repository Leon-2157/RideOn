import 'dart:async';
import 'dart:math' as math;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../../constants/app_colors.dart';
import '../../models/order_model.dart';
import '../../services/app_update_service.dart';
import '../../services/driver_service.dart';
import '../../services/driver_api_service.dart';
import '../../services/driver_call_manager.dart';
import '../../services/location_service.dart';
import '../../services/webrtc_call_service.dart';
import '../../widgets/driver_avatar_image.dart';
import '../../widgets/driver_live_map.dart';
import '../account_settings/account_settings_screen.dart';
import '../activity/activity_list_screen.dart';
import '../chat/chat_detail_screen.dart';
import '../chat/chat_history_screen.dart';
import '../wallet/wallet_screen.dart';
import '../wallet/widgets/dashed_border_container.dart';
import 'radar_flex_food_screen.dart';
import 'radar_flex_send_screen.dart';

/// Enum Status Layar Radar Driver
enum RadarOrderState {
  dashboard, // Figma: dasboard driver 1.png & dasboard driver.png
  searching, // Menunggu / mencari orderan
  incoming, // Ada orderan masuk (tampil bottom sheet konfirmasi)
  accepted, // Orderan diterima, menuju penjemputan & pengantaran
  completed, // Orderan selesai (dialog rincian)
}

/// Model Data Mock Orderan Masuk yang Bergiliran (FlexRide, FlexFood, FlexSend)
class RadarMockOrder {
  final String serviceBadge;
  final Color badgeBgColor;
  final Color badgeTextColor;
  final String customerName;
  final String fareText;
  final String pickupAddress;
  final String destinationAddress;
  final String tripDetails;
  final String serviceType;
  final String safetyReminder;
  final IconData customerIcon;
  final String transactionId;
  final String transactionFare;

  const RadarMockOrder({
    required this.serviceBadge,
    required this.badgeBgColor,
    required this.badgeTextColor,
    required this.customerName,
    required this.fareText,
    required this.pickupAddress,
    required this.destinationAddress,
    required this.tripDetails,
    required this.serviceType,
    required this.safetyReminder,
    required this.customerIcon,
    required this.transactionId,
    required this.transactionFare,
  });
}

/// Opsi Periode Grafik Pendapatan Driver
enum IncomePeriod { harian, mingguan, bulanan, tahunan }

/// Model Titik Data Grafik Pendapatan
class IncomeChartItem {
  final String label;
  final String fullLabel;
  final String dateText;
  final int amount;
  final int trips;
  final bool isCurrent;

  const IncomeChartItem({
    required this.label,
    required this.fullLabel,
    required this.dateText,
    required this.amount,
    required this.trips,
    this.isCurrent = false,
  });
}

/// [RadarScreen]
/// Implementasi Layar Radar & Order FlexRide Driver sesuai spesifikasi desain Figma:
/// - Figma/HalamanRadarFlexRide/radar driver.png (Mode searching & status online)
/// - Figma/HalamanRadarFlexRide/orderan penumpang.png (Modal orderan masuk)
/// - Figma/HalamanRadarFlexRide/orderan penumpang 3 d.png (Countdown penerimaan order)
/// - Figma/HalamanRadarFlexRide/radar driver-1.png & radar driver-2.png (Orderan diterima & chat)
/// - Figma/HalamanRadarFlexRide/iPhone 14 & 15 Pro - 21.png (Dialog penyelesaian orderan)
class RadarScreen extends StatefulWidget {
  final String driverName;
  final String plateNumber;
  final String? driverId;
  final String userStatus;
  final bool initialIsOnline;
  final RadarOrderState initialOrderState;
  final bool enableRadarAnimation;
  final ValueChanged<int>? onTabSelected;
  final DriverService? driverService;
  final LocationService? locationService;
  final bool? enableGpsTracking;
  final Future<void> Function(String address)? onOpenMaps;
  final int initialOrderIndex;
  final bool? enableAutoOrderSimulation;

  const RadarScreen({
    super.key,
    this.driverName = 'Mitra Driver',
    this.plateNumber = '-',
    this.driverId,
    this.userStatus = 'ACTIVE',
    this.initialIsOnline = true,
    this.initialOrderState = RadarOrderState.searching,
    this.enableRadarAnimation = true,
    this.onTabSelected,
    this.driverService,
    this.locationService,
    this.enableGpsTracking,
    this.onOpenMaps,
    this.initialOrderIndex = 0,
    this.enableAutoOrderSimulation,
  });

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen>
    with SingleTickerProviderStateMixin {
  late bool _isOnline;
  late RadarOrderState _orderState;
  int _currentTabIndex = 0;

  late final DriverService _driverService;
  late final LocationService _locationService;
  final _driverPosition = ValueNotifier<Position?>(null);
  Position? get _currentPosition => _driverPosition.value;

  // Polling fallback when Firebase is unavailable (every 10 s)
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbOfferSub;
  bool _isPendingApproval = false;
  bool _isAcceptedSheetCollapsed = false;
  double _acceptedSheetDragDelta = 0.0;
  OrderModel? _liveIncomingOrder;
  OrderModel? _activeLiveOrder;
  final Map<String, ({DateTime until, String broadcastKey})> _orderCooldowns = {};
  DateTime? _lastBackendLocationSyncAt;
  Map<String, dynamic>? _lastCompletionResult;
  WebRtcCallService? _incomingCallWatcher;
  String? _watchedCallOrderId;

  late AnimationController _pulseController;

  int _countdownSeconds = 16;
  Timer? _countdownTimer;

  int _currentOrderIndex = 0;
  Timer? _autoOrderTimer;

  static const List<RadarMockOrder> _mockOrders = [
    RadarMockOrder(
      serviceBadge: 'ANTAR PENUMPANG',
      badgeBgColor: Color(0xFFC6BCFF),
      badgeTextColor: Color(0xFF4C2DF2),
      customerName: 'Pelanggan',
      fareText: 'Ongkir: Rp 0',
      pickupAddress: '-',
      destinationAddress: '-',
      tripDetails: '-',
      serviceType: 'FLEXRIDE',
      safetyReminder:
          'Pastikan penumpang sudah memakai helm standar sebelum melaju.',
      customerIcon: Icons.person,
      transactionId: '-',
      transactionFare: 'Rp 0',
    ),
  ];

  RadarMockOrder get _currentOrder {
    final live = _activeLiveOrder ?? _liveIncomingOrder;
    if (live != null) {
      final isFood = live.isFlexFood;
      final isSend = live.isFlexSend;
      final serviceType = isFood
          ? 'FLEXFOOD'
          : isSend
              ? 'FLEXSEND'
              : 'FLEXRIDE';
      final badge = isFood
          ? 'PESAN MAKANAN'
          : isSend
              ? 'TITIP BELANJA'
              : 'ANTAR PENUMPANG';
      final bg = isFood
          ? const Color(0xFFFFE0B2)
          : isSend
              ? const Color(0xFFE0F2F1)
              : const Color(0xFFC6BCFF);
      final fg = isFood
          ? const Color(0xFFE65100)
          : isSend
              ? const Color(0xFF00897B)
              : const Color(0xFF4C2DF2);
      final fee = live.deliveryFee > 0 ? live.deliveryFee : live.totalPrice;
      return RadarMockOrder(
        serviceBadge: badge,
        badgeBgColor: bg,
        badgeTextColor: fg,
        customerName: live.customerName.isNotEmpty
            ? live.customerName
            : (live.storeName.isNotEmpty ? live.storeName : 'Pelanggan RideOn'),
        fareText: 'Ongkir: Rp ${_formatNominal(fee)}',
        pickupAddress: live.pickupAddress,
        destinationAddress: live.deliveryAddress,
        tripDetails:
            'Jarak: ${live.distanceKm.toStringAsFixed(1)} km • Pembayaran: ${live.paymentMethod}',
        serviceType: serviceType,
        safetyReminder: isFood
            ? 'Pastikan pesanan makanan tersegel rapi dan sesuai struk resto.'
            : isSend
                ? 'Periksa kembali nota belanja dan barang titipan sebelum diantar.'
                : 'Pastikan penumpang sudah memakai helm standar sebelum melaju.',
        customerIcon: isFood
            ? Icons.fastfood_rounded
            : isSend
                ? Icons.shopping_bag_rounded
                : Icons.person,
        transactionId: live.orderCode.isNotEmpty
            ? live.orderCode
            : '#${live.id.substring(0, live.id.length.clamp(0, 8)).toUpperCase()}',
        transactionFare:
            'Rp ${_formatNominal(live.totalPrice > 0 ? live.totalPrice : fee)}',
      );
    }
    return _mockOrders[_currentOrderIndex];
  }
  String get _passengerName => _currentOrder.customerName;
  String get _fareText => _currentOrder.fareText;
  String get _pickupAddress => _currentOrder.pickupAddress;
  String get _destinationAddress => _currentOrder.destinationAddress;
  String get _tripDetails => _currentOrder.tripDetails;

  // Modal Kas Talangan State Sesuai Figma dasboard driver 1.png & dasboard driver.png
  String _cashLimit = 'Rp 0';

  // State Grafik Pendapatan Driver (Harian, Mingguan, Bulanan, Tahunan) — 100% data nyata dari API
  IncomePeriod _selectedIncomePeriod = IncomePeriod.mingguan;
  int _selectedIncomeItemIndex = 6; // Default: Hari Ini
  bool _isLineChartMode = false;
  List<OrderModel> _completedOrders = const [];

  static const List<String> _monthShortNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  static const List<String> _monthFullNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  static const List<String> _dayShortNames = [
    'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min',
  ];
  static const List<String> _dayFullNames = [
    'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
  ];

  String _formatDateShort(DateTime d) =>
      '${d.day} ${_monthShortNames[d.month - 1]} ${d.year}';

  DateTime? _parseOrderDate(String raw) {
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Future<void> _loadIncomeStatsFromApi() async {
    if (!DriverApiService().hasSession) {
      await DriverApiService().restoreSession();
    }
    if (!DriverApiService().hasSession) return;
    final driverId =
        widget.driverId ?? await DriverApiService().getSavedDriverId();
    if (driverId == null || driverId.isEmpty) return;
    try {
      final orders = await DriverApiService()
          .getDriverHistoryOrders(driverId, status: 'COMPLETED');
      if (!mounted) return;
      setState(() {
        _completedOrders = orders;
      });
    } catch (e) {
      debugPrint('[RadarScreen] loadIncomeStats error: $e');
    }
  }

  List<IncomeChartItem> get _hourlyIncomeData {
    final now = DateTime.now();
    final todayStr = _formatDateShort(now);
    const buckets = [
      (6, 9, '06:00', 'Pukul 06:00 - 09:00'),
      (9, 12, '09:00', 'Pukul 09:00 - 12:00'),
      (12, 15, '12:00', 'Pukul 12:00 - 15:00'),
      (15, 18, '15:00', 'Pukul 15:00 - 18:00'),
      (18, 21, '18:00', 'Pukul 18:00 - 21:00'),
      (21, 24, '21:00', 'Pukul 21:00 - 24:00'),
    ];
    return buckets.map((b) {
      int sum = 0;
      int trips = 0;
      for (final o in _completedOrders) {
        final dt = _parseOrderDate(o.createdAt);
        if (dt != null &&
            dt.year == now.year &&
            dt.month == now.month &&
            dt.day == now.day &&
            dt.hour >= b.$1 &&
            dt.hour < b.$2) {
          sum += o.driverNetEarning;
          trips++;
        }
      }
      return IncomeChartItem(
        label: b.$3,
        fullLabel: b.$4,
        dateText: todayStr,
        amount: sum,
        trips: trips,
        isCurrent: now.hour >= b.$1 && now.hour < b.$2,
      );
    }).toList();
  }

  List<IncomeChartItem> get _weeklyIncomeData {
    final now = DateTime.now();
    final items = <IncomeChartItem>[];
    for (int offset = 6; offset >= 0; offset--) {
      final day = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: offset));
      int sum = 0;
      int trips = 0;
      for (final o in _completedOrders) {
        final dt = _parseOrderDate(o.createdAt);
        if (dt != null &&
            dt.year == day.year &&
            dt.month == day.month &&
            dt.day == day.day) {
          sum += o.driverNetEarning;
          trips++;
        }
      }
      items.add(IncomeChartItem(
        label: _dayShortNames[day.weekday - 1],
        fullLabel: _dayFullNames[day.weekday - 1],
        dateText: _formatDateShort(day),
        amount: sum,
        trips: trips,
        isCurrent: offset == 0,
      ));
    }
    return items;
  }

  List<IncomeChartItem> get _monthlyIncomeData {
    final now = DateTime.now();
    final monthShort = _monthShortNames[now.month - 1];
    final weeks = [
      (1, 7, 'Mgg 1'),
      (8, 14, 'Mgg 2'),
      (15, 21, 'Mgg 3'),
      (22, 31, 'Mgg 4'),
    ];
    return weeks.map((w) {
      int sum = 0;
      int trips = 0;
      for (final o in _completedOrders) {
        final dt = _parseOrderDate(o.createdAt);
        if (dt != null &&
            dt.year == now.year &&
            dt.month == now.month &&
            dt.day >= w.$1 &&
            dt.day <= w.$2) {
          sum += o.driverNetEarning;
          trips++;
        }
      }
      return IncomeChartItem(
        label: w.$3,
        fullLabel: '${w.$3} (${w.$1}-${w.$2} $monthShort)',
        dateText: '${w.$1} - ${w.$2} $monthShort ${now.year}',
        amount: sum,
        trips: trips,
        isCurrent: now.day >= w.$1 && now.day <= w.$2,
      );
    }).toList();
  }

  List<IncomeChartItem> get _yearlyIncomeData {
    final now = DateTime.now();
    return List.generate(12, (idx) {
      final m = idx + 1;
      int sum = 0;
      int trips = 0;
      for (final o in _completedOrders) {
        final dt = _parseOrderDate(o.createdAt);
        if (dt != null && dt.year == now.year && dt.month == m) {
          sum += o.driverNetEarning;
          trips++;
        }
      }
      return IncomeChartItem(
        label: _monthShortNames[idx],
        fullLabel: '${_monthFullNames[idx]} ${now.year}',
        dateText: '${_monthFullNames[idx]} ${now.year}',
        amount: sum,
        trips: trips,
        isCurrent: now.month == m,
      );
    });
  }

  List<IncomeChartItem> get _currentPeriodData {
    switch (_selectedIncomePeriod) {
      case IncomePeriod.harian:
        return _hourlyIncomeData;
      case IncomePeriod.mingguan:
        return _weeklyIncomeData;
      case IncomePeriod.bulanan:
        return _monthlyIncomeData;
      case IncomePeriod.tahunan:
        return _yearlyIncomeData;
    }
  }

  void _onPeriodChanged(IncomePeriod period) {
    setState(() {
      _selectedIncomePeriod = period;
      switch (period) {
        case IncomePeriod.harian:
          _selectedIncomeItemIndex = 3;
          break;
        case IncomePeriod.mingguan:
          _selectedIncomeItemIndex = 6;
          break;
        case IncomePeriod.bulanan:
          _selectedIncomeItemIndex = 0;
          break;
        case IncomePeriod.tahunan:
          _selectedIncomeItemIndex = 9;
          break;
      }
    });
  }

  String _formatRupiah(int value) {
    if (value == 0) return 'Rp 0';
    final str = value.toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i != 0) {
        buffer.write('.');
      }
    }
    return 'Rp ${buffer.toString().split('').reversed.join('')}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateService().checkAndPromptUpdate(context);
    });
    _currentOrderIndex = widget.initialOrderIndex % _mockOrders.length;
    // Clear legacy permanently-cached rejections so active/rebroadcasted orders are never hidden forever.
    unawaited(DriverApiService().clearRejectedOrders());
    _isPendingApproval = widget.userStatus == 'PENDING_APPROVAL' ||
        DriverApiService().cachedUserStatus == 'PENDING_APPROVAL';
    _isOnline = _isPendingApproval ? false : widget.initialIsOnline;
    _orderState = _isOnline
        ? widget.initialOrderState
        : RadarOrderState.dashboard;

    _driverService = widget.driverService ?? DriverService();
    _locationService = widget.locationService ?? LocationService();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    if (widget.enableRadarAnimation &&
        _isOnline &&
        _orderState != RadarOrderState.dashboard) {
      _pulseController.repeat();
    }

    _countdownSeconds = _currentOrder.serviceType == 'FLEXSEND' ? 18 : 16;
    if (_orderState == RadarOrderState.incoming && widget.enableRadarAnimation) {
      _startCountdown();
    }

    final shouldTrack =
        widget.enableGpsTracking ?? widget.enableRadarAnimation;
    if (_isOnline && shouldTrack) {
      _driverService.setDriverPresence(
        true,
        driverId: widget.driverId ?? DriverApiService().cachedDriverId,
      );
      unawaited(_apiToggleOnline(true));
      _startLocationTracking();
    }

    if (_isOnline) {
      _scheduleNextAutoOrder();
      _startPolling();
      _subscribeRtdbOffers();
    }
    unawaited(_loadIncomeStatsFromApi());
    unawaited(_checkAndResumeActiveOrder());
    DriverApiService().profileRevision.addListener(_onProfileUpdated);
    unawaited(_syncDriverProfileFromApi());
  }

  void _onProfileUpdated() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _syncDriverProfileFromApi() async {
    final api = DriverApiService();
    if (!api.hasSession) return;
    try {
      await api.getMe();
      if (mounted) setState(() {});
    } catch (_) {
      // Tetap gunakan cache lokal jika offline
    }
  }

  Future<void> _checkAndResumeActiveOrder() async {
    if (!DriverApiService().hasSession) {
      await DriverApiService().restoreSession();
    }
    if (!DriverApiService().hasSession) return;
    final driverId =
        widget.driverId ?? await DriverApiService().getSavedDriverId();
    if (driverId == null || driverId.isEmpty) return;
    try {
      final activeOrders = await DriverApiService().getOrders(
        driverId: driverId,
        status: 'DRIVER_ASSIGNED,DRIVER_AT_PICKUP,IN_TRANSIT,DELIVERED',
      );
      if (!mounted || activeOrders.isEmpty) return;
      final active = activeOrders.first;
      _pollTimer?.cancel();
      _countdownTimer?.cancel();
      setState(() {
        _activeLiveOrder = active;
        _liveIncomingOrder = null;
      });
      if (active.isFlexFood) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => RadarFlexFoodScreen(
              driverName: _effectiveDriverName,
              plateNumber: _effectivePlateNumber,
              orderId: active.id,
              liveOrder: active,
              driverPosition: _driverPosition,
              initialOrderState: active.foodPickedUp
                  ? FlexFoodOrderState.delivering
                  : FlexFoodOrderState.pickupPin,
              onOpenMaps: widget.onOpenMaps,
            ),
          ),
        ).then((_) {
          if (mounted) {
            setState(() {
              _activeLiveOrder = null;
              _orderState =
                  _isOnline ? RadarOrderState.searching : RadarOrderState.dashboard;
            });
            if (_isOnline) _startPolling();
            unawaited(_loadIncomeStatsFromApi());
          }
        });
      } else if (active.isFlexSend) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => RadarFlexSendScreen(
              driverName: _effectiveDriverName,
              plateNumber: _effectivePlateNumber,
              orderId: active.id,
              liveOrder: active,
              initialOrderState: FlexSendOrderState.shoppingChecklist,
              onOpenMaps: widget.onOpenMaps,
            ),
          ),
        ).then((_) {
          if (mounted) {
            setState(() {
              _activeLiveOrder = null;
              _orderState =
                  _isOnline ? RadarOrderState.searching : RadarOrderState.dashboard;
            });
            if (_isOnline) _startPolling();
            unawaited(_loadIncomeStatsFromApi());
          }
        });
      } else {
        setState(() {
          _orderState = RadarOrderState.accepted;
        });
        _ensureIncomingCallWatcherForOrder(active);
      }
    } catch (e) {
      debugPrint('[RadarScreen] checkAndResumeActiveOrder error: $e');
    }
  }

  String get _effectiveDriverName {
    final cached = DriverApiService().cachedUserName;
    if (DriverApiService().hasSession && cached != null && cached.isNotEmpty) {
      return cached;
    }
    if (widget.driverName != 'Mitra Driver' && widget.driverName.isNotEmpty) {
      return widget.driverName;
    }
    return widget.driverName;
  }

  String get _effectivePlateNumber {
    final cached = DriverApiService().cachedVehiclePlate;
    if (DriverApiService().hasSession && cached != null && cached.isNotEmpty) {
      return cached;
    }
    if (widget.plateNumber != '-' && widget.plateNumber.isNotEmpty) {
      return widget.plateNumber;
    }
    return widget.plateNumber;
  }

  String? get _effectiveAvatarUrl {
    final cached = DriverApiService().cachedAvatarUrl;
    if (cached != null && cached.isNotEmpty) return cached;
    return null;
  }

  String? get _effectiveDriverId {
    final wId = widget.driverId;
    if (wId != null && wId.isNotEmpty) return wId;
    final cached = DriverApiService().cachedDriverId;
    return (cached != null && cached.isNotEmpty) ? cached : null;
  }

  void _ensureIncomingCallWatcherForOrder(OrderModel? order) {
    final oid = (order?.id ?? '').trim();
    if (oid.isEmpty || Firebase.apps.isEmpty) {
      _stopIncomingCallWatcher();
      return;
    }
    if (_watchedCallOrderId == oid && _incomingCallWatcher != null) return;
    _stopIncomingCallWatcher();
    _watchedCallOrderId = oid;
    _incomingCallWatcher = WebRtcCallService();
    String? incomingRole;
    String? incomingName;
    _incomingCallWatcher!.listenIncomingCalls(
      orderId: oid,
      selfRole: 'DRIVER',
      onIncomingCallData: (data) {
        incomingRole = (data['caller_role'] ?? '').toString().toUpperCase();
        incomingName = (data['caller_name'] ?? '').toString().trim();
      },
      onIncomingCall: (callerRole) {
        if (!mounted) return;
        final role = (incomingRole ?? callerRole).toUpperCase();
        final caller = DriverCallManager.resolveCallerName(
          callerRole: role,
          rawCallerName: incomingName,
          storeName: order?.storeName,
          customerName: order?.customerName,
        );
        unawaited(
          DriverCallManager.instance.showIncomingCallDialogIfIdle(
            context,
            orderId: oid,
            callerName: caller,
            callerRole: role,
          ),
        );
      },
    );
  }

  void _stopIncomingCallWatcher() {
    _watchedCallOrderId = null;
    unawaited(_incomingCallWatcher?.stopListeningIncomingCalls());
    _incomingCallWatcher = null;
  }

  @override
  void dispose() {
    DriverApiService().profileRevision.removeListener(_onProfileUpdated);
    _stopIncomingCallWatcher();
    _driverPosition.dispose();
    _pulseController.dispose();
    _countdownTimer?.cancel();
    _autoOrderTimer?.cancel();
    _pollTimer?.cancel();
    _rtdbOfferSub?.cancel();
    _locationService.stopLocationUpdates();
    super.dispose();
  }

  Future<void> _subscribeRtdbOffers() async {
    if (_rtdbOfferSub != null || Firebase.apps.isEmpty) return;
    final driverId =
        widget.driverId ?? await DriverApiService().getSavedDriverId();
    if (driverId == null || driverId.isEmpty || !mounted) return;
    try {
      _rtdbOfferSub = FirebaseDatabase.instance
          .ref('order_offers/$driverId')
          .onValue
          .listen((event) {
        if (event.snapshot.value != null &&
            _isOnline &&
            (_orderState == RadarOrderState.searching ||
                _orderState == RadarOrderState.dashboard)) {
          unawaited(_pollAvailableOrdersOnce());
        }
      });
    } catch (_) {}
  }

  String _broadcastKeyFor(OrderModel order) =>
      '${order.reBroadcastCount}|${order.lastBroadcastAt}';

  bool _isOrderInCooldown(OrderModel order) {
    final entry = _orderCooldowns[order.id];
    if (entry == null) return false;
    // If store/backend re-broadcasted this order, bypass previous cooldown immediately.
    if (entry.broadcastKey != _broadcastKeyFor(order)) {
      _orderCooldowns.remove(order.id);
      return false;
    }
    if (DateTime.now().isAfter(entry.until)) {
      _orderCooldowns.remove(order.id);
      return false;
    }
    return true;
  }

  Future<void> _pollAvailableOrdersOnce() async {
    if (_activeLiveOrder != null) return;
    if (!DriverApiService().hasSession) {
      await DriverApiService().restoreSession();
    }
    if (!DriverApiService().hasSession ||
        !_isOnline ||
        (_orderState != RadarOrderState.searching &&
            _orderState != RadarOrderState.dashboard)) {
      return;
    }
    try {
      final vehicleType = await DriverApiService().getSavedVehicleType();
      final result = await DriverApiService().getAvailableOrdersDetailed(
        vehicleType: (vehicleType != null &&
                (vehicleType.toUpperCase() == 'MOTOR' ||
                    vehicleType.toUpperCase() == 'MOBIL'))
            ? vehicleType.toUpperCase()
            : null,
      );
      if (!mounted ||
          !_isOnline ||
          (_orderState != RadarOrderState.searching &&
              _orderState != RadarOrderState.dashboard)) {
        return;
      }
      if (result.hasActiveOrder) {
        unawaited(_checkAndResumeActiveOrder());
        return;
      }
      final candidate = result.orders
          .where((o) => !_isOrderInCooldown(o))
          .cast<OrderModel?>()
          .firstWhere((o) => o != null, orElse: () => null);
      if (candidate != null) {
        setState(() {
          _liveIncomingOrder = candidate;
          _orderState = RadarOrderState.incoming;
        });
        if (widget.enableRadarAnimation) {
          _pulseController.repeat();
        }
        _startCountdown();
      }
    } catch (e) {
      debugPrint('[RadarScreen] pollAvailableOrders error: $e');
    }
  }

  // Poll backend every 10s when Firebase unavailable.
  void _startPolling() {
    _pollTimer?.cancel();
    unawaited(_pollAvailableOrdersOnce());
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_pollAvailableOrdersOnce());
    });
  }

  Future<void> _apiToggleOnline(bool online) async {
    if (!DriverApiService().hasSession) return;
    final driverId =
        widget.driverId ?? await DriverApiService().getSavedDriverId();
    if (driverId == null || driverId.isEmpty) return;
    try {
      await DriverApiService().updateDriverStatus(driverId, isOnline: online);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isForbidden) {
        setState(() {
          _isOnline = false;
          _isPendingApproval = true;
          _orderState = RadarOrderState.dashboard;
          _pulseController.stop();
          _pollTimer?.cancel();
          _stopLocationTracking();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {}
  }
  void _scheduleNextAutoOrder() {
    _autoOrderTimer?.cancel();
    // Auto simulation disabled in production — only real backend/RTDB orders are shown.
  }

  Future<void> _startLocationTracking() async {
    if (widget.locationService == null) {
      final allowed = await _locationService.checkAndRequestPermission();
      if (!allowed || !mounted) return;
    }
    _locationService.startLocationUpdates(
      distanceFilter: 3,
      intervalSeconds: 3,
      onLocationChanged: (Position position) {
        if (!mounted) return;
        setState(() {
          _driverPosition.value = position;
        });
        // A cached GPS fix may be old. Never publish it as a current position.
        if (DateTime.now().difference(position.timestamp).inSeconds > 60) return;
        _driverService.updateDriverLocation(
          driverId: _effectiveDriverId,
          latitude: position.latitude,
          longitude: position.longitude,
          heading: position.heading,
          isOnline: _isOnline,
          serviceType: _currentOrder.serviceType,
        );
        final now = DateTime.now();
        final dId = _effectiveDriverId;
        if (_isOnline &&
            DriverApiService().hasSession &&
            dId != null &&
            dId.isNotEmpty &&
            (_lastBackendLocationSyncAt == null ||
                now.difference(_lastBackendLocationSyncAt!).inSeconds >= 30)) {
          _lastBackendLocationSyncAt = now;
          unawaited(
            DriverApiService()
                .updateDriverStatus(
                  dId,
                  lastLat: position.latitude,
                  lastLng: position.longitude,
                )
                .then((_) {}, onError: (_) {}),
          );
        }
      },
    );
  }

  void _stopLocationTracking() {
    _locationService.stopLocationUpdates();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() {
      _countdownSeconds = _currentOrder.serviceType == 'FLEXSEND' ? 18 : 16;
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdownSeconds > 1) {
        setState(() {
          _countdownSeconds--;
        });
      } else {
        timer.cancel();
        _handleOfferTimeout();
      }
    });
  }

  void _handleOfferTimeout() {
    _countdownTimer?.cancel();
    _autoOrderTimer?.cancel();
    final live = _liveIncomingOrder;
    if (live != null) {
      // Short 20s in-memory cooldown only; never permanently blacklist missed offers.
      _orderCooldowns[live.id] = (
        until: DateTime.now().add(const Duration(seconds: 20)),
        broadcastKey: _broadcastKeyFor(live),
      );
    }
    setState(() {
      _liveIncomingOrder = null;
      _orderState = RadarOrderState.searching;
      _currentOrderIndex = (_currentOrderIndex + 1) % _mockOrders.length;
    });
    _scheduleNextAutoOrder();
  }

  void _toggleOnlineStatus(bool value) {
    if (_isPendingApproval && value) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Akun Anda sedang diverifikasi Admin. Status Online belum dapat diaktifkan.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isOnline = value;
      if (!_isOnline) {
        _orderState = RadarOrderState.dashboard;
        _pulseController.stop();
        _countdownTimer?.cancel();
        _autoOrderTimer?.cancel();
        _pollTimer?.cancel();
        _stopLocationTracking();
        final resolvedDriverId =
            widget.driverId ?? DriverApiService().cachedDriverId;
        _driverService.setDriverPresence(false, driverId: resolvedDriverId);
        _driverService.updateDriverLocation(
          latitude: _currentPosition?.latitude ?? 0.0,
          longitude: _currentPosition?.longitude ?? 0.0,
          heading: _currentPosition?.heading ?? 0.0,
          isOnline: false,
          serviceType: _currentOrder.serviceType,
          driverId: resolvedDriverId,
        );
        _apiToggleOnline(false);
      } else {
        final resolvedDriverId =
            widget.driverId ?? DriverApiService().cachedDriverId;
        _driverService.setDriverPresence(true, driverId: resolvedDriverId);
        _apiToggleOnline(true);
        if (widget.enableRadarAnimation &&
            _orderState != RadarOrderState.dashboard) {
          _pulseController.repeat();
        }
        final shouldTrack =
            widget.enableGpsTracking ?? widget.enableRadarAnimation;
        if (shouldTrack) {
          _startLocationTracking();
        }
        _scheduleNextAutoOrder();
        _startPolling();
        _subscribeRtdbOffers();
      }
    });
  }

  Future<void> _acceptOrder() async {
    _countdownTimer?.cancel();
    _autoOrderTimer?.cancel();

    final live = _liveIncomingOrder;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    if (live != null && DriverApiService().hasSession) {
      try {
        await DriverApiService().acceptOrder(live.id);
        if (!mounted) return;
        _activeLiveOrder = live;
        _liveIncomingOrder = null;
      } on ApiException catch (e) {
        if (!mounted) return;
        _orderCooldowns[live.id] = (
          until: DateTime.now().add(const Duration(minutes: 2)),
          broadcastKey: _broadcastKeyFor(live),
        );
        setState(() {
          _liveIncomingOrder = null;
          _orderState = RadarOrderState.searching;
        });
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e.isConflict ? 'Order sudah diambil driver lain.' : e.message,
            ),
          ),
        );
        return;
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _liveIncomingOrder = null;
          _orderState = RadarOrderState.searching;
        });
        messenger.showSnackBar(
          SnackBar(content: Text('Gagal menerima order: $e')),
        );
        return;
      }
    }

    if (!mounted) return;

    if (_currentOrder.serviceType == 'FLEXFOOD') {
      final active = _activeLiveOrder;
      nav.push(
        MaterialPageRoute(
          builder: (context) => RadarFlexFoodScreen(
            driverName: _effectiveDriverName,
            plateNumber: _effectivePlateNumber,
            orderId: active?.id,
            liveOrder: active,
            driverPosition: _driverPosition,
            initialOrderState: FlexFoodOrderState.pickupPin,
            onOpenMaps: widget.onOpenMaps,
          ),
        ),
      ).then((_) {
        if (mounted) {
          setState(() {
            _activeLiveOrder = null;
            _orderState =
                _isOnline ? RadarOrderState.searching : RadarOrderState.dashboard;
            _currentOrderIndex = (_currentOrderIndex + 1) % _mockOrders.length;
          });
          _scheduleNextAutoOrder();
          if (_isOnline) {
            _startPolling();
            _subscribeRtdbOffers();
          }
          unawaited(_loadIncomeStatsFromApi());
        }
      });
      return;
    }

    if (_currentOrder.serviceType == 'FLEXSEND') {
      final active = _activeLiveOrder;
      nav.push(
        MaterialPageRoute(
          builder: (context) => RadarFlexSendScreen(
            driverName: _effectiveDriverName,
            plateNumber: _effectivePlateNumber,
            orderId: active?.id,
            liveOrder: active,
            initialOrderState: FlexSendOrderState.shoppingChecklist,
            onOpenMaps: widget.onOpenMaps,
          ),
        ),
      ).then((_) {
        if (mounted) {
          setState(() {
            _activeLiveOrder = null;
            _orderState =
                _isOnline ? RadarOrderState.searching : RadarOrderState.dashboard;
            _currentOrderIndex = (_currentOrderIndex + 1) % _mockOrders.length;
          });
          _scheduleNextAutoOrder();
          if (_isOnline) {
            _startPolling();
            _subscribeRtdbOffers();
          }
          unawaited(_loadIncomeStatsFromApi());
        }
      });
      return;
    }

    setState(() {
      _orderState = RadarOrderState.accepted;
    });
    _ensureIncomingCallWatcherForOrder(_activeLiveOrder);
  }

  void _rejectOrder() {
    _countdownTimer?.cancel();
    _autoOrderTimer?.cancel();
    final live = _liveIncomingOrder;
    if (live != null && DriverApiService().hasSession) {
      // Explicit SKIP pauses this order for 2 minutes unless re-broadcasted or refreshed manually.
      _orderCooldowns[live.id] = (
        until: DateTime.now().add(const Duration(minutes: 2)),
        broadcastKey: _broadcastKeyFor(live),
      );
      unawaited(DriverApiService().rejectOrder(live.id).catchError((_) {}));
    }
    setState(() {
      _liveIncomingOrder = null;
      _orderState = RadarOrderState.searching;
      _currentOrderIndex = (_currentOrderIndex + 1) % _mockOrders.length;
    });
    _scheduleNextAutoOrder();
  }

  Future<void> _showCompletionDialog() async {
    final active = _activeLiveOrder;
    if (active != null && DriverApiService().hasSession) {
      try {
        await DriverApiService().updateOrderStatus(active.id, 'DELIVERED');
      } catch (_) {}
      try {
        _lastCompletionResult = await DriverApiService().completeOrder(active.id);
      } catch (_) {}
      if (!mounted) return;
    }

    final completionNet =
        (_lastCompletionResult?['driver_net_earning'] as num?)?.toInt();
    final completionComm =
        (_lastCompletionResult?['platform_commission_driver'] as num?)?.toInt();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          backgroundColor: AppColors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon Centang Hijau
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF81C784),
                      width: 2,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.check_rounded,
                      color: Color(0xFF2E7D32),
                      size: 40,
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Judul
                const Text(
                  'Selesaikan Orderan',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.dark,
                  ),
                ),
                const SizedBox(height: 10),

                // Subtitle
                const Text(
                  'Barang telah diantarkan dengan selamat, tekan tombol selesai untuk kembali keradar dan mencari orderan baru.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6E6A8A),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),

                // Kotak Rincian Transaksi
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F6FE),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE8E5FB)),
                  ),
                  child: Column(
                    children: [
                      _buildDialogRow('ID Transaksi', _currentOrder.transactionId),
                      const SizedBox(height: 8),
                      _buildDialogRow('Tanggal & Jam', '5 Okt 2026 13:02 WIB'),
                      const SizedBox(height: 8),
                      _buildDialogRow('Biaya', _currentOrder.transactionFare, isBold: true),
                      if (completionNet != null) ...[
                        const SizedBox(height: 8),
                        _buildDialogRow(
                          'Pendapatan Bersih (95%)',
                          'Rp ${_formatNominal(completionNet)}',
                          isBold: true,
                        ),
                      ],
                      if (completionComm != null) ...[
                        const SizedBox(height: 4),
                        _buildDialogRow(
                          'Komisi Platform (5%)',
                          '-Rp ${_formatNominal(completionComm)}',
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Tombol Selesai
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _activeLiveOrder = null;
                        _lastCompletionResult = null;
                        _orderState = _isOnline
                            ? RadarOrderState.searching
                            : RadarOrderState.dashboard;
                        _currentOrderIndex =
                            (_currentOrderIndex + 1) % _mockOrders.length;
                      });
                      _scheduleNextAutoOrder();
                      if (_isOnline) {
                        _startPolling();
                        _subscribeRtdbOffers();
                      }
                      unawaited(_loadIncomeStatsFromApi());
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.dark,
                      foregroundColor: AppColors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Selesai',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDialogRow(String title, String val, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF6E6A8A),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            val,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: isBold ? 15 : 12,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: AppColors.dark,
            ),
          ),
        ),
      ],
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0EFFF),
      body: Stack(
        children: [
          // Background Gradient Soft Purple untuk Dashboard (Figma: dasboard driver 1.png)
          if (_orderState == RadarOrderState.dashboard)
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFE5DEFF),
                      Color(0xFFF7F6FE),
                      Colors.white,
                    ],
                    stops: [0.0, 0.45, 1.0],
                  ),
                ),
              ),
            ),

          // 1. Layer Peta Satelit / Background Radar (Hanya saat bukan mode dashboard)
          if (_orderState != RadarOrderState.dashboard)
            Positioned.fill(
              child: _buildMapBackground(),
            ),

          // Konten Dashboard Utama (Figma: dasboard driver 1.png & dasboard driver.png)
          if (_orderState == RadarOrderState.dashboard)
            Positioned.fill(
              bottom: 60.0 + MediaQuery.of(context).padding.bottom,
              child: SafeArea(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Column(
                    children: [
                      _buildTopHeaderRow(),
                      const SizedBox(height: 12),
                      if (_isPendingApproval) ...[
                        Container(
                          key: const Key('banner_pending_approval'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFFFB300)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.hourglass_top_rounded,
                                  color: Color(0xFFE65100), size: 20),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Akun Anda sedang diverifikasi Admin. Status Online belum dapat diaktifkan.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF795548),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      _buildOnlineStatusCard(),
                      const SizedBox(height: 16),
                      _buildProteksiTalanganCard(),
                      const SizedBox(height: 16),
                      _buildDailyIncomeCard(),
                      const SizedBox(height: 24),
                      if (_isOnline) _buildOpenRadarButton(),
                    ],
                  ),
                ),
              ),
            ),

          // 4. Header Top Cards pada Mode Map / Radar
          if (_orderState != RadarOrderState.dashboard)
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
                      if (_isPendingApproval) ...[
                        Container(
                          key: const Key('banner_pending_approval'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFFFB300)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.hourglass_top_rounded,
                                  color: Color(0xFFE65100), size: 20),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Akun Anda sedang diverifikasi Admin. Status Online belum dapat diaktifkan.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF795548),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      _buildOnlineStatusCard(),
                    ],
                  ),
                ),
              ),
            ),

          // 5. Floating Bottom Searching Pill atau Order Sheet (hanya saat mode map / radar)
          if (_orderState != RadarOrderState.dashboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: (_orderState == RadarOrderState.accepted ? 16.0 : 70.0) +
                  MediaQuery.of(context).padding.bottom,
              child: _buildBottomOrderContent(),
            ),

          // 6. Bottom Navigation Bar (disembunyikan saat driver sedang mengerjakan order)
          if (_orderState != RadarOrderState.accepted)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildBottomNavigationBar(),
            ),
        ],
      ),
    );
  }

  /// 1. Tampilan Background Peta Realtime (OpenStreetMap)
  Widget _buildMapBackground() {
    final live = _activeLiveOrder ?? _liveIncomingOrder;
    final food = live?.isFlexFood ?? false;
    final delivering = food && live!.foodPickedUp;
    return DriverLiveMap(
      driverLat: _currentPosition?.latitude,
      driverLng: _currentPosition?.longitude,
      driverHeading: _currentPosition?.heading,
      pickupLat: delivering ? null : live?.pickupLat,
      pickupLng: delivering ? null : live?.pickupLng,
      dropoffLat: food && !delivering ? null : live?.dropoffLat,
      dropoffLng: food && !delivering ? null : live?.dropoffLng,
      showRoute: _orderState != RadarOrderState.searching,
      pickupIcon: food ? Icons.storefront_rounded : Icons.location_on_rounded,
      pickupColor: food ? const Color(0xFFFF6D00) : const Color(0xFF27AE60),
    );
  }

  /// 4. Top Header Row: Profile Pill & GPS SIAP Pill
  Widget _buildTopHeaderRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Pill Driver Profile (Klik untuk buka Pengaturan Akun)
        Flexible(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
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
                if (mounted) {
                  setState(() {});
                }
              },
              borderRadius: BorderRadius.circular(30),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF9E84FD), Color(0xFFBCA6FF)],
                  ),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Avatar Driver
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: DriverAvatarImage(
                        avatarUrl: _effectiveAvatarUrl,
                        size: 40,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _effectiveDriverName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.dark,
                            ),
                          ),
                          Text(
                            _effectivePlateNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF352B58),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
            ),
          ),
        ),

        const SizedBox(width: 12),

        // Pill GPS SIAP
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF9E84FD), Color(0xFFBCA6FF)],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'GPS SIAP',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.dark,
                ),
              ),
              SizedBox(width: 6),
              Icon(
                Icons.location_on,
                color: Color(0xFF6B48FC),
                size: 18,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Status Online / Offline Switch Card
  Widget _buildOnlineStatusCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: _isOnline
              ? [const Color(0xFFA58BFF), const Color(0xFFBCA6FF)]
              : [const Color(0xFFD6CEFE), const Color(0xFFE5DEFF)],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Indikator Status & Teks
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _isOnline
                          ? AppColors.onlineGreen.withValues(alpha: 0.35)
                          : const Color(0xFF9E9E9E),
                      width: 1.5,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: _isOnline
                            ? AppColors.onlineGreen
                            : const Color(0xFF9E9E9E),
                        shape: BoxShape.circle,
                      ),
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
                        _isOnline
                            ? 'Status: Online'
                            : 'Status: OFFLINE (Istirahat)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: _isOnline
                              ? AppColors.onlineGreenDark
                              : const Color(0xFF17152B),
                        ),
                      ),
                      Text(
                        _isOnline
                            ? 'Geser tombol untuk off'
                            : 'Geser tombol untuk mulai cari order',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF3E3660),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Switch Tombol On / Off
          Switch(
            key: const Key('switch_driver_online'),
            value: _isOnline,
            onChanged: _isPendingApproval ? null : _toggleOnlineStatus,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.onlineGreen,
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: Colors.grey.shade400,
          ),
        ],
      ),
    );
  }

  /// Card Proteksi Talangan (Figma: dasboard driver 1.png & dasboard driver.png)
  Widget _buildProteksiTalanganCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFC6BCFF).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Badge Pill Putih: PROTEKSI TALANGAN
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'PROTEKSI TALANGAN',
              style: TextStyle(
                color: Color(0xFF6B48FC),
                fontWeight: FontWeight.w800,
                fontSize: 11,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(height: 12),

          const Text(
            'Modal Kas Belanja Hari Ini',
            style: TextStyle(
              color: Color(0xFF17152B),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),

          // Nominal Besar
          Text(
            _cashLimit,
            style: const TextStyle(
              color: Color(0xFF17152B),
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),

          const Text(
            'Sistem hanya akan memberi order titip belanja dengan total nota kas belanja anda. Tidak dipaksa menalangi lebih.',
            style: TextStyle(
              color: Color(0xFF444444),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),

          // Tombol Garis Putus-putus: Atur Batas Modal Kas Belanja ->
          InkWell(
            onTap: _showAturModalKasSheet,
            borderRadius: BorderRadius.circular(16),
            child: DashedBorderContainer(
              borderRadius: 16,
              strokeColor: const Color(0xFF6B48FC),
              strokeWidth: 1.5,
              backgroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: const Center(
                child: Text(
                  'Atur Batas Modal Kas Belanja ->',
                  style: TextStyle(
                    color: Color(0xFF6B48FC),
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Card Grafik Pendapatan Bersih (Figma: dasboard driver 1.png & dasboard driver.png)
  Widget _buildDailyIncomeCard() {
    final dataList = _currentPeriodData;
    final safeIndex = _selectedIncomeItemIndex.clamp(0, dataList.length - 1);
    final activeData = dataList[safeIndex];
    final isTodayOrCurrent = activeData.isCurrent;
    final int activeAmount = activeData.amount;
    final int activeTrips = activeData.trips;
    final String activeDate = activeData.dateText;

    final String cardTitle = _getCardTitle(activeData);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Judul & Tanggal
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  cardTitle,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF6B48FC),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                activeDate,
                style: const TextStyle(
                  color: Color(0xFF888888),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Pilihan Periode: Per Hari, Per Minggu, Per Bulan, Per Tahun
          _buildPeriodChipBar(),
          const SizedBox(height: 6),

          // Nilai Pendapatan & Toggle Tipe Grafik
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _formatRupiah(activeAmount),
                      style: const TextStyle(
                        color: Color(0xFF17152B),
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isTodayOrCurrent && activeTrips == 0
                          ? 'Belum ada trip hari ini'
                          : activeTrips == 0
                              ? 'Tidak ada trip'
                              : '$activeTrips trip selesai',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF777777),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Segmented Toggle: Batang (Bar) & Garis (Line)
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F1FD),
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildChartTypeTab(
                      icon: Icons.bar_chart_rounded,
                      isActive: !_isLineChartMode,
                      tooltip: 'Batang',
                      onTap: () {
                        setState(() {
                          _isLineChartMode = false;
                        });
                      },
                    ),
                    _buildChartTypeTab(
                      icon: Icons.show_chart_rounded,
                      isActive: _isLineChartMode,
                      tooltip: 'Garis',
                      onTap: () {
                        setState(() {
                          _isLineChartMode = true;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Sub-header Info Grafik
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _getPeriodSubheader(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF8E8BA7),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _getPeriodTotalText(),
                style: const TextStyle(
                  color: Color(0xFF6B48FC),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Area Visual Grafik (Batang / Garis)
          SizedBox(
            height: 74,
            child: _isLineChartMode
                ? _buildLineChartView()
                : _buildBarChartView(),
          ),
          const SizedBox(height: 8),

          Divider(color: Colors.grey.shade200, height: 1),
          const SizedBox(height: 8),

          // Footer Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Trip Selesai: $activeTrips Order',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF555555),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _getPeriodFooterSummary(activeData),
                style: const TextStyle(
                  color: Color(0xFF6B48FC),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _getCardTitle(IncomeChartItem item) {
    if (_selectedIncomePeriod == IncomePeriod.mingguan && item.isCurrent) {
      return 'Pendapatan Bersih Hari Ini';
    }
    if (_selectedIncomePeriod == IncomePeriod.harian) {
      return 'Pendapatan Bersih Hari Ini';
    }
    switch (_selectedIncomePeriod) {
      case IncomePeriod.harian:
        return 'Pendapatan Bersih Hari Ini';
      case IncomePeriod.mingguan:
        return 'Pendapatan Bersih ${item.fullLabel}';
      case IncomePeriod.bulanan:
        return 'Pendapatan Bersih Bulan ${_monthFullNames[DateTime.now().month - 1]}';
      case IncomePeriod.tahunan:
        return 'Pendapatan Bersih Tahun ${DateTime.now().year}';
    }
  }

  String _getPeriodSubheader() {
    final now = DateTime.now();
    switch (_selectedIncomePeriod) {
      case IncomePeriod.harian:
        return 'Harian (Hari Ini)';
      case IncomePeriod.mingguan:
        return 'Mingguan (7 Hari)';
      case IncomePeriod.bulanan:
        return 'Bulanan (${_monthShortNames[now.month - 1]} ${now.year})';
      case IncomePeriod.tahunan:
        return 'Tahunan (${now.year})';
    }
  }

  String _getPeriodTotalText() {
    final total = _currentPeriodData.fold<int>(0, (sum, e) => sum + e.amount);
    return 'Total: ${_formatRupiah(total)}';
  }

  String _getPeriodFooterSummary(IncomeChartItem activeData) {
    final totalTrips =
        _currentPeriodData.fold<int>(0, (sum, e) => sum + e.trips);
    switch (_selectedIncomePeriod) {
      case IncomePeriod.harian:
        return 'Hari Ini: $totalTrips Order';
      case IncomePeriod.mingguan:
        return activeData.isCurrent
            ? 'Mingguan: $totalTrips Order'
            : '${activeData.fullLabel}: ${activeData.trips} Order';
      case IncomePeriod.bulanan:
        return 'Bulanan: $totalTrips Order';
      case IncomePeriod.tahunan:
        return 'Tahunan: $totalTrips Order';
    }
  }

  Widget _buildPeriodChipBar() {
    return Row(
      children: [
        _buildPeriodChip(IncomePeriod.harian, 'Per Hari'),
        const SizedBox(width: 4),
        _buildPeriodChip(IncomePeriod.mingguan, 'Per Minggu'),
        const SizedBox(width: 4),
        _buildPeriodChip(IncomePeriod.bulanan, 'Per Bulan'),
        const SizedBox(width: 4),
        _buildPeriodChip(IncomePeriod.tahunan, 'Per Tahun'),
      ],
    );
  }

  Widget _buildPeriodChip(IncomePeriod period, String label) {
    final isSelected = _selectedIncomePeriod == period;
    return Expanded(
      child: GestureDetector(
        onTap: () => _onPeriodChanged(period),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color:
                isSelected ? const Color(0xFF6B48FC) : const Color(0xFFF3F1FD),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color:
                  isSelected ? const Color(0xFF6B48FC) : const Color(0xFFE5DEFF),
              width: 1,
            ),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF6E6A8A),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChartTypeTab({
    required IconData icon,
    required bool isActive,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF6B48FC) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            icon,
            size: 15,
            color: isActive ? Colors.white : const Color(0xFF8E8BA7),
          ),
        ),
      ),
    );
  }

  Widget _buildBarChartView() {
    final dataList = _currentPeriodData;
    int maxAmount = dataList.map((e) => e.amount).reduce(math.max);
    if (maxAmount <= 0) maxAmount = 100000;

    final double barWidth = dataList.length > 8
        ? 12.0
        : dataList.length > 5
            ? 18.0
            : 28.0;
    final double labelFontSize = dataList.length > 8 ? 9.0 : 10.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(dataList.length, (index) {
        final item = dataList[index];
        final isSelected = index == _selectedIncomeItemIndex;
        final int amount = item.amount;
        final bool isCurrent = item.isCurrent;
        final double barRatio = amount > 0 ? (amount / maxAmount) : 0.0;
        final double fillHeight = amount == 0 ? 4.0 : (barRatio * 32.0 + 6.0);

        return Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                _selectedIncomeItemIndex = index;
              });
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Batang Grafik
                Container(
                  width: barWidth,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2F0FD),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.bottomCenter,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutQuad,
                    width: barWidth,
                    height: fillHeight,
                    decoration: BoxDecoration(
                      gradient: isSelected
                          ? const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF8B68FC), Color(0xFF6B48FC)],
                            )
                          : null,
                      color: isSelected ? null : const Color(0xFFC6BCFF),
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: const Color(0xFF6B48FC)
                                    .withValues(alpha: 0.35),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 4),

                // Label Hari / Bulan / Jam
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: labelFontSize,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected
                          ? const Color(0xFF6B48FC)
                          : const Color(0xFF888888),
                    ),
                  ),
                ),

                // Indikator Titik Periode Berjalan
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  width: 3,
                  height: 3,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isCurrent
                        ? const Color(0xFF6B48FC)
                        : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildLineChartView() {
    final dataList = _currentPeriodData;
    final values = dataList.map((e) => e.amount).toList();
    int maxVal = values.reduce(math.max);
    if (maxVal <= 0) maxVal = 100000;
    final double labelFontSize = dataList.length > 8 ? 9.0 : 10.0;

    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  final step =
                      constraints.maxWidth / (dataList.length - 1);
                  final touchedIndex =
                      (details.localPosition.dx / step).round().clamp(
                            0,
                            dataList.length - 1,
                          );
                  setState(() {
                    _selectedIncomeItemIndex = touchedIndex;
                  });
                },
                child: CustomPaint(
                  size: Size(constraints.maxWidth, constraints.maxHeight),
                  painter: _IncomeLineChartPainter(
                    values: values,
                    selectedIndex: _selectedIncomeItemIndex.clamp(
                        0, dataList.length - 1),
                    maxValue: maxVal,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 2),
        // Day labels under line chart
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(dataList.length, (index) {
            final item = dataList[index];
            final isSelected = index == _selectedIncomeItemIndex;
            final isCurrent = item.isCurrent;
            return GestureDetector(
              onTap: () {
                setState(() {
                  _selectedIncomeItemIndex = index;
                });
              },
              child: SizedBox(
                width: dataList.length > 8 ? 16 : 24,
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: labelFontSize,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected
                              ? const Color(0xFF6B48FC)
                              : const Color(0xFF888888),
                        ),
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(top: 1),
                      width: 3,
                      height: 3,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isCurrent
                            ? const Color(0xFF6B48FC)
                            : Colors.transparent,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  /// Tombol Buka Radar Maps Sekarang (Figma: dasboard driver.png)
  Widget _buildOpenRadarButton() {
    return InkWell(
      onTap: () {
        setState(() {
          _orderState = RadarOrderState.searching;
          if (widget.enableRadarAnimation) {
            _pulseController.repeat();
          }
        });
        _scheduleNextAutoOrder();
        if (_isOnline) {
          _startPolling();
          _subscribeRtdbOffers();
        }
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.location_on,
              color: Color(0xFF6B48FC),
              size: 20,
            ),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Buka radar maps sekarang',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFF17152B),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatNominal(int value) {
    final s = value.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(s[i]);
    }
    return buffer.toString();
  }

  /// Modal Bottom Sheet Atur Modal Kas Belanja (Figma: atur batas modal kas.png)
  void _showAturModalKasSheet() {
    final String initialDigits = _cashLimit.replaceAll(RegExp(r'[^0-9]'), '');
    final int initialInt = int.tryParse(initialDigits) ?? 200000;
    final String initialFormatted = _formatNominal(initialInt);

    final TextEditingController amountController =
        TextEditingController(text: initialFormatted);
    final FocusNode amountFocusNode = FocusNode();
    String selectedAmount = 'Rp $initialFormatted';
    bool isManualMode =
        selectedAmount != 'Rp 200.000' && selectedAmount != 'Rp 300.000';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bool is200k =
                !isManualMode && selectedAmount == 'Rp 200.000';
            final bool is300k = !isManualMode &&
                (selectedAmount == 'Rp 300.000' ||
                    selectedAmount == 'Rp 300.000 (Maks)');
            final bool isManual = isManualMode || (!is200k && !is300k);

            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 16,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF533EC4),
                    Color(0xFF7A64E8),
                  ],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Handle Bar
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Title
                      const Text(
                        'ATUR MODAL KAS',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Subtitle
                      const Text(
                        'Berapa uang tunai yang Anda bawa di saku hari ini untuk membelanjakan titipan customer ?',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Input Box Display Nominal
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isManual
                                ? const Color(0xFF6B48FC)
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Text(
                              'Rp ',
                              style: TextStyle(
                                color: Color(0xFF17152B),
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                controller: amountController,
                                focusNode: amountFocusNode,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.done,
                                style: const TextStyle(
                                  color: Color(0xFF17152B),
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                ),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                  border: InputBorder.none,
                                  hintText: '0',
                                  hintStyle: TextStyle(
                                    color: Color(0xFF9E9E9E),
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                inputFormatters: [
                                  _RupiahInputFormatter(),
                                ],
                                onTap: () {
                                  setModalState(() {
                                    isManualMode = true;
                                  });
                                },
                                onChanged: (val) {
                                  setModalState(() {
                                    isManualMode = true;
                                    if (val.trim().isEmpty) {
                                      selectedAmount = 'Rp 0';
                                    } else {
                                      selectedAmount = 'Rp $val';
                                    }
                                  });
                                },
                                onSubmitted: (_) {
                                  amountFocusNode.unfocus();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Pilihan Cepat Nominal (Rp 200.000 & Rp 300.000 Maks)
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                setModalState(() {
                                  selectedAmount = 'Rp 200.000';
                                  amountController.text = '200.000';
                                  isManualMode = false;
                                });
                                amountFocusNode.unfocus();
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: is200k
                                        ? const Color(0xFF6B48FC)
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: const Center(
                                  child: Text(
                                    'Rp 200.000',
                                    style: TextStyle(
                                      color: Color(0xFF6B48FC),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                setModalState(() {
                                  selectedAmount = 'Rp 300.000';
                                  amountController.text = '300.000';
                                  isManualMode = false;
                                });
                                amountFocusNode.unfocus();
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: is300k
                                        ? const Color(0xFF6B48FC)
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: const Center(
                                  child: Text(
                                    'Rp 300.000 (Maks)',
                                    style: TextStyle(
                                      color: Color(0xFF6B48FC),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Tombol Input Manual
                      InkWell(
                        onTap: () {
                          setModalState(() {
                            isManualMode = true;
                          });
                          amountFocusNode.requestFocus();
                          amountController.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: amountController.text.length,
                          );
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: isManual
                                ? Colors.white.withValues(alpha: 0.35)
                                : Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isManual
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: const Center(
                            child: Text(
                              'Input Manual',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Tombol Simpan Perubahan
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            final cleanDigits = amountController.text
                                .replaceAll(RegExp(r'[^0-9]'), '');
                            final int val = int.tryParse(cleanDigits) ?? 0;
                            final String finalAmount = val > 0
                                ? 'Rp ${_formatNominal(val)}'
                                : selectedAmount;
                            setState(() {
                              _cashLimit = finalAmount;
                            });
                            if (val > 0 && DriverApiService().hasSession) {
                              final dId = widget.driverId ??
                                  DriverApiService().cachedDriverId;
                              if (dId != null && dId.isNotEmpty) {
                                unawaited(
                                  DriverApiService()
                                      .updateDriverStatus(
                                        dId,
                                        cashFloatAmount: val,
                                      )
                                      .then((_) {}, onError: (_) {}),
                                );
                              }
                            }
                            Navigator.pop(context);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF17152B),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          child: const Text(
                            'Simpan Perubahan',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      amountController.dispose();
      amountFocusNode.dispose();
    });
  }

  /// 5. Konten Bawah (Searching Pill / Incoming Order Sheet / Accepted Sheet)
  Widget _buildBottomOrderContent() {
    if (!_isOnline) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Center(
            child: Text(
              'Anda sedang Offline. Aktifkan status untuk bekerja.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6E6A8A),
              ),
            ),
          ),
        ),
      );
    }

    switch (_orderState) {
      case RadarOrderState.dashboard:
        return const SizedBox.shrink();
      case RadarOrderState.searching:
        return _buildSearchingCard();
      case RadarOrderState.incoming:
        return _buildIncomingOrderSheet();
      case RadarOrderState.accepted:
        return _buildAcceptedOrderSheet();
      case RadarOrderState.completed:
        return const SizedBox.shrink();
    }
  }

  /// Floating White Card: "Mencari orderan terbaik..."
  Widget _buildSearchingCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: GestureDetector(
        onTap: () {
          _orderCooldowns.clear();
          unawaited(_pollAvailableOrdersOnce());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: widget.enableRadarAnimation
                    ? const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                      )
                    : const CircularProgressIndicator(
                        value: 0.75,
                        strokeWidth: 2.5,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                      ),
              ),
              const SizedBox(width: 14),
              const Flexible(
                child: Text(
                  'Mencari orderan terbaik...',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.refresh_rounded,
                size: 18,
                color: Color(0xFF6B48FC),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Modal / Bottom Sheet Orderan Masuk (Sesuai masing-masing layanan di Figma)
  Widget _buildIncomingOrderSheet() {
    switch (_currentOrder.serviceType) {
      case 'FLEXFOOD':
        return _buildFlexFoodIncomingSheet();
      case 'FLEXSEND':
        return _buildFlexSendIncomingSheet();
      case 'FLEXRIDE':
      default:
        return _buildFlexRideIncomingSheet();
    }
  }

  /// 1. Modal Orderan Antar Penumpang (FlexRide)
  /// Sesuai Figma/HalamanRadarFlexRide/orderan penumpang.png & orderan penumpang 3 d.png
  /// Menerima dan menolak pesanan menggunakan DUA SLIDER GESER (Swipe Action) berlawanan arah.
  Widget _buildFlexRideIncomingSheet() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF635698).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle Bar Putih
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white60,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header Badge & Countdown
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _currentOrder.badgeBgColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _currentOrder.serviceBadge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _currentOrder.badgeTextColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$_countdownSeconds Detik',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: _countdownSeconds <= 3
                          ? const Color(0xFFFF3B30)
                          : AppColors.dark,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Kartu Putih Rincian Penumpang
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Profil & Ongkir
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF6B48FC),
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Icon(
                            _currentOrder.customerIcon,
                            color: const Color(0xFF6B48FC),
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _passengerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.dark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8B68FC),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _fareText,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF00FF66),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Titik Jemput
                  _buildLocationRow(
                    icon: Icons.radio_button_checked,
                    iconColor: const Color(0xFF00C853),
                    title: 'Titik jemput : $_pickupAddress',
                    mapsKey: const Key('btn_maps_pickup'),
                    onMapsTap: () => _openMaps(_pickupAddress),
                  ),
                  const SizedBox(height: 8),

                  // Titik Tujuan
                  _buildLocationRow(
                    icon: Icons.location_on,
                    iconColor: const Color(0xFF6B48FC),
                    title: 'Tujuan: $_destinationAddress',
                    mapsKey: const Key('btn_maps_destination'),
                    onMapsTap: () => _openMaps(_destinationAddress),
                  ),
                  const SizedBox(height: 10),

                  // Info Jarak & Estimasi
                  Text(
                    _tripDetails,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF6E6A8A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Tombol Geser / Aksi Menerima Orderan
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildSwipeActionButton(
              text: 'Geser untuk menerima orderan ->',
              isAccept: true,
              onAction: _acceptOrder,
            ),
          ),
          const SizedBox(height: 10),

          // Tombol Geser / Aksi Menolak Orderan
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildSwipeActionButton(
              text: '<- Geser untuk menolak orderan',
              isAccept: false,
              onAction: _rejectOrder,
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  /// 2. Modal Orderan Pesan Makanan (FlexFood)
  /// Sesuai Figma/HalamanRadarFlexFood/pemesanan makanan.png
  /// Menerima dan menolak pesanan menggunakan DUA TOMBOL TAP BERDAMPINGAN (SKIP>> & Terima Order Belanja).
  Widget _buildFlexFoodIncomingSheet() {
    final live = _activeLiveOrder ?? _liveIncomingOrder;
    final int netEarning = live != null
        ? (live.driverNetEarning > 0
            ? live.driverNetEarning
            : (live.deliveryFee > 0 ? live.deliveryFee : live.totalPrice))
        : 15000;
    final String earningText = 'Rp ${_formatNominal(netEarning)}';

    final String rawPayment = (live?.paymentMethod ?? '').trim().toUpperCase();
    final bool isCash = live != null &&
        (rawPayment.contains('CASH') ||
            rawPayment.contains('TUNAI') ||
            rawPayment.contains('COD'));
    final String paymentLabel = live == null
        ? 'Non-Tunai (E-Wallet)'
        : (isCash ? 'Tunai / COD' : 'Non-Tunai (E-Wallet)');
    final Color paymentBg =
        isCash ? const Color(0xFFFFF3E0) : const Color(0xFFE0F8EE);
    final Color paymentBorder =
        isCash ? const Color(0xFFFF9800) : const Color(0xFF00C853);
    final Color paymentFg =
        isCash ? const Color(0xFFE65100) : const Color(0xFF008940);

    final String storeTitle = live != null
        ? (live.storeName.isNotEmpty
            ? live.storeName
            : (live.pickupAddress.isNotEmpty
                ? live.pickupAddress
                : 'Resto Mitra RideOn'))
        : 'Resto Mitra RideOn';
    final String storeMapsQuery;
    if (live != null && (live.pickupLat != 0 || live.pickupLng != 0)) {
      storeMapsQuery = '${live.pickupLat},${live.pickupLng}';
    } else {
      storeMapsQuery = live != null && live.pickupAddress.isNotEmpty
          ? live.pickupAddress
          : storeTitle;
    }

    final String deliveryBase = live != null
        ? (live.deliveryAddress.isNotEmpty
            ? live.deliveryAddress
            : 'Alamat pengantaran pelanggan')
        : 'Alamat pengantaran pelanggan';
    final String customerName = (live?.customerName ?? '').trim();
    final String deliveryTitle = (live != null &&
            customerName.isNotEmpty &&
            !deliveryBase.toLowerCase().contains(customerName.toLowerCase()))
        ? '$deliveryBase ($customerName)'
        : deliveryBase;

    final String distanceText = live != null && live.distanceKm > 0
        ? 'Total Jarak Tempuh: ${live.distanceKm.toStringAsFixed(1)} km Estimasi: ${(live.distanceKm * 2.5).ceil().clamp(3, 90)} menit'
        : 'Total Jarak Tempuh: -';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF635698).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle Bar Putih
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white60,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Pill Hitam Atas: ORDERAN BARU MASUK!
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Header Kategori & Waktu (PESAN MAKANAN - 16 Detik)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'PESAN MAKANAN',
                    style: TextStyle(
                      color: Color(0xFF6B48FC),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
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
          ),
          const SizedBox(height: 10),

          // Kartu Putih 1: Pendapatan Bersih & Non-Tunai
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pendapatan Bersih',
                          style: TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          earningText,
                          style: const TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: paymentBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: paymentBorder),
                    ),
                    child: Text(
                      paymentLabel,
                      style: TextStyle(
                        color: paymentFg,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Kartu Putih 2: Rute Resto & Lokasi Antar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Titik Resto
                  Row(
                    children: [
                      const Icon(
                        Icons.radio_button_checked,
                        color: Color(0xFF00C853),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          storeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF17152B),
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      _buildMapsBadge(
                        key: const Key('btn_maps_food_resto'),
                        onTap: () => _openMaps(storeMapsQuery),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Titik Antar
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on,
                        color: Color(0xFF6B48FC),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          deliveryTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF555555),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Divider(color: Color(0xFFEEEEEE)),
                  const SizedBox(height: 4),

                  // Total Jarak Tempuh
                  Text(
                    distanceText,
                    style: const TextStyle(
                      color: Color(0xFF777777),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Bottom Action Buttons: SKIP>> & Terima Order Belanja
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                // SKIP>> Button (Tolak Order Makanan)
                Expanded(
                  flex: 2,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('btn_skip_food'),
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
                ),
                const SizedBox(width: 10),

                // Terima Order Belanja Button (Terima Order Makanan)
                Expanded(
                  flex: 3,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('btn_accept_food'),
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
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  /// 3. Modal Orderan Titip Belanja (FlexSend)
  /// Sesuai Figma/HalamanRadarFlexSend/Orderan masuk.png & Orderan masuk (waktu hampir habis).png
  /// Menerima dan menolak pesanan menggunakan DUA TOMBOL TAP BERDAMPINGAN (SKIP>> & Terima Order Belanja)
  /// serta menampilkan banner peringatan saat waktu hampir habis (<= 10 detik).
  Widget _buildFlexSendIncomingSheet() {
    final live = _activeLiveOrder ?? _liveIncomingOrder;
    final int netEarning = live != null
        ? (live.driverNetEarning > 0
            ? live.driverNetEarning
            : (live.deliveryFee > 0 ? live.deliveryFee : 0))
        : 0;
    final int talanganEst = live != null
        ? (live.talanganEstAmount > 0 ? live.talanganEstAmount : live.subtotal)
        : 0;
    final String earningText = 'Rp ${_formatNominal(netEarning)}';
    final String talanganText = 'Rp ${_formatNominal(talanganEst)}';

    final String pickupAddr = live != null && live.pickupAddress.isNotEmpty
        ? live.pickupAddress
        : (live != null && live.storeName.isNotEmpty
            ? live.storeName
            : 'Lokasi belanja pelanggan');
    final int itemCount = live?.items.fold<int>(0, (s, i) => s + i.qty) ?? 0;
    final String pickupLabel =
        itemCount > 0 ? '$pickupAddr ($itemCount Item)' : pickupAddr;

    final String destBase = live != null && live.deliveryAddress.isNotEmpty
        ? live.deliveryAddress
        : 'Alamat pengantaran pelanggan';
    final String custName = (live?.customerName ?? '').trim();
    final String destLabel = (custName.isNotEmpty &&
            !destBase.toLowerCase().contains(custName.toLowerCase()))
        ? '$destBase ($custName)'
        : destBase;

    final String distanceText = live != null && live.distanceKm > 0
        ? 'Total Jarak Tempuh: ${live.distanceKm.toStringAsFixed(1)} km Estimasi: ${(live.distanceKm * 2.5).ceil().clamp(3, 90)} menit'
        : 'Total Jarak Tempuh: -';

    final List<OrderPickupStop> stops = live?.pickupStops ?? const [];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF635698).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle Bar Putih
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white60,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Banner Waktu Kritis jika <= 10 detik, atau Pill ORDERAN BARU MASUK!
          if (_countdownSeconds <= 10)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFDADA),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'Waktu hampir habis! Orderan akan otomatis dialihkan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF8A1F1D),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                  letterSpacing: 0.5,
                ),
              ),
            ),
          const SizedBox(height: 10),

          // Header Kategori & Waktu (TITIP BELANJA - 18 Detik)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(
                        Icons.shopping_bag_rounded,
                        color: Color(0xFF6B48FC),
                        size: 16,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'TITIP BELANJA',
                        style: TextStyle(
                          color: Color(0xFF6B48FC),
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _countdownSeconds <= 10
                        ? const Color(0xFFFFDADA)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$_countdownSeconds Detik',
                    style: TextStyle(
                      color: _countdownSeconds <= 10
                          ? const Color(0xFF8A1F1D)
                          : const Color(0xFF17152B),
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Dua Kartu Berdampingan (Pendapatan Bersih & Estimasi Talangan)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pendapatan Bersih',
                          style: TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          earningText,
                          style: const TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Ongkir rute + kuota item',
                          style: TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Estimasi Talangan',
                          style: TextStyle(
                            color: Color(0xFF6B48FC),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          talanganText,
                          style: const TextStyle(
                            color: Color(0xFF6B48FC),
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Sesuai modal kas driver',
                          style: TextStyle(
                            color: Color(0xFF00A859),
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Kartu Rute Multi-Toko & Antar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (stops.isNotEmpty)
                    for (int i = 0; i < stops.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              stops[i].storeName.isNotEmpty
                                  ? stops[i].storeName
                                  : stops[i].address,
                              style: const TextStyle(
                                color: Color(0xFF17152B),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          _buildMapsBadge(
                            key: Key('btn_maps_send_stop${i + 1}'),
                            onTap: () => _openMaps(
                              stops[i].address.isNotEmpty
                                  ? stops[i].address
                                  : stops[i].storeName,
                            ),
                          ),
                        ],
                      ),
                    ]
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            pickupLabel,
                            style: const TextStyle(
                              color: Color(0xFF17152B),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        _buildMapsBadge(
                          key: const Key('btn_maps_send_stop1'),
                          onTap: () => _openMaps(pickupAddr),
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          destLabel,
                          style: const TextStyle(
                            color: Color(0xFF555555),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _buildMapsBadge(
                        key: const Key('btn_maps_send_dest'),
                        onTap: () => _openMaps(destBase),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(color: Color(0xFFEEEEEE)),
                  const SizedBox(height: 4),
                  Text(
                    distanceText,
                    style: const TextStyle(
                      color: Color(0xFF777777),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Tombol Aksi: SKIP>> & Terima Order Belanja
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  flex: 1,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('btn_skip_send'),
                      onTap: _rejectOrder,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF6B48FC)),
                        ),
                        child: const Center(
                          child: Text(
                            'SKIP>>',
                            style: TextStyle(
                              color: Color(0xFF6B48FC),
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('btn_accept_send'),
                      onTap: _acceptOrder,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(14),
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
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  /// Navigasi dilakukan penuh di dalam peta RideOn (tanpa tombol alih ke Google Maps).
  Widget _buildMapsBadge({required Key key, required VoidCallback onTap}) {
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

  String _getInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length > 1) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.isNotEmpty
        ? name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase()
        : 'RO';
  }

  /// Baris Titik Lokasi penuh di dalam aplikasi (tanpa tombol alih ke Google Maps).
  Widget _buildLocationRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    VoidCallback? onMapsTap,
    Key? mapsKey,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.dark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Slider / Button Geser Orderan
  Widget _buildSwipeActionButton({
    required String text,
    required bool isAccept,
    required VoidCallback onAction,
  }) {
    return SwipeActionButton(
      text: text,
      isAccept: isAccept,
      onAction: onAction,
    );
  }

  /// Sheet Setelah Orderan Diterima (Collapsible seperti Customer App)
  Widget _buildAcceptedOrderSheet() {
    final screenHeight = MediaQuery.of(context).size.height;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          constraints: BoxConstraints(maxHeight: screenHeight * 0.72),
          decoration: BoxDecoration(
            color: const Color(0xFF635698).withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Interactive Drag Handle Bar (tap atau swipe turun/naik)
              GestureDetector(
                key: const Key('accepted_sheet_drag_handle'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(
                  () => _isAcceptedSheetCollapsed = !_isAcceptedSheetCollapsed,
                ),
                onVerticalDragStart: (_) => _acceptedSheetDragDelta = 0.0,
                onVerticalDragUpdate: (details) =>
                    _acceptedSheetDragDelta += details.delta.dy,
                onVerticalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0.0;
                  if (velocity > 150 || _acceptedSheetDragDelta > 24) {
                    if (!_isAcceptedSheetCollapsed) {
                      setState(() => _isAcceptedSheetCollapsed = true);
                    }
                  } else if (velocity < -150 || _acceptedSheetDragDelta < -24) {
                    if (_isAcceptedSheetCollapsed) {
                      setState(() => _isAcceptedSheetCollapsed = false);
                    }
                  }
                  _acceptedSheetDragDelta = 0.0;
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  alignment: Alignment.center,
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: Colors.white60,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),

              if (_isAcceptedSheetCollapsed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _currentOrder.serviceBadge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: _currentOrder.badgeTextColor,
                                ),
                              ),
                              Text(
                                '$_passengerName • $_fareText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF4A4458),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => ChatDetailScreen(
                                  customerName: _currentOrder.customerName,
                                  avatarInitials:
                                      _getInitials(_currentOrder.customerName),
                                  orderId: _activeLiveOrder?.id ??
                                      _liveIncomingOrder?.id,
                                ),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE8FF),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Icon(
                              Icons.chat_bubble_outline_rounded,
                              color: Color(0xFF6B48FC),
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: _showCompletionDialog,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00C853),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            minimumSize: const Size(76, 36),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Selesai',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
          // Header Badge
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _currentOrder.badgeBgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _currentOrder.serviceBadge,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: _currentOrder.badgeTextColor,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Kartu Putih Rincian Penumpang
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Profil & Ongkir
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF6B48FC),
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Icon(
                            _currentOrder.customerIcon,
                            color: const Color(0xFF6B48FC),
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _passengerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.dark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8B68FC),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _fareText,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF00FF66),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Titik Jemput
                  _buildLocationRow(
                    icon: Icons.radio_button_checked,
                    iconColor: const Color(0xFF00C853),
                    title: 'Titik jemput : $_pickupAddress',
                    mapsKey: const Key('btn_maps_pickup'),
                    onMapsTap: () => _openMaps(_pickupAddress),
                  ),
                  const SizedBox(height: 8),

                  // Titik Tujuan
                  _buildLocationRow(
                    icon: Icons.location_on,
                    iconColor: const Color(0xFF6B48FC),
                    title: 'Tujuan: $_destinationAddress',
                    mapsKey: const Key('btn_maps_destination'),
                    onMapsTap: () => _openMaps(_destinationAddress),
                  ),
                  const SizedBox(height: 10),

                  // Info Jarak
                  Text(
                    _tripDetails,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF6E6A8A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Banner Pengingat Sesuai Layanan
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0EDFE),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _currentOrder.safetyReminder,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF6B48FC),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Tombol Chat & Tombol Selesaikan Pengantaran
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => ChatDetailScreen(
                              customerName: _currentOrder.customerName,
                              avatarInitials: _getInitials(_currentOrder.customerName),
                              orderId: _activeLiveOrder?.id ?? _liveIncomingOrder?.id,
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(28),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.chat_bubble_rounded,
                              color: Color(0xFFC6BCFF),
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Masuk kehalaman chat',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Tombol Selesaikan Pengantaran
                ElevatedButton(
                  onPressed: _showCompletionDialog,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00C853),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  child: const Text(
                    'Selesai',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 6. Bottom Navigation Bar Sesuai Desain Figma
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
              // 1. Radar (Active)
              _buildNavItem(
                index: 0,
                icon: Icons.radar,
                label: 'Radar',
              ),
              // 2. Aktivitas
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

/// [SwipeActionButton]
/// Komponen Tombol Geser Interaktif (Swipe to Action)
/// Mendukung gesture drag horizontal real-time dengan animasi translasi knob,
/// visual track highlight saat digeser, spring-back animation saat dilepas sebelum tuntas,
/// haptic feedback, serta trigger aksi saat knob digeser tuntas (>= 60%) atau ditap.
class SwipeActionButton extends StatefulWidget {
  final String text;
  final bool isAccept;
  final VoidCallback onAction;

  const SwipeActionButton({
    super.key,
    required this.text,
    required this.isAccept,
    required this.onAction,
  });

  @override
  State<SwipeActionButton> createState() => _SwipeActionButtonState();
}

class _SwipeActionButtonState extends State<SwipeActionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  Animation<double>? _slideAnimation;

  double _dragOffset = 0.0;
  bool _isCompleted = false;

  static const double _knobSize = 36.0;
  static const double _horizontalPadding = 10.0;
  static const double _buttonHeight = 52.0;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _animController.addListener(() {
      if (_slideAnimation != null) {
        setState(() {
          _dragOffset = _slideAnimation!.value;
        });
      }
    });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    if (_isCompleted) return;
    if (_animController.isAnimating) {
      _animController.stop();
    }
  }

  void _onDragUpdate(DragUpdateDetails details, double maxDistance) {
    if (_isCompleted || maxDistance <= 0) return;
    setState(() {
      if (widget.isAccept) {
        // Geser ke kanan (drag ke kanan menambah offset)
        _dragOffset = (_dragOffset + details.primaryDelta!).clamp(0.0, maxDistance);
      } else {
        // Geser ke kiri (drag ke kiri delta negatif, offset bertambah)
        _dragOffset = (_dragOffset - details.primaryDelta!).clamp(0.0, maxDistance);
      }
    });
  }

  void _onDragEnd(DragEndDetails details, double maxDistance) {
    if (_isCompleted || maxDistance <= 0) return;
    final progress = _dragOffset / maxDistance;
    final velocity = details.primaryVelocity ?? 0.0;

    final bool swipedFast = widget.isAccept
        ? (velocity > 250 && progress > 0.15)
        : (velocity < -250 && progress > 0.15);

    if (progress >= 0.60 || swipedFast) {
      HapticFeedback.mediumImpact();
      _completeAction(maxDistance);
    } else {
      _animateBack();
    }
  }

  void _completeAction(double maxDistance) {
    _isCompleted = true;
    _slideAnimation = Tween<double>(begin: _dragOffset, end: maxDistance).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOut),
    );
    _animController.forward(from: 0.0).then((_) {
      if (mounted) {
        widget.onAction();
      }
    });
  }

  void _animateBack() {
    _slideAnimation = Tween<double>(begin: _dragOffset, end: 0.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOut),
    );
    _animController.forward(from: 0.0);
  }

  void _onTap(double maxDistance) {
    if (_isCompleted || maxDistance <= 0) return;
    HapticFeedback.lightImpact();
    _completeAction(maxDistance);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final maxDistance = (totalWidth - _knobSize - (_horizontalPadding * 2)).clamp(0.0, double.infinity);
        final progress = maxDistance > 0 ? (_dragOffset / maxDistance).clamp(0.0, 1.0) : 0.0;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onTap(maxDistance),
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: (details) => _onDragUpdate(details, maxDistance),
          onHorizontalDragEnd: (details) => _onDragEnd(details, maxDistance),
          onHorizontalDragCancel: _animateBack,
          child: Container(
            height: _buttonHeight,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF17152B),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Highlight track saat digeser
                if (widget.isAccept && _dragOffset > 0)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: _horizontalPadding + _dragOffset + (_knobSize / 2),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF6B48FC).withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ),
                if (!widget.isAccept && _dragOffset > 0)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: _horizontalPadding + _dragOffset + (_knobSize / 2),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF6B48FC).withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ),

                // Label Teks Aksi Geser
                Center(
                  child: Text(
                    (progress >= 0.7 || _isCompleted)
                        ? (widget.isAccept
                            ? 'Menerima orderan'
                            : 'Menolak orderan')
                        : widget.text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),

                // Knob Lingkaran Ungu '>>' atau '<<'
                Positioned(
                  left: widget.isAccept ? (_horizontalPadding + _dragOffset) : null,
                  right: !widget.isAccept ? (_horizontalPadding + _dragOffset) : null,
                  top: (_buttonHeight - _knobSize) / 2,
                  child: Container(
                    width: _knobSize,
                    height: _knobSize,
                    decoration: BoxDecoration(
                      color: const Color(0xFF6B48FC),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6B48FC).withValues(alpha: 0.4),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        widget.isAccept ? '>>' : '<<',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Formatter untuk input mata uang Rupiah dengan pemisah ribuan titik
class _RupiahInputFormatter extends TextInputFormatter {
  static const int _maxDigits = 9;

  _RupiahInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue.copyWith(text: '');
    }

    String digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.length > _maxDigits) {
      digitsOnly = digitsOnly.substring(0, _maxDigits);
    }
    if (digitsOnly.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final cleanDigits = digitsOnly.length > 1 && digitsOnly.startsWith('0')
        ? digitsOnly.replaceFirst(RegExp(r'^0+'), '')
        : digitsOnly;
    final String useDigits = cleanDigits.isEmpty ? '0' : cleanDigits;

    final buffer = StringBuffer();
    for (int i = 0; i < useDigits.length; i++) {
      if (i > 0 && (useDigits.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(useDigits[i]);
    }
    final formatted = buffer.toString();

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Painter untuk Grafik Garis Pendapatan Mingguan Driver
class _IncomeLineChartPainter extends CustomPainter {
  final List<int> values;
  final int selectedIndex;
  final int maxValue;

  const _IncomeLineChartPainter({
    required this.values,
    required this.selectedIndex,
    required this.maxValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final double width = size.width;
    final double height = size.height;
    final double stepX = width / (values.length - 1);
    final double maxVal = maxValue > 0 ? maxValue.toDouble() : 1.0;

    // Garis bantu horizontal putus-putus (grid line)
    final gridPaint = Paint()
      ..color = const Color(0xFFE8E5FB)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    for (int i = 1; i <= 2; i++) {
      final y = height * (i / 3);
      _drawDashedLine(canvas, Offset(0, y), Offset(width, y), gridPaint);
    }

    // Hitung koordinat titik tiap hari
    final points = <Offset>[];
    for (int i = 0; i < values.length; i++) {
      final x = i * stepX;
      final yRatio = values[i] / maxVal;
      final y = height - 10 - (yRatio * (height - 24));
      points.add(Offset(x, y));
    }

    // Bangun jalur kurva halus (spline)
    final path = Path();
    path.moveTo(points[0].dx, points[0].dy);

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final controlPoint1 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p0.dy);
      final controlPoint2 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p1.dy);
      path.cubicTo(controlPoint1.dx, controlPoint1.dy, controlPoint2.dx,
          controlPoint2.dy, p1.dx, p1.dy);
    }

    // Area bayangan gradien ungu di bawah garis
    final fillPath = Path.from(path);
    fillPath.lineTo(points.last.dx, height);
    fillPath.lineTo(points.first.dx, height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x556B48FC),
          Color(0x006B48FC),
        ],
      ).createShader(Rect.fromLTWH(0, 0, width, height))
      ..style = PaintingStyle.fill;

    canvas.drawPath(fillPath, fillPaint);

    // Garis grafik utama
    final linePaint = Paint()
      ..color = const Color(0xFF6B48FC)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, linePaint);

    // Titik-titik hari
    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      final isSel = i == selectedIndex;

      if (isSel) {
        // Lingkaran luar bercahaya saat aktif
        final glowPaint = Paint()
          ..color = const Color(0xFF6B48FC).withValues(alpha: 0.25)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(pt, 10, glowPaint);

        final selDotPaint = Paint()
          ..color = const Color(0xFF6B48FC)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(pt, 5, selDotPaint);

        final innerWhite = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill;
        canvas.drawCircle(pt, 2, innerWhite);
      } else {
        final dotBg = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill;
        canvas.drawCircle(pt, 3.5, dotBg);

        final dotBorder = Paint()
          ..color = const Color(0xFF8B68FC)
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(pt, 3.5, dotBorder);
      }
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const dashWidth = 4.0;
    const dashSpace = 4.0;
    double currentX = p1.dx;
    while (currentX < p2.dx) {
      canvas.drawLine(
        Offset(currentX, p1.dy),
        Offset(math.min(currentX + dashWidth, p2.dx), p1.dy),
        paint,
      );
      currentX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _IncomeLineChartPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.values != values ||
        oldDelegate.maxValue != maxValue;
  }
}
