import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../wallet/widgets/dashed_border_container.dart';

/// Enum Status Alur Layanan Radar & Belanja FlexSend Driver sesuai Figma
enum FlexSendOrderState {
  dashboard, // Figma: dasboard driver.png & dasboard driver 1.png
  radarSearching, // Figma: radar driver.png
  incoming, // Figma: Orderan masuk.png & Orderan masuk (waktu hampir habis).png
  shoppingChecklist, // Figma: iPhone 14 & 15 Pro - 9 s/d 15.png
  inputReceiptParking, // Figma: iPhone 14 & 15 Pro - 16.png
  delivering, // Figma: iPhone 14 & 15 Pro - 18.png
  completed, // Figma: iPhone 14 & 15 Pro - 19.png
}

/// Model Item Belanja untuk Checklist
class ShoppingItem {
  final String name;
  final String? notes;
  String priceText;
  bool isChecked;
  final TextEditingController priceController;

  ShoppingItem({
    required this.name,
    this.notes,
    required this.priceText,
    this.isChecked = false,
    String? initialPriceDigits,
  }) : priceController = TextEditingController(text: initialPriceDigits ?? '');
}

/// [RadarFlexSendScreen]
/// Implementasi Layar Radar & Order FlexSend (Titip Belanja) Mitra Driver sesuai Figma:
/// - Figma/HalamanRadarFlexSend/dasboard driver.png & dasboard driver 1.png (Dashboard Online/Offline & Proteksi Talangan)
/// - Figma/HalamanRadarFlexSend/atur batas modal kas.png (Modal Bottom Sheet Atur Modal Kas)
/// - Figma/HalamanRadarFlexSend/radar driver.png (Peta radar & pencarian order online)
/// - Figma/HalamanRadarFlexSend/Orderan masuk.png & Orderan masuk (waktu hampir habis).png (Modal Orderan Titip Belanja Masuk)
/// - Figma/HalamanRadarFlexSend/iPhone 14 & 15 Pro - 9 s/d 15.png (Checklist Belanja multi-lokasi & input harga)
/// - Figma/HalamanRadarFlexSend/iPhone 14 & 15 Pro - 16.png (Input Nota Belanja & Parkir)
/// - Figma/HalamanRadarFlexSend/iPhone 14 & 15 Pro - 17.png (Modal Konfirmasi Belanja)
/// - Figma/HalamanRadarFlexSend/iPhone 14 & 15 Pro - 18.png (Pengantaran pesanan di peta ke customer)
/// - Figma/HalamanRadarFlexSend/iPhone 14 & 15 Pro - 19.png (Modal Selesaikan Orderan & rincian biaya)
class RadarFlexSendScreen extends StatefulWidget {
  final String driverName;
  final String plateNumber;
  final String? orderId;
  final OrderModel? liveOrder;
  final bool initialIsOnline;
  final FlexSendOrderState initialOrderState;
  final bool enableRadarAnimation;
  final ValueChanged<int>? onTabSelected;
  final Future<void> Function(String address)? onOpenMaps;

  const RadarFlexSendScreen({
    super.key,
    this.driverName = 'Joni utama',
    this.plateNumber = 'BK 4892 ABC',
    this.orderId,
    this.liveOrder,
    this.initialIsOnline = true,
    this.initialOrderState = FlexSendOrderState.dashboard,
    this.enableRadarAnimation = true,
    this.onTabSelected,
    this.onOpenMaps,
  });

  @override
  State<RadarFlexSendScreen> createState() => _RadarFlexSendScreenState();
}

class _RadarFlexSendScreenState extends State<RadarFlexSendScreen>
    with SingleTickerProviderStateMixin {
  late bool _isOnline;
  late FlexSendOrderState _orderState;
  int _currentTabIndex = 0; // Tab 0: Radar

  // Radar Pulse Animation
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // Modal Kas Talangan State
  String _cashLimit = 'Rp 0';

  OrderModel? get _live => widget.liveOrder;

  String get _customerName {
    final name = (_live?.customerName ?? '').trim();
    return name.isNotEmpty ? name : 'Pelanggan';
  }

  String get _customerInitials {
    final parts = _customerName.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'P';
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  String _formatRp(int value) {
    final str = value.toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i != 0) buffer.write('.');
    }
    return 'Rp ${buffer.toString().split('').reversed.join()}';
  }

  String get _pickupTitle {
    final live = _live;
    if (live == null) return 'Lokasi belanja';
    if (live.pickupStops.isNotEmpty && live.pickupStops.first.storeName.isNotEmpty) {
      return live.pickupStops.first.storeName;
    }
    if (live.pickupAddress.isNotEmpty) return live.pickupAddress;
    if (live.storeName.isNotEmpty) return live.storeName;
    return 'Lokasi belanja';
  }

  String get _destTitle {
    final live = _live;
    if (live == null || live.deliveryAddress.isEmpty) return 'Alamat pengantaran';
    final base = live.deliveryAddress;
    final name = _customerName;
    if (name != 'Pelanggan' && !base.toLowerCase().contains(name.toLowerCase())) {
      return '$base ($name)';
    }
    return base;
  }

  String get _destAddressOnly =>
      (_live?.deliveryAddress.isNotEmpty == true) ? _live!.deliveryAddress : _destTitle;

  int get _netEarning {
    final live = _live;
    if (live == null) return 0;
    if (live.driverNetEarning > 0) return live.driverNetEarning;
    return live.deliveryFee > 0 ? live.deliveryFee : 0;
  }

  int get _talanganEst {
    final live = _live;
    if (live == null) return 0;
    return live.talanganEstAmount > 0 ? live.talanganEstAmount : live.subtotal;
  }

  int get _actualShoppingTotal {
    int sum = 0;
    for (final item in _lokasi1Items) {
      sum += _parseDigits(item.priceText);
    }
    for (final item in _lokasi2Items) {
      sum += _parseDigits(item.priceText);
    }
    return sum;
  }

  int get _effectiveShoppingTotal =>
      _actualShoppingTotal > 0 ? _actualShoppingTotal : _talanganEst;

  int get _totalParking =>
      _parseDigits(_parking1Controller.text) +
      _parseDigits(_parking2Controller.text);

  int get _grandTotal => _effectiveShoppingTotal + _totalParking + _netEarning;

  String get _orderCodeText {
    final live = _live;
    if (live != null && live.orderCode.isNotEmpty) return live.orderCode;
    final id = widget.orderId ?? live?.id ?? '';
    return id.isNotEmpty
        ? '#${id.substring(0, id.length.clamp(0, 8)).toUpperCase()}'
        : '-';
  }

  String get _distanceText {
    final live = _live;
    if (live != null && live.distanceKm > 0) {
      final mins = (live.distanceKm * 2.5).ceil().clamp(3, 90);
      return 'Total Jarak Tempuh: ${live.distanceKm.toStringAsFixed(1)} km Estimasi: $mins menit';
    }
    return 'Total Jarak Tempuh: -';
  }

  // Countdown timer untuk orderan titip belanja masuk
  int _countdownSeconds = 18;
  Timer? _countdownTimer;

  // Multi-Lokasi Belanja State
  int _currentShoppingLocationIndex = 0; // 0: Lokasi 1, 1: Lokasi 2

  late List<ShoppingItem> _lokasi1Items;
  late List<ShoppingItem> _lokasi2Items;

  final TextEditingController _parking1Controller =
      TextEditingController(text: 'Rp 0');
  final TextEditingController _parking2Controller =
      TextEditingController(text: 'Rp 0');
  bool _aiSummarizing = false;

  int _parseDigits(String raw) =>
      int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _aiSummarizeShopping() async {
    if (_aiSummarizing) return;
    setState(() => _aiSummarizing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final itemsDesc = [
        ..._lokasi1Items.map((e) => '${e.name} (${e.priceText})'),
        ..._lokasi2Items.map((e) => '${e.name} (${e.priceText})'),
      ].join(', ');
      final reply = await DriverApiService().aiChat(
        sessionId: 'flexsend-${widget.orderId ?? "local"}',
        message:
            'Ringkas daftar belanja titipan & retribusi parkir agar jelas dibacakan ke pelanggan: $itemsDesc. Parkir 1: ${_parking1Controller.text}, Parkir 2: ${_parking2Controller.text}.',
        systemPrompt:
            'Kamu asisten driver RideOn. Buat ringkasan belanja singkat, ramah, 2-3 kalimat Bahasa Indonesia.',
      );
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ringkasan Belanja AI'),
          content: Text(reply),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Ringkasan AI tidak tersedia: $e')),
      );
    } finally {
      if (mounted) setState(() => _aiSummarizing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _isOnline = widget.initialIsOnline;
    _orderState = widget.initialOrderState;

    _initShoppingItems();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    if (widget.enableRadarAnimation && _isOnline) {
      _pulseController.repeat();
    }

    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeOut,
    );

    if (_orderState == FlexSendOrderState.incoming &&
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
        final caller = _customerName.isNotEmpty
            ? _customerName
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

  Timer? _orderStatusPollTimer;
  StreamSubscription<DatabaseEvent>? _orderRtdbSub;
  WebRtcCallService? _incomingCallWatcher;
  bool _incomingCallDialogOpen = false;

  void _startOrderStatusSync() {
    final oid = (widget.orderId ?? widget.liveOrder?.id ?? '').trim();
    if (oid.isEmpty || !DriverApiService().hasSession) return;

    void handleRemoteStatus(String rawStatus) {
      if (!mounted) return;
      final st = rawStatus.trim().toUpperCase();
      if (st == 'COMPLETED' && _orderState != FlexSendOrderState.completed) {
        _orderStatusPollTimer?.cancel();
        _orderRtdbSub?.cancel();
        setState(() => _orderState = FlexSendOrderState.completed);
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
      if (!mounted || _orderState == FlexSendOrderState.completed) {
        _orderStatusPollTimer?.cancel();
        return;
      }
      try {
        final latest = await DriverApiService().getOrder(oid);
        handleRemoteStatus(latest.status);
      } catch (_) {}
    });
  }

  void _initShoppingItems() {
    final live = widget.liveOrder;
    if (live != null && live.items.isNotEmpty) {
      _lokasi1Items = live.items.map((item) {
        final totalItemPrice = item.price * item.qty;
        final formattedDigits = totalItemPrice > 0
            ? _formatRp(totalItemPrice).replaceFirst('Rp ', '')
            : '';
        return ShoppingItem(
          name: item.qty > 1 ? '${item.name} (${item.qty}x)' : item.name,
          priceText: totalItemPrice > 0 ? _formatRp(totalItemPrice) : 'Rp 0',
          isChecked: totalItemPrice > 0,
          initialPriceDigits: formattedDigits,
        );
      }).toList();
    } else if (live != null && _talanganEst > 0) {
      final formattedDigits = _formatRp(_talanganEst).replaceFirst('Rp ', '');
      _lokasi1Items = [
        ShoppingItem(
          name: _pickupTitle,
          priceText: _formatRp(_talanganEst),
          isChecked: false,
          initialPriceDigits: formattedDigits,
        ),
      ];
    } else {
      _lokasi1Items = [];
    }
    _lokasi2Items = [];
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _countdownTimer?.cancel();
    _orderStatusPollTimer?.cancel();
    _orderRtdbSub?.cancel();
    unawaited(_incomingCallWatcher?.stopListeningIncomingCalls());
    _parking1Controller.dispose();
    _parking2Controller.dispose();
    for (final item in _lokasi1Items) {
      item.priceController.dispose();
    }
    for (final item in _lokasi2Items) {
      item.priceController.dispose();
    }
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownSeconds = 18;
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
          _orderState = FlexSendOrderState.radarSearching;
        }
      });
    });
  }

  void _toggleOnlineStatus(bool value) {
    setState(() {
      _isOnline = value;
      if (!_isOnline) {
        _pulseController.stop();
        _countdownTimer?.cancel();
        _orderState = FlexSendOrderState.dashboard;
      } else if (widget.enableRadarAnimation) {
        _pulseController.repeat();
      }
    });
  }

  void _acceptOrder() {
    _countdownTimer?.cancel();
    setState(() {
      _orderState = FlexSendOrderState.shoppingChecklist;
    });
  }

  void _rejectOrder() {
    _countdownTimer?.cancel();
    setState(() {
      _orderState = FlexSendOrderState.radarSearching;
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
      _orderState != FlexSendOrderState.dashboard &&
      _orderState != FlexSendOrderState.radarSearching &&
      _orderState != FlexSendOrderState.completed;

  Widget _wrapOrderLock(Widget child) {
    final lock = _isHandlingOrder;
    return PopScope(
      canPop: !lock,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && lock) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selesaikan pesanan terlebih dahulu sebelum keluar.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Mode full page checklist shopping
    if (_orderState == FlexSendOrderState.shoppingChecklist) {
      return _wrapOrderLock(_buildShoppingChecklistScreen());
    }

    // Mode full page input nota & parkir
    if (_orderState == FlexSendOrderState.inputReceiptParking) {
      return _wrapOrderLock(_buildInputReceiptParkingScreen());
    }

    return _wrapOrderLock(
      Scaffold(
      backgroundColor: const Color(0xFFF0EFFF),
      body: Stack(
        children: [
          // Background Gradient Soft Purple untuk Dashboard
          if (_orderState == FlexSendOrderState.dashboard)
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

          // Layer Peta Satelit Radar
          if (_orderState != FlexSendOrderState.dashboard)
            Positioned.fill(
              child: _buildMapBackground(),
            ),

          // Konten Dashboard Utama (dasboard driver.png & dasboard driver 1.png)
          if (_orderState == FlexSendOrderState.dashboard)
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

          // Header Bar Driver pada Mode Radar / Pengantaran
          if (_orderState != FlexSendOrderState.dashboard)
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
                      if (_orderState == FlexSendOrderState.radarSearching) ...[
                        const SizedBox(height: 12),
                        _buildOnlineStatusCard(),
                      ],
                    ],
                  ),
                ),
              ),
            ),

          // Floating Bottom Content (Searching Pill, Incoming Modal, Delivering Sheet)
          if (_orderState != FlexSendOrderState.dashboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: 70.0 + MediaQuery.of(context).padding.bottom,
              child: _buildBottomOrderContent(),
            ),

          // Dialog Selesaikan Orderan (iPhone 14 & 15 Pro - 19.png)
          if (_orderState == FlexSendOrderState.completed)
            Positioned.fill(
              child: _buildCompletedOrderDialog(),
            ),

          // Bottom Navigation Bar
          if (_orderState == FlexSendOrderState.dashboard ||
              _orderState == FlexSendOrderState.radarSearching)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildBottomNavigationBar(),
            ),
        ],
      ),
      ),
    );
  }

  // ==========================================
  // WIDGET KOMPONEN DASBOR & HEADER
  // ==========================================

  Widget _buildTopHeaderRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Driver Profile Pill (Avatar + Nama + Plat)
        Flexible(
          child: InkWell(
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
                color: const Color(0xFFC6BCFF).withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      image: const DecorationImage(
                        image: AssetImage('assets/images/driver_avatar.png'),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.driverName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF17152B),
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          widget.plateNumber,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF555555),
                            fontWeight: FontWeight.w500,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),

        // Badge GPS SIAP
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFC6BCFF).withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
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
                Icons.location_on,
                color: Color(0xFF6B48FC),
                size: 16,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOnlineStatusCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFC6BCFF).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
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
                  width: 36,
                  height: 36,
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
                  child: Center(
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: _isOnline
                            ? AppColors.onlineGreen
                            : Colors.grey.shade400,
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
                        _isOnline
                            ? 'Geser tombol untuk off'
                            : 'Geser tombol untuk mulai cari order',
                        style: const TextStyle(
                          color: Color(0xFF3E3660),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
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

  /// Card Proteksi Talangan (dasboard driver.png)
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

  /// Card Pendapatan Bersih Hari Ini (dasboard driver.png)
  Widget _buildDailyIncomeCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Pendapatan Bersih Hari Ini',
                  style: TextStyle(
                    color: Color(0xFF6B48FC),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
                style: const TextStyle(
                  color: Color(0xFF888888),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          const Text(
            'Rp 0',
            style: TextStyle(
              color: Color(0xFF17152B),
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),

          const Text(
            'Belum ada trip hari ini',
            style: TextStyle(
              color: Color(0xFF777777),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 14),

          Divider(color: Colors.grey.shade200, height: 1),
          const SizedBox(height: 12),

          const Text(
            'Trip Selesai: 0 Order',
            style: TextStyle(
              color: Color(0xFF555555),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  /// Tombol Buka Radar Maps Sekarang
  Widget _buildOpenRadarButton() {
    return InkWell(
      onTap: () {
        setState(() {
          _orderState = FlexSendOrderState.radarSearching;
        });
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
              blurRadius: 12,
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

  // ==========================================
  // MODAL ATUR MODAL KAS BELANJA (atur batas modal kas.png)
  // ==========================================

  void _showAturModalKasSheet() {
    final String initialDigits = _cashLimit.replaceAll(RegExp(r'[^0-9]'), '');
    final int initialInt = int.tryParse(initialDigits) ?? 200000;
    final String initialFormatted = _formatNominal(initialInt);

    final TextEditingController amountController =
        TextEditingController(text: initialFormatted);
    final FocusNode amountFocusNode = FocusNode();
    String selectedAmount = 'Rp $initialFormatted';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bool is200k = selectedAmount == 'Rp 200.000';
            final bool is300k = selectedAmount.contains('300.000');
            final bool isManual = !is200k && !is300k;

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
                                onChanged: (val) {
                                  setModalState(() {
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
                                  selectedAmount = 'Rp 300.000 (Maks)';
                                  amountController.text = '300.000';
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
                                      color: Color(0xFF17152B),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Info Pill Proteksi Saldo
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Text(
                          'Pilih Proteksi Saldo Anda untuk menerima order dengan tidak melebihi talangan dana anda.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF6B48FC),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Tombol Simpan & Terapkan ke Radar
                      InkWell(
                        onTap: () {
                          final cleanDigits = amountController.text
                              .replaceAll(RegExp(r'[^0-9]'), '');
                          final int val = int.tryParse(cleanDigits) ?? 0;
                          final String finalAmount = val > 0
                              ? 'Rp ${_formatNominal(val)}'
                              : selectedAmount.replaceAll(' (Maks)', '');
                          setState(() {
                            _cashLimit = finalAmount;
                          });
                          Navigator.of(context).pop();
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            color: const Color(0xFF17152B),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Center(
                            child: Text(
                              'Simpan & Terapkan ke Radar',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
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
          },
        );
      },
    ).whenComplete(() {
      amountController.dispose();
      amountFocusNode.dispose();
    });
  }

  // ==========================================
  // PETA & RADAR ANIMATION
  // ==========================================

  Widget _buildMapBackground() {
    return DriverLiveMap(
      pickupLat: widget.liveOrder?.pickupLat,
      pickupLng: widget.liveOrder?.pickupLng,
      dropoffLat: widget.liveOrder?.dropoffLat,
      dropoffLng: widget.liveOrder?.dropoffLng,
      showRoute: _orderState != FlexSendOrderState.radarSearching,
    );
  }

  Widget _buildRadarPulseAnimation() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            // Gelombang luar
            Container(
              width: 280 * _pulseAnimation.value,
              height: 280 * _pulseAnimation.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF6B48FC)
                      .withValues(alpha: 1.0 - _pulseAnimation.value),
                  width: 2,
                ),
              ),
            ),
            // Gelombang tengah hijau putus-putus
            Container(
              width: 190 * _pulseAnimation.value,
              height: 190 * _pulseAnimation.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF00D26A)
                      .withValues(alpha: (1.0 - _pulseAnimation.value) * 0.8),
                  width: 1.5,
                ),
              ),
            ),
            // Titik Driver Hijau
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: const Color(0xFF00D26A),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBusyAreaBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: Color(0xFFFF9800),
            child: Icon(
              Icons.bar_chart_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
          SizedBox(width: 8),
          Text(
            'Area sibuk',
            style: TextStyle(
              color: Color(0xFF17152B),
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // FLOATING BOTTOM ORDER CONTENT
  // ==========================================

  Widget _buildBottomOrderContent() {
    switch (_orderState) {
      case FlexSendOrderState.dashboard:
        return const SizedBox.shrink();
      case FlexSendOrderState.radarSearching:
        return _buildSearchingFloatingPill();
      case FlexSendOrderState.incoming:
        return _buildIncomingSendOrderModal();
      case FlexSendOrderState.shoppingChecklist:
      case FlexSendOrderState.inputReceiptParking:
        return const SizedBox.shrink();
      case FlexSendOrderState.delivering:
        return _buildDeliveringRouteSheet();
      case FlexSendOrderState.completed:
        return const SizedBox.shrink();
    }
  }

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

  /// Modal Orderan Masuk Titip Belanja (Orderan masuk.png & Orderan masuk (waktu hampir habis).png)
  Widget _buildIncomingSendOrderModal() {
    final bool isWarning = _countdownSeconds <= 10;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF533EC4),
            Color(0xFF7A64E8),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle putih
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 10),

          // Header Badge Status / Alert
          if (!isWarning)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1B2E),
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
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEBEE),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: Text(
                  'Waktu hampir habis! Orderan akan otomatis dialihkan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFFD32F2F),
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),

          // Row 1: Titip Belanja Badge & Countdown
          Row(
            children: [
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shopping_bag_outlined,
                        color: Color(0xFF6B48FC),
                        size: 18,
                      ),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'TITIP BELANJA',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFF6B48FC),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: isWarning ? const Color(0xFFFFEBEE) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: isWarning
                      ? Border.all(color: const Color(0xFFE57373))
                      : null,
                ),
                child: Text(
                  '$_countdownSeconds Detik',
                  style: TextStyle(
                    color: isWarning
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFF17152B),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Row 2: 2 Kartu (Pendapatan Bersih & Estimasi Talangan)
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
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
                        _formatRp(_netEarning),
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
                          color: Color(0xFF777777),
                          fontSize: 9,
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
                    borderRadius: BorderRadius.circular(14),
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
                        _formatRp(_talanganEst),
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
          const SizedBox(height: 10),

          // Row 3: Rincian Rute Belanja & Antar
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
                if (_live?.pickupStops.isNotEmpty == true)
                  for (int i = 0; i < _live!.pickupStops.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _buildRouteItem(
                      _live!.pickupStops[i].storeName.isNotEmpty
                          ? _live!.pickupStops[i].storeName
                          : _live!.pickupStops[i].address,
                      'Klik Maps',
                      isStop: true,
                      buttonKey: Key('btn_maps_stop_${i + 1}'),
                      onTap: () => _openMaps(
                        _live!.pickupStops[i].address.isNotEmpty
                            ? _live!.pickupStops[i].address
                            : _live!.pickupStops[i].storeName,
                      ),
                    ),
                  ]
                else
                  _buildRouteItem(
                    _lokasi1Items.isNotEmpty
                        ? '$_pickupTitle (${_lokasi1Items.length} Item)'
                        : _pickupTitle,
                    'Klik Maps',
                    isStop: true,
                    buttonKey: const Key('btn_maps_stop_1'),
                    onTap: () => _openMaps(_pickupTitle),
                  ),
                const SizedBox(height: 8),
                _buildRouteItem(
                  _destTitle,
                  'Klik Maps',
                  isStop: false,
                  buttonKey: const Key('btn_maps_destination_flex_send'),
                  onTap: () => _openMaps(_destAddressOnly),
                ),
                const SizedBox(height: 10),
                Text(
                  _distanceText,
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

          // Tombol Aksi: SKIP>> & Terima Order Belanja
          Row(
            children: [
              Expanded(
                flex: 1,
                child: InkWell(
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
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: InkWell(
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
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRouteItem(
    String title,
    String buttonLabel, {
    required bool isStop,
    VoidCallback? onTap,
    Key? buttonKey,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: isStop ? const Color(0xFF17152B) : const Color(0xFF555555),
              fontWeight: isStop ? FontWeight.w800 : FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: buttonKey,
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F8F0),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                buttonLabel,
                style: const TextStyle(
                  color: Color(0xFF00A859),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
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

  // ==========================================
  // SHOPPING CHECKLIST SCREEN (iPhone 14 & 15 Pro - 9 s/d 15.png)
  // ==========================================

  Widget _buildShoppingChecklistScreen() {
    final isLocation1 = _currentShoppingLocationIndex == 0;
    final currentItems = isLocation1 ? _lokasi1Items : _lokasi2Items;
    final checkedCount = currentItems.where((i) => i.isChecked).length;
    final totalCount = currentItems.length;
    final progressPercent = (checkedCount / totalCount * 100).toInt();

    return Scaffold(
      backgroundColor: const Color(0xFFF7F6FE),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFC6BCFF),
                Color(0xFFF7F6FE),
              ],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Color(0xFF17152B)),
                    onPressed: () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).pop();
                        return;
                      }
                      setState(() {
                        _orderState = FlexSendOrderState.dashboard;
                      });
                    },
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Pesanan',
                        style: TextStyle(
                          color: Color(0xFF17152B),
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                  ),
                  _buildChatIconBadge(_customerName),
                  const SizedBox(width: 8),
                  _buildCallIconBadge(_customerName),
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ListView(
                children: [
                  const SizedBox(height: 10),
                  // Header Info Pemesan & Lokasi
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE8E5FB)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  color: Color(0xFF17152B), size: 22),
                              SizedBox(width: 8),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'FlexSend',
                                      style: TextStyle(
                                        color: Color(0xFF17152B),
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Titip Belanja Manual',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFF666666),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Pemesan: $_customerName',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF17152B),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.location_on,
                                      color: Color(0xFF6B48FC), size: 13),
                                  const SizedBox(width: 2),
                                  Flexible(
                                    child: Text(
                                      isLocation1
                                          ? 'Lokasi 1: $_pickupTitle'
                                          : 'Lokasi 2: $_pickupTitle',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF555555),
                                        fontWeight: FontWeight.w600,
                                        fontSize: 10,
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

                  // Progress Bar Belanja
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE8E5FB)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Progres Belanja: $checkedCount dari $totalCount Barang',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF6B48FC),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$progressPercent% Selesai',
                              style: const TextStyle(
                                color: Color(0xFF6B48FC),
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: totalCount == 0
                                ? 0.0
                                : checkedCount / totalCount,
                            minHeight: 8,
                            backgroundColor: const Color(0xFF333333),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Color(0xFF6B48FC)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Daftar Item Belanja
                  ...currentItems.map((item) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE8E5FB)),
                      ),
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () {
                              setState(() {
                                item.isChecked = !item.isChecked;
                              });
                            },
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: item.isChecked
                                    ? const Color(0xFF6B48FC)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: item.isChecked
                                      ? const Color(0xFF6B48FC)
                                      : Colors.grey.shade400,
                                  width: 1.5,
                                ),
                              ),
                              child: item.isChecked
                                  ? const Icon(Icons.check,
                                      color: Colors.white, size: 16)
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    color: Color(0xFF17152B),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                if (item.notes != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    item.notes!,
                                    style: const TextStyle(
                                      color: Color(0xFF777777),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 112,
                            child: TextField(
                              controller: item.priceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                _RupiahInputFormatter(),
                              ],
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                color: Color(0xFF17152B),
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                              decoration: InputDecoration(
                                prefixText: 'Rp ',
                                prefixStyle: const TextStyle(
                                  color: Color(0xFF6B48FC),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                                hintText: '0',
                                hintStyle: const TextStyle(
                                  color: Color(0xFF9E9E9E),
                                  fontSize: 12,
                                ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                    color: Color(0xFF6B48FC),
                                    width: 1,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                    color: Color(0xFF6B48FC),
                                    width: 1.8,
                                  ),
                                ),
                              ),
                              onChanged: (val) {
                                final digits = _parseDigits(val);
                                setState(() {
                                  item.priceText =
                                      digits > 0 ? 'Rp $val' : 'Rp 0';
                                  item.isChecked = digits > 0;
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  const SizedBox(height: 10),

                  // Tombol Stok Habis? Konfirmasi di Chat
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => ChatDetailScreen(
                              customerName: _customerName,
                              avatarInitials: _customerInitials,
                              orderId: widget.orderId,
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F0FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF6B48FC)),
                        ),
                        child: const Text(
                          'Stok Habis? Konfirmasi di  Chat',
                          style: TextStyle(
                            color: Color(0xFF6B48FC),
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 80),
                ],
              ),
            ),

            // Floating Navigation Arrow (hanya tampil jika ada >1 lokasi belanja)
            if (_lokasi2Items.isNotEmpty)
              Positioned(
                right: 12,
                top: MediaQuery.of(context).size.height * 0.42,
              child: InkWell(
                onTap: () {
                  setState(() {
                    _currentShoppingLocationIndex =
                        _currentShoppingLocationIndex == 0 ? 1 : 0;
                  });
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5DEFF),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    isLocation1 ? Icons.chevron_right : Icons.chevron_left,
                    color: const Color(0xFF6B48FC),
                    size: 26,
                  ),
                ),
              ),
            ),

            // Tombol Bottom: Selesai Belanja > Masukkan Nota & Parkir
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: InkWell(
                onTap: () {
                  setState(() {
                    _orderState = FlexSendOrderState.inputReceiptParking;
                  });
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Center(
                    child: Text(
                      'Selesai Belanja > Masukkan Nota & Parkir',
                      style: TextStyle(
                        color: Colors.white,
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
      ),
    );
  }

  // ==========================================
  // INPUT NOTA BELANJA & PARKIR (iPhone 14 & 15 Pro - 16.png)
  // ==========================================

  Widget _buildInputReceiptParkingScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F6FE),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFC6BCFF),
                Color(0xFFF7F6FE),
              ],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Color(0xFF17152B)),
                    onPressed: () {
                      setState(() {
                        _orderState = FlexSendOrderState.shoppingChecklist;
                      });
                    },
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Input Nota Belanja & Parkir',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFF17152B),
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                  _buildChatIconBadge(_customerName),
                  const SizedBox(width: 8),
                  _buildCallIconBadge(_customerName),
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ListView(
                children: [
                  const SizedBox(height: 10),
                  // Header Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE8E5FB)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  color: Color(0xFF17152B), size: 22),
                              SizedBox(width: 8),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'FlexSend',
                                      style: TextStyle(
                                        color: Color(0xFF17152B),
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Titip Belanja Manual',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFF666666),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Pemesan: $_customerName',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF17152B),
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Lokasi 1 Card (data asli order)
                  _buildReceiptLocationCard(
                    locationTitle: 'Lokasi 1: $_pickupTitle',
                    itemCountText: '${_lokasi1Items.length} Barang',
                    items: [
                      for (int i = 0; i < _lokasi1Items.length; i++)
                        '${i + 1}. ${_lokasi1Items[i].name}',
                    ],
                    prices: [
                      for (final item in _lokasi1Items) item.priceText,
                    ],
                    parkingController: _parking1Controller,
                  ),
                  if (_lokasi2Items.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _buildReceiptLocationCard(
                      locationTitle: 'Lokasi 2',
                      itemCountText: '${_lokasi2Items.length} Barang',
                      items: [
                        for (int i = 0; i < _lokasi2Items.length; i++)
                          '${i + 1}. ${_lokasi2Items[i].name}',
                      ],
                      prices: [
                        for (final item in _lokasi2Items) item.priceText,
                      ],
                      parkingController: _parking2Controller,
                    ),
                  ],
                  const SizedBox(height: 16),

                  // AI Shopping Summary Button
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('btn_ai_flexsend_summary'),
                      onPressed: _aiSummarizing ? null : _aiSummarizeShopping,
                      icon: _aiSummarizing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome,
                              size: 18, color: Color(0xFF6B48FC)),
                      label: Text(
                        _aiSummarizing
                            ? 'Meringkas Belanja...'
                            : 'Ringkas Belanja dengan AI',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF6B48FC),
                        side: const BorderSide(color: Color(0xFFC6BCFF)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Total Box
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE8E5FB)),
                    ),
                    child: Column(
                      children: [
                        _buildSummaryRow(
                            'Total Belanja', _formatRp(_effectiveShoppingTotal)),
                        const SizedBox(height: 8),
                        _buildSummaryRow(
                            'Total Retribusi Parkir', _formatRp(_totalParking)),
                        const SizedBox(height: 8),
                        _buildSummaryRow(
                            'Ongkir Driver', '+ ${_formatRp(_netEarning)}',
                            isGreen: true),
                        const SizedBox(height: 12),
                        Divider(color: Colors.grey.shade300, height: 1),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'TOTAL',
                                style: TextStyle(
                                  color: Color(0xFFC6BCFF),
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _formatRp(_grandTotal),
                              style: const TextStyle(
                                color: Color(0xFFC6BCFF),
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 90),
                ],
              ),
            ),

            // Tombol Lanjut Antar ke Customer
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: InkWell(
                onTap: _showKonfirmasiBelanjaDialog,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Center(
                    child: Text(
                      'Lanjut Antar ke Customer',
                      style: TextStyle(
                        color: Colors.white,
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
      ),
    );
  }

  Widget _buildReceiptLocationCard({
    required String locationTitle,
    required String itemCountText,
    required List<String> items,
    required List<String> prices,
    required TextEditingController parkingController,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8E5FB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFC6BCFF).withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on,
                          color: Color(0xFF6B48FC), size: 12),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          locationTitle,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF17152B),
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                itemCountText,
                style: const TextStyle(
                  color: Color(0xFF555555),
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Items list with prices
          for (int i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    items[i],
                    style: const TextStyle(
                      color: Color(0xFF17152B),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
                Text(
                  prices[i],
                  style: const TextStyle(
                    color: Color(0xFF17152B),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],

          const SizedBox(height: 4),
          const Text(
            'Biaya Retribusi Parkir Pasar',
            style: TextStyle(
              color: Color(0xFF17152B),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),

          Row(
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: parkingController,
                  keyboardType: TextInputType.text,
                  style: const TextStyle(
                    color: Color(0xFF17152B),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF6B48FC).withValues(alpha: 0.3),
                      style: BorderStyle.solid,
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.camera_alt_outlined,
                          color: Color(0xFF6B48FC), size: 16),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '+ png1234567899',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFF777777),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '#Kosong kan saja jika tidak ada parkir',
            style: TextStyle(
              color: Color(0xFF888888),
              fontSize: 10,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isGreen = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: isGreen ? const Color(0xFF00A859) : const Color(0xFF555555),
              fontWeight: isGreen ? FontWeight.w800 : FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: isGreen ? const Color(0xFF00A859) : const Color(0xFF17152B),
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  // ==========================================
  // MODAL KONFIRMASI BELANJA (iPhone 14 & 15 Pro - 17.png)
  // ==========================================

  void _showKonfirmasiBelanjaDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon Dompet Checklist Ungu
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F0FF),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFC6BCFF),
                      width: 2,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: Color(0xFF6B48FC),
                      size: 32,
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                const Text(
                  'Konfirmasi Belanja',
                  style: TextStyle(
                    color: Color(0xFF17152B),
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 8),

                const Text(
                  'Setelah customer mengkonfirmasi penyelesaian pesanan, akan kembali otomatis ke radar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF666666),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),

                // Card Rincian
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FA),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text('Total',
                                style: TextStyle(
                                    color: Color(0xFF777777), fontSize: 12)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(_formatRp(_grandTotal),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    color: Color(0xFF17152B),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text('Metode Pelunasan',
                                style: TextStyle(
                                    color: Color(0xFF777777), fontSize: 12)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                                (_live?.paymentMethod ?? 'CASH').toUpperCase() ==
                                        'QRIS'
                                    ? 'Non-Tunai (QRIS)'
                                    : 'Tunai / Cash',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    color: Color(0xFF00A859),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text('ID orderan',
                                style: TextStyle(
                                    color: Color(0xFF777777), fontSize: 12)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text('ID : $_orderCodeText',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    color: Color(0xFF17152B),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Tombol Direct ke Maps Pengantaran
                InkWell(
                  onTap: () async {
                    Navigator.of(context).pop();
                    if (widget.orderId != null && DriverApiService().hasSession) {
                      final p1 = _parseDigits(_parking1Controller.text);
                      final p2 = _parseDigits(_parking2Controller.text);
                      final actualTalangan = _effectiveShoppingTotal;
                      try {
                        await DriverApiService().submitFlexSendReceipt(
                          widget.orderId!,
                          talanganActualAmount: actualTalangan,
                          parkingFee: p1 + p2,
                        );
                        await DriverApiService().updateOrderStatus(
                          widget.orderId!,
                          'IN_TRANSIT',
                        );
                      } catch (_) {}
                      if (!mounted) return;
                    }
                    setState(() {
                      _orderState = FlexSendOrderState.delivering;
                    });
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17152B),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Text(
                        'klik untuk langsung diarahkan ke maps\nlokasi pengataran',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Link Periksa Ulang Nota
                InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                  },
                  child: const Text(
                    'Periksa Ulang Nota',
                    style: TextStyle(
                      color: Color(0xFF555555),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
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

  // ==========================================
  // PENGANTARAN KE CUSTOMER DI PETA (iPhone 14 & 15 Pro - 18.png)
  // ==========================================

  Widget _buildDeliveringRouteSheet() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF7A64E8),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),

          // Route breakdown card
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
                if (_live?.pickupStops.isNotEmpty == true)
                  for (int i = 0; i < _live!.pickupStops.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _buildRouteItem(
                      _live!.pickupStops[i].storeName.isNotEmpty
                          ? _live!.pickupStops[i].storeName
                          : _live!.pickupStops[i].address,
                      'Klik Maps',
                      isStop: true,
                      buttonKey: Key('btn_maps_deliver_stop_${i + 1}'),
                      onTap: () => _openMaps(
                        _live!.pickupStops[i].address.isNotEmpty
                            ? _live!.pickupStops[i].address
                            : _live!.pickupStops[i].storeName,
                      ),
                    ),
                  ]
                else
                  _buildRouteItem(
                    _lokasi1Items.isNotEmpty
                        ? '$_pickupTitle (${_lokasi1Items.length} Item)'
                        : _pickupTitle,
                    'Klik Maps',
                    isStop: true,
                    buttonKey: const Key('btn_maps_deliver_stop_1'),
                    onTap: () => _openMaps(_pickupTitle),
                  ),
                const SizedBox(height: 8),
                _buildRouteItem(
                  _destTitle,
                  'Klik Maps',
                  isStop: false,
                  buttonKey: const Key('btn_maps_destination_flex_send'),
                  onTap: () => _openMaps(_destAddressOnly),
                ),
                const SizedBox(height: 10),
                Text(
                  _distanceText,
                  style: const TextStyle(
                    color: Color(0xFF777777),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Tombol SELESAIKAN PENGANTARAN
          InkWell(
            onTap: () async {
              if (widget.orderId != null && DriverApiService().hasSession) {
                try {
                  await DriverApiService()
                      .updateOrderStatus(widget.orderId!, 'DELIVERED');
                } catch (_) {}
                try {
                  await DriverApiService().completeOrder(widget.orderId!);
                } catch (_) {}
                if (!mounted) return;
              }
              setState(() {
                _orderState = FlexSendOrderState.completed;
              });
            },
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
                  'SELESAIKAN PENGANTARAN',
                  style: TextStyle(
                    color: Colors.white,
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

  // ==========================================
  // DIALOG SELESAIKAN ORDERAN (iPhone 14 & 15 Pro - 19.png)
  // ==========================================

  Widget _buildCompletedOrderDialog() {
    return Container(
      color: Colors.black.withValues(alpha: 0.5),
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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

              const Text(
                'Selesaikan Orderan',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF17152B),
                ),
              ),
              const SizedBox(height: 10),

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

              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F6FE),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE8E5FB)),
                ),
                child: Column(
                  children: [
                    _buildDialogRow('ID Transaksi', _orderCodeText),
                    const SizedBox(height: 8),
                    _buildDialogRow('Tanggal & Jam',
                        _live?.createdAt.isNotEmpty == true ? _live!.createdAt : 'Hari ini'),
                    const SizedBox(height: 8),
                    _buildDialogRow('Biaya', _formatRp(_grandTotal), isBold: true),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              InkWell(
                onTap: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop(true);
                    return;
                  }
                  setState(() {
                    _orderState = FlexSendOrderState.dashboard;
                  });
                },
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Center(
                    child: Text(
                      'Selesai',
                      style: TextStyle(
                        fontSize: 15,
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
              color: const Color(0xFF17152B),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // ACTION ICON BADGES (CHAT & CALL)
  // ==========================================

  Widget _buildChatIconBadge(String customerName) {
    return InkWell(
      key: Key('btn_chat_$customerName'),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => ChatDetailScreen(
              customerName: customerName,
              avatarInitials: customerName[0],
              orderId: widget.orderId,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xFFC6BCFF),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.chat_bubble,
          color: Colors.white,
          size: 18,
        ),
      ),
    );
  }

  Widget _buildCallIconBadge(String customerName) {
    return InkWell(
      key: Key('btn_call_$customerName'),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => CallScreen(
              customerName: customerName,
              avatarInitials: customerName.isNotEmpty ? customerName[0] : 'C',
              orderId: widget.orderId,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xFFE8F8F0),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.phone,
          color: Color(0xFF00A859),
          size: 18,
        ),
      ),
    );
  }

  // ==========================================
  // BOTTOM NAVIGATION BAR
  // ==========================================

  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF17152B),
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
                isActive: _currentTabIndex == 0,
              ),
              _buildNavItem(
                index: 1,
                icon: Icons.receipt_long_outlined,
                label: 'Aktivitas',
                isActive: _currentTabIndex == 1,
              ),
              _buildNavItem(
                index: 2,
                icon: Icons.account_balance_wallet_outlined,
                label: 'Dompet',
                isActive: _currentTabIndex == 2,
              ),
              _buildNavItem(
                index: 3,
                icon: Icons.chat_bubble_outline_rounded,
                label: 'chat',
                isActive: _currentTabIndex == 3,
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
    required bool isActive,
  }) {
    return Expanded(
      child: InkWell(
        onTap: () => _onBottomNavTapped(index),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 24,
                color: isActive ? const Color(0xFFC6BCFF) : Colors.white60,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                  color: isActive ? const Color(0xFFC6BCFF) : Colors.white60,
                ),
              ),
            ],
          ),
        ),
      ),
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
