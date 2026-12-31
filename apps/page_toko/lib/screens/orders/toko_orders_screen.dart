import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/toko_state.dart';
import 'store_driver_tracking.dart';
import '../../services/toko_api_service.dart';
import '../../services/webrtc_call_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_image.dart';

class TokoOrdersScreen extends StatefulWidget {
  const TokoOrdersScreen({super.key});

  @override
  State<TokoOrdersScreen> createState() => _TokoOrdersScreenState();
}

class _TokoOrdersScreenState extends State<TokoOrdersScreen> {
  int _selectedTabIndex = 1; // Default to 'Diproses'
  Timer? _pollTimer;
  Timer? _rtdbDebounce;
  bool _isFetchingOrders = false;
  StreamSubscription<DatabaseEvent>? _rtdbSub;

  @override
  void initState() {
    super.initState();
    _initRealtimeOrders();
  }

  void _initRealtimeOrders() {
    if (!TokoApiService().hasSession) return;
    _fetchOrders();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _fetchOrders());
    try {
      _rtdbSub = FirebaseDatabase.instance.ref('live_orders').onValue.listen(
        (_) {
          _rtdbDebounce?.cancel();
          _rtdbDebounce = Timer(const Duration(milliseconds: 1500), () {
            if (mounted) _fetchOrders();
          });
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  Future<void> _fetchOrders() async {
    if (_isFetchingOrders) return;
    final api = TokoApiService();
    final storeId = TokoState.storeId;
    if (!api.hasSession || storeId == null || storeId.isEmpty) return;
    _isFetchingOrders = true;
    try {
      final list = await api.getStoreOrders(storeId);
      if (!mounted) return;
      TokoState.orders.value = list.map((o) => o.toScreenMap()).toList();
    } catch (_) {
    } finally {
      _isFetchingOrders = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _rtdbDebounce?.cancel();
    _rtdbSub?.cancel();
    super.dispose();
  }

  Future<void> _openOrderDetail(Map<String, dynamic> order) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OrderDetailScreen(order: order),
      ),
    );
    if (mounted) await _fetchOrders();
  }

  @override
  Widget build(BuildContext context) {
    // ponytail: unified order list with TokoState listener; upgrade to paginated infinite scroll if volume grows
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ValueListenableBuilder<List<Map<String, dynamic>>>(
          valueListenable: TokoState.orders,
          builder: (context, orders, _) {
            final baruList = orders.where((o) => o['tab'] == 'baru').toList();
            final diprosesList = orders.where((o) => o['tab'] == 'diproses').toList();
            final selesaiList = orders.where((o) => o['tab'] == 'selesai').toList();
            final batalList = orders.where((o) => o['tab'] == 'batal').toList();

            final tabs = [
              'Pesanan Baru (${baruList.length})',
              'Diproses (${diprosesList.length})',
              'Selesai (${selesaiList.length})',
              'Batal (${batalList.length})',
            ];

            List<Map<String, dynamic>> activeList;
            if (_selectedTabIndex == 0) {
              activeList = baruList;
            } else if (_selectedTabIndex == 1) {
              activeList = diprosesList;
            } else if (_selectedTabIndex == 2) {
              activeList = selesaiList;
            } else {
              activeList = batalList;
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: Text(
                    'Pesanan',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                _buildTabBar(tabs),
                const SizedBox(height: 12),
                Expanded(
                  child: activeList.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: const [
                              Icon(Icons.inventory_2_outlined, size: 48, color: AppColors.textMuted),
                              SizedBox(height: 10),
                              Text(
                                'Tidak ada pesanan di kategori ini',
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _fetchOrders,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 6, 20, 100),
                            itemCount: activeList.length,
                            itemBuilder: (context, index) {
                              return _buildOrderItem(order: activeList[index]);
                            },
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTabBar(List<String> tabs) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final isSelected = _selectedTabIndex == index;
          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ChoiceChip(
              label: Text(tabs[index]),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() => _selectedTabIndex = index);
                }
              },
              selectedColor: AppColors.primary,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : AppColors.textPrimary,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13,
              ),
              side: BorderSide(
                color: isSelected ? AppColors.primary : AppColors.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              showCheckmark: false,
            ),
          );
        }),
      ),
    );
  }

  Widget _buildOrderItem({required Map<String, dynamic> order}) {
    final statusColor = (order['statusColor'] as Color?) ?? AppColors.primary;
    final statusBg = (order['statusBg'] as Color?) ?? AppColors.primarySoft;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'ID Pesanan ${order['id']}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    order['status'] as String? ?? 'Pesanan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  order['items'] as String? ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                order['price'] as String? ?? '',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  order['driverStatus'] as String? ?? '',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => _openOrderDetail(order),
                child: const Text(
                  'Rincian >',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          if (canTrackDriver(order)) DriverTrackingButton(order: order),
        ],
      ),
    );
  }
}

class OrderDetailScreen extends StatefulWidget {
  final Map<String, dynamic> order;
  final WebRtcCallService Function({void Function(String status)? onStatusChanged})
      createCallService;

  const OrderDetailScreen({
    super.key,
    required this.order,
    this.createCallService = WebRtcCallService.new,
  });

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  int _selectedMinutes = 35;
  final _pickupPin = TextEditingController();
  bool _verifying = false;
  String? _pinError;
  Timer? _countdownTimer;
  int _remainingSeconds = 271;
  bool _isActionLoading = false;
  final TextEditingController _pickupPinController = TextEditingController();
  String? _pickupPinError;
  bool _isPickupPinVerified = false;

  @override
  void initState() {
    super.initState();
    if (widget.order['tab'] == 'baru') {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_remainingSeconds > 0) {
          setState(() => _remainingSeconds--);
        } else {
          timer.cancel();
        }
      });
    }
  }

  @override
  void dispose() {
    _pickupPin.dispose();
    _countdownTimer?.cancel();
    _pickupPinController.dispose();
    super.dispose();
  }

  void _verifyPickupPin() {
    final input = _pickupPinController.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(input)) {
      setState(() {
        _pickupPinError = 'Masukkan 4 digit angka PIN dari aplikasi kurir';
      });
      return;
    }
    final seed = (widget.order['orderCode'] as String?) ??
        (widget.order['id'] as String?) ??
        '';
    var hash = 0;
    for (final c in seed.codeUnits) {
      hash = ((hash * 31) + c) & 0x7fffffff;
    }
    final derivedPin = ((hash % 9000) + 1000).toString();
    final fallbackPin = (widget.order['pin'] as String? ?? '').trim();
    final isMatch =
        input == derivedPin || (fallbackPin.isNotEmpty && input == fallbackPin);
    if (!isMatch) {
      setState(() {
        _pickupPinError =
            'PIN tidak cocok. Pastikan 4 angka sesuai di aplikasi kurir.';
      });
      return;
    }
    setState(() {
      _pickupPinError = null;
      _isPickupPinVerified = true;
    });
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('PIN kurir terverifikasi! Silakan serahkan pesanan.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _showDriverCallDialog() {
    final liveOrder = _currentOrder;
    final driverName = liveOrder['driverName'] as String? ?? 'Kurir Mitra';
    final apiId = (liveOrder['apiId'] as String? ?? '').trim();
    final targetDriverId = (liveOrder['driverId'] as String? ?? '').trim();
    final targetDriverUserId = (liveOrder['driverUserId'] as String? ?? '').trim();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DriverCallOverlay(
        orderId: apiId,
        driverName: '$driverName (Driver)',
        targetDriverId: targetDriverId,
        targetDriverUserId: targetDriverUserId,
        createCallService: widget.createCallService,
        onHangup: () {
          if (Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        },
      ),
    );
  }

  Map<String, dynamic> get _currentOrder {
    final apiId = (widget.order['apiId'] as String? ?? '').trim();
    final displayId = (widget.order['id'] as String? ?? '').trim();
    for (final o in TokoState.orders.value) {
      if (apiId.isNotEmpty && (o['apiId'] as String? ?? '').trim() == apiId) {
        return o;
      }
      if (displayId.isNotEmpty && (o['id'] as String? ?? '').trim() == displayId) {
        return o;
      }
    }
    return widget.order;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Detail Pesanan',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: ValueListenableBuilder<List<Map<String, dynamic>>>(
        valueListenable: TokoState.orders,
        builder: (context, _, _) {
          final liveOrder = _currentOrder;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTimerBanner(),
                const SizedBox(height: 18),
                _buildCustomerCard(),
                const SizedBox(height: 16),
                _buildBadgesRow(),
                if ((liveOrder['buyerNote'] as String?)?.isNotEmpty ?? false) ...[
                  const SizedBox(height: 14),
                  _buildBuyerNote(),
                ],
                const SizedBox(height: 22),
                _buildMenuItemsSection(),
                if (liveOrder['tab'] == 'baru') ...[
                  const SizedBox(height: 22),
                  _buildCookingTimeEstimation(),
                ],
                if (liveOrder['driverName'] != null) ...[
                  const SizedBox(height: 24),
                  _buildCourierCallCard(liveOrder),
                ],
                const SizedBox(height: 20),
                if (canTrackDriver(liveOrder)) ...[
                  DriverTrackingButton(order: liveOrder),
                  const SizedBox(height: 16),
                ],
                _buildActionButtons(liveOrder),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTimerBanner() {
    final liveOrder = _currentOrder;
    final tab = liveOrder['tab'] as String? ?? 'diproses';
    final status = liveOrder['status'] as String? ?? 'Diproses';
    final rawStatus = (liveOrder['rawStatus'] as String? ?? '').toUpperCase();
    final hasDriver = (liveOrder['driverName'] as String? ?? '').trim().isNotEmpty;
    final isSearchingCourier =
        tab == 'diproses' && rawStatus == 'SEARCHING_DRIVER' && !hasDriver;
    final statusBg = (liveOrder['statusBg'] as Color?) ?? AppColors.primarySoft;
    final statusColor = (liveOrder['statusColor'] as Color?) ?? AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF9FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    tab == 'baru' ? Icons.timer_outlined : Icons.info_outline_rounded,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    tab == 'baru'
                        ? 'Batas Konfirmasi'
                        : (isSearchingCourier
                            ? 'Mencari Kurir'
                            : (tab == 'diproses' ? 'Status Masak' : 'Status Akhir')),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tab == 'baru'
                          ? 'Pesanan Masuk'
                          : (isSearchingCourier
                              ? 'Pesanan Siap — Sedang Mencari Kurir Terdekat'
                              : (tab == 'diproses' ? 'Pesanan Diproses' : status)),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      liveOrder['driverStatus'] as String? ?? 'Status terkini pesanan',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (tab == 'baru')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.alarm_rounded, size: 16, color: AppColors.textPrimary),
                      const SizedBox(width: 6),
                      Text(
                        '${(_remainingSeconds ~/ 60).toString().padLeft(2, '0')}:${(_remainingSeconds % 60).toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (tab == 'diproses' &&
              (liveOrder['apiId'] as String? ?? '').trim().isEmpty) ...[
            const SizedBox(height: 12),
            if (_isPickupPinVerified)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.success.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified_rounded, color: AppColors.success, size: 22),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PIN Kurir Terverifikasi',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.success,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Pesanan siap diserahkan ke kurir.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.primaryLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Verifikasi PIN Ambil Kurir',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Minta kurir menyebutkan 4 angka PIN dari aplikasinya sebelum pesanan diserahkan.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('input_pickup_pin'),
                            controller: _pickupPinController,
                            keyboardType: TextInputType.number,
                            maxLength: 4,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 6,
                              color: AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: '• • • •',
                              hintStyle: const TextStyle(
                                color: AppColors.textMuted,
                                letterSpacing: 6,
                              ),
                              counterText: '',
                              errorText: _pickupPinError,
                              errorMaxLines: 2,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              filled: true,
                              fillColor: AppColors.background,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: AppColors.borderLight),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: AppColors.borderLight),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                              ),
                            ),
                            onChanged: (_) {
                              if (_pickupPinError != null) {
                                setState(() => _pickupPinError = null);
                              }
                            },
                            onSubmitted: (_) => _verifyPickupPin(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 44,
                          child: ElevatedButton(
                            key: const Key('btn_verify_pickup_pin'),
                            onPressed: _verifyPickupPin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text(
                              'Verifikasi',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomerCard() {
    final customerName = widget.order['customerName'] as String? ?? 'Pelanggan';
    final parts = customerName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.length > 1
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : (parts.isNotEmpty ? parts[0][0].toUpperCase() : 'P');

    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(
            color: AppColors.primarySoft,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            initials,
            style: const TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                customerName,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Pelanggan Mitra Toko',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            widget.order['id'] as String? ?? '#FD-0000',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBadgesRow() {
    final payment = widget.order['payment'] as String? ?? 'Tunai / COD';
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.payments_outlined, color: AppColors.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('PEMBAYARAN', style: TextStyle(fontSize: 9, color: AppColors.textSecondary, fontWeight: FontWeight.bold)),
                      Text(payment, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: const [
                Icon(Icons.delivery_dining_rounded, color: AppColors.primary, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PENGIRIMAN', style: TextStyle(fontSize: 9, color: AppColors.textSecondary, fontWeight: FontWeight.bold)),
                      Text('Kurir Mitra', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBuyerNote() {
    final note = (widget.order['buyerNote'] as String? ?? '').trim();
    if (note.isEmpty) return const SizedBox.shrink();
    final itemDetails = widget.order['itemDetails'] as List<dynamic>?;
    if (itemDetails != null && itemDetails.length == 1) {
      final tags = (itemDetails.first as Map<String, dynamic>)['tags'] as List<dynamic>?;
      if (tags != null && tags.length == 1 && tags.first.toString().trim() == note) {
        return const SizedBox.shrink();
      }
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.chat_bubble_outline_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Catatan Pembeli:',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  '"$note"',
                  style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItemsSection() {
    final itemDetails = widget.order['itemDetails'] as List<dynamic>?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Rincian Menu (${itemDetails != null ? itemDetails.length : 1} Menu)',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              widget.order['price'] as String? ?? '',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primary),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (itemDetails != null && itemDetails.isNotEmpty)
          ...itemDetails.map((it) {
            final m = it as Map<String, dynamic>;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _menuRow(
                name: m['name'] as String? ?? '',
                price: m['price'] as String? ?? '',
                basePrice: m['basePrice'] as String? ?? '',
                tags: (m['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
                imageAsset: m['image'] as String?,
              ),
            );
          })
        else
          _menuRow(
            name: widget.order['items'] as String? ?? '',
            price: widget.order['price'] as String? ?? '',
            basePrice: widget.order['price'] as String? ?? '',
            tags: const ['Menu Pesanan'],
            imageAsset: 'assets/images/food_nasgor.png',
          ),
      ],
    );
  }

  Widget _menuRow({
    required String name,
    required String price,
    required String basePrice,
    required List<String> tags,
    String? imageAsset,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: imageAsset != null
              ? AppImage(
                  assetPath: imageAsset,
                  width: 56,
                  height: 56,
                  borderRadius: BorderRadius.circular(12),
                  fit: BoxFit.cover,
                )
              : const Icon(Icons.fastfood_rounded, color: AppColors.primary, size: 28),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                basePrice,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: tags.map((t) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(t, style: const TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                )).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          price,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
        ),
      ],
    );
  }

  Widget _buildCookingTimeEstimation() {
    final times = [15, 25, 35, 45];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: const [
            Expanded(
              child: Text(
                'Estimasi Waktu Memasak',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
            ),
            SizedBox(width: 8),
            Text(
              'Wajib Dipilih',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Waktu ini dijadikan acuan kedatangan kurir penjemput makanan.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          children: times.map((t) {
            final isSelected = _selectedMinutes == t;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _selectedMinutes = t),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary : AppColors.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '$t',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Menit',
                        style: TextStyle(
                          fontSize: 11,
                          color: isSelected ? Colors.white.withValues(alpha: 0.9) : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildCourierCallCard(Map<String, dynamic> orderData) {
    final driverName = orderData['driverName'] as String? ?? 'Kurir Mitra';
    final rawPlat = (orderData['driverPlat'] as String? ?? '').trim();
    final driverPlat = rawPlat.isNotEmpty ? rawPlat : 'Kurir Mitra RideOn';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.borderLight),
            ),
            child: const Icon(Icons.delivery_dining_rounded, color: AppColors.primary, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kurir: $driverName',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                ),
                Text(
                  driverPlat,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: _showDriverCallDialog,
            icon: const Icon(Icons.phone_in_talk_rounded, size: 16),
            label: const Text('Telepon'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _verifyPickup(String id) async {
    if (_verifying) return;
    final pin = _pickupPin.text.trim();
    if (pin.length != 4) {
      setState(() => _pinError = 'Masukkan 4 angka PIN dari driver.');
      return;
    }
    setState(() {
      _verifying = true;
      _pinError = null;
    });
    try {
      await TokoApiService().updateOrderStatus(id, 'IN_TRANSIT', pickupPin: pin);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN benar. Serahkan pesanan kepada driver.')),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _pinError = error is TokoApiException
            ? error.message
            : 'Verifikasi gagal. Periksa koneksi dan coba lagi.';
      });
    }
  }

  Future<void> _refreshStoreOrdersList() async {
    final api = TokoApiService();
    final storeId = TokoState.storeId;
    if (!api.hasSession || storeId == null || storeId.isEmpty) return;
    try {
      final list = await api.getStoreOrders(storeId);
      if (mounted) {
        TokoState.orders.value = list.map((o) => o.toScreenMap()).toList();
      }
    } catch (_) {}
  }

  Future<void> _handleRebroadcastCourier(String orderId, String? apiId) async {
    if (_isActionLoading) return;
    final messenger = ScaffoldMessenger.of(context);
    final api = TokoApiService();
    setState(() => _isActionLoading = true);
    try {
      if (api.hasSession && apiId != null && apiId.isNotEmpty) {
        final res = await api.rebroadcastOrder(apiId);
        await _refreshStoreOrdersList();
        if (!mounted) return;
        final count = (res['eligible_drivers_count'] ?? res['eligible_drivers'] ?? 0) as num;
        final countInt = count.toInt();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              countInt > 0
                  ? 'Pencarian kurir diulang untuk $orderId ($countInt driver online diberitahu).'
                  : 'Pencarian kurir diulang untuk $orderId. Belum ada driver online yang cocok saat ini.',
            ),
            backgroundColor: countInt > 0 ? AppColors.primary : const Color(0xFFD97706),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text('Mencari ulang kurir terdekat untuk $orderId...')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal mencari ulang kurir: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Future<void> _handleCancelSearchingOrder(String orderId, String? apiId) async {
    if (_isActionLoading) return;
    final reasonController = TextEditingController(
      text: 'Belum ada kurir yang mengambil pesanan terlalu lama',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan Pesanan?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pesanan $orderId akan dibatalkan. Jika pelanggan membayar via QRIS, dana otomatis dikembalikan ke saldo pelanggan.',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Alasan pembatalan',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Tutup'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim().isNotEmpty
        ? reasonController.text.trim()
        : 'Pesanan dibatalkan oleh toko karena belum ada kurir';
    reasonController.dispose();
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final api = TokoApiService();
    setState(() => _isActionLoading = true);
    try {
      bool refunded = false;
      if (api.hasSession && apiId != null && apiId.isNotEmpty) {
        final res = await api.cancelOrder(apiId, reason: reason);
        refunded = res['refunded'] == true;
        await _refreshStoreOrdersList();
      } else {
        TokoState.rejectOrder(orderId);
      }
      if (!mounted) return;
      nav.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            refunded
                ? 'Pesanan $orderId dibatalkan & dana QRIS dikembalikan ke pelanggan.'
                : 'Pesanan $orderId telah dibatalkan.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal membatalkan pesanan: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Widget _buildActionButtons(Map<String, dynamic> current) {
    final liveOrder = current;
    final tab = liveOrder['tab'] as String? ?? 'diproses';
    final orderId = liveOrder['id'] as String? ?? '';
    final apiId = liveOrder['apiId'] as String?;
    final rawStatus = (liveOrder['rawStatus'] as String? ?? '').toUpperCase();
    final hasDriver = (liveOrder['driverName'] as String? ?? '').trim().isNotEmpty;

    if (tab == 'baru') {
      return Row(
        children: [
          Expanded(
            flex: 1,
            child: OutlinedButton(
              onPressed: () async {
                final api = TokoApiService();
                if (api.hasSession && apiId != null && apiId.isNotEmpty) {
                  try {
                    await api.rejectOrder(apiId);
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Gagal menolak pesanan: $e'), backgroundColor: AppColors.danger),
                    );
                    return;
                  }
                }
                TokoState.rejectOrder(orderId);
                if (!mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Pesanan $orderId telah ditolak')),
                );
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: Color(0xFFFECDD3)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Tolak Pesanan'),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: () async {
                final api = TokoApiService();
                if (api.hasSession && apiId != null && apiId.isNotEmpty) {
                  try {
                    await api.confirmOrder(apiId);
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Gagal menerima pesanan: $e'), backgroundColor: AppColors.danger),
                    );
                    return;
                  }
                }
                TokoState.acceptOrder(orderId, _selectedMinutes);
                if (!mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Pesanan $orderId diterima! Estimasi: $_selectedMinutes menit')),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text(
                'Terima & Mulai Masak',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      );
    }

    if (tab == 'diproses' && rawStatus == 'SEARCHING_DRIVER' && !hasDriver) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            key: const Key('btn_rebroadcast_courier'),
            onPressed: _isActionLoading
                ? null
                : () => _handleRebroadcastCourier(orderId, apiId),
            icon: _isActionLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
            label: const Text(
              'Cari Ulang Kurir',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('btn_cancel_searching_order'),
            onPressed: _isActionLoading
                ? null
                : () => _handleCancelSearchingOrder(orderId, apiId),
            icon: const Icon(Icons.cancel_outlined, size: 20),
            label: const Text(
              'Batalkan Pesanan',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: const BorderSide(color: Color(0xFFFECDD3)),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      );
    }

    if (tab == 'diproses' &&
        apiId != null &&
        apiId.isNotEmpty &&
        (rawStatus == 'DRIVER_ASSIGNED' || rawStatus == 'DRIVER_AT_PICKUP')) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _pickupPin,
            enabled: !_verifying,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 4,
            decoration: InputDecoration(
              labelText: 'PIN pengambilan dari driver',
              hintText: 'Masukkan 4 angka',
              errorText: _pinError,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _verifyPickup(apiId),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: _verifying ? null : () => _verifyPickup(apiId),
            child: Text(_verifying ? 'Memverifikasi…' : 'Verifikasi PIN'),
          ),
        ],
      );
    }

    if (tab == 'diproses' &&
        apiId != null &&
        apiId.isNotEmpty &&
        (rawStatus == 'IN_TRANSIT' || rawStatus == 'DELIVERED')) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.successLight,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: const Text(
          'Pesanan sudah diserahkan kepada driver.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.success,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    if (tab == 'diproses') {
      final isLiveOrder =
          TokoApiService().hasSession && apiId != null && apiId.isNotEmpty;
      return SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            final nav = Navigator.of(context);
            if (isLiveOrder) {
              try {
                await TokoApiService()
                    .updateOrderStatus(apiId, 'SEARCHING_DRIVER');
              } catch (e) {
                if (context.mounted) {
                  messenger.showSnackBar(
                      SnackBar(content: Text('Gagal update status: $e')));
                }
                return;
              }
            } else {
              TokoState.completeOrder(orderId);
            }
            nav.pop();
            messenger.showSnackBar(
              SnackBar(
                  content: Text('Pesanan $orderId selesai diserahkan ke kurir')),
            );
          },
          icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
          label: const Text('Tandai Pesanan Selesai', style: TextStyle(fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      );
    }

    final cancelReason = (liveOrder['cancelReason'] as String? ?? '').trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        color: tab == 'selesai' ? AppColors.successLight : const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Text(
        tab == 'selesai'
            ? 'Pesanan Telah Selesai'
            : (cancelReason.isNotEmpty
                ? 'Pesanan Dibatalkan: $cancelReason'
                : 'Pesanan Telah Dibatalkan'),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: tab == 'selesai' ? AppColors.success : AppColors.danger,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _DriverCallOverlay extends StatefulWidget {
  final String orderId;
  final String driverName;
  final String targetDriverId;
  final String targetDriverUserId;
  final WebRtcCallService Function({void Function(String status)? onStatusChanged})
      createCallService;
  final VoidCallback onHangup;

  const _DriverCallOverlay({
    required this.orderId,
    required this.driverName,
    this.targetDriverId = '',
    this.targetDriverUserId = '',
    this.createCallService = WebRtcCallService.new,
    required this.onHangup,
  });

  @override
  State<_DriverCallOverlay> createState() => _DriverCallOverlayState();
}

enum _TokoCallPhase {
  connecting,
  ringing,
  audioConnecting,
  connected,
  ended,
  error,
}

class _DriverCallOverlayState extends State<_DriverCallOverlay> {
  bool _isSpeakerOn = false;
  bool _isMuted = false;
  _TokoCallPhase _phase = _TokoCallPhase.connecting;
  String _statusLabel = 'Menghubungi...';
  int _durationSeconds = 0;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;
  WebRtcCallService? _webrtcService;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _initCall();
  }

  void _initCall() {
    final oid = widget.orderId.trim();
    if (oid.isEmpty) {
      _phase = _TokoCallPhase.error;
      _statusLabel = 'Panggilan hanya tersedia untuk pesanan aktif';
      return;
    }

    _webrtcService = widget.createCallService(
      onStatusChanged: (status) {
        if (!mounted || _closed) return;
        final upper = status.toUpperCase();
        switch (upper) {
          case 'CALLING':
            setState(() {
              _phase = _TokoCallPhase.connecting;
              _statusLabel = 'Menghubungi...';
            });
            break;
          case 'RINGING':
            setState(() {
              _phase = _TokoCallPhase.ringing;
              _statusLabel = 'Berdering...';
            });
            _startRingTimeout();
            break;
          case 'CONNECTING':
            _ringTimeoutTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.audioConnecting;
              _statusLabel = 'Menyambungkan audio...';
            });
            break;
          case 'CONNECTED':
          case 'RTCPEERCONNECTIONSTATECONNECTED':
            _ringTimeoutTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.connected;
            });
            _startDurationTimer();
            break;
          case 'REJECTED':
            _handleTerminalStatus('Panggilan ditolak oleh driver');
            break;
          case 'ENDED':
            _handleTerminalStatus('Panggilan berakhir');
            break;
          case 'MIC_PERMISSION_DENIED':
            _ringTimeoutTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.error;
              _statusLabel = 'Izin mikrofon ditolak';
            });
            break;
          case 'LOCAL_ONLY':
            _ringTimeoutTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.error;
              _statusLabel = 'Layanan panggilan belum aktif';
            });
            break;
          case 'FAILED':
          case 'DISCONNECTED':
            _ringTimeoutTimer?.cancel();
            _durationTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.error;
              _statusLabel = 'Koneksi audio terputus';
            });
            break;
          case 'UNAVAILABLE':
            _ringTimeoutTimer?.cancel();
            setState(() {
              _phase = _TokoCallPhase.error;
              _statusLabel = 'Gagal menyambungkan panggilan';
            });
            break;
        }
      },
    );

    unawaited(
      _webrtcService!.startCall(
        orderId: oid,
        callerRole: 'STORE',
        callerName: TokoState.storeName.value.trim().isNotEmpty
            ? TokoState.storeName.value.trim()
            : 'Mitra Toko RideOn',
        targetDriverId: widget.targetDriverId,
        targetUserId: widget.targetDriverUserId,
      ),
    );
  }

  void _startRingTimeout() {
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
      if (!mounted || _closed) return;
      if (_phase == _TokoCallPhase.ringing || _phase == _TokoCallPhase.connecting) {
        _handleTerminalStatus('Driver tidak menjawab');
      }
    });
  }

  void _startDurationTimer() {
    if (_durationTimer != null) return;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _closed) return;
      setState(() {
        _durationSeconds++;
      });
    });
  }

  void _handleTerminalStatus(String message) {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    if (!mounted || _closed) return;
    setState(() {
      _phase = _TokoCallPhase.ended;
      _statusLabel = message;
    });
    unawaited(_webrtcService?.endCall());
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted && !_closed) {
        _closed = true;
        widget.onHangup();
      }
    });
  }

  void _hangupNow() {
    if (_closed) return;
    _closed = true;
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    unawaited(_webrtcService?.endCall());
    widget.onHangup();
  }

  @override
  void dispose() {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    if (!_closed) {
      _closed = true;
      unawaited(_webrtcService?.endCall());
    }
    super.dispose();
  }

  String _formatDuration(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final String primaryStatus = _phase == _TokoCallPhase.connected
        ? 'Terhubung ${_formatDuration(_durationSeconds)}'
        : _statusLabel;
    final Color statusColor = _phase == _TokoCallPhase.connected
        ? const Color(0xFF4ADE80)
        : (_phase == _TokoCallPhase.error || _phase == _TokoCallPhase.ended)
            ? const Color(0xFFFCA5A5)
            : AppColors.primaryLight;

    final List<String> audioFlags = [
      if (_isSpeakerOn) 'Speaker aktif',
      if (_isMuted) 'Mikrofon dibisukan',
    ];

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
        decoration: BoxDecoration(
          color: AppColors.dark.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 30,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.driverName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              primaryStatus,
              key: const Key('txt_toko_call_status'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: statusColor,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (audioFlags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                audioFlags.join(' • '),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 11,
                ),
              ),
            ],
            const SizedBox(height: 28),
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primarySoft,
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: const Icon(Icons.delivery_dining_rounded, size: 48, color: AppColors.primary),
            ),
            const SizedBox(height: 36),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _callActionButton(
                  key: const Key('btn_toko_call_speaker'),
                  icon: _isSpeakerOn ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                  color: _isSpeakerOn ? AppColors.primary : Colors.white.withValues(alpha: 0.2),
                  iconColor: Colors.white,
                  onTap: () {
                    final next = !_isSpeakerOn;
                    setState(() => _isSpeakerOn = next);
                    unawaited(_webrtcService?.toggleSpeaker(next));
                  },
                ),
                _callActionButton(
                  key: const Key('btn_toko_call_mute'),
                  icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: _isMuted ? AppColors.danger : Colors.white.withValues(alpha: 0.2),
                  iconColor: Colors.white,
                  onTap: () {
                    final next = !_isMuted;
                    setState(() => _isMuted = next);
                    unawaited(_webrtcService?.toggleMute(next));
                  },
                ),
                _callActionButton(
                  key: const Key('btn_toko_call_hangup'),
                  icon: Icons.call_end_rounded,
                  color: AppColors.danger,
                  iconColor: Colors.white,
                  onTap: _hangupNow,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _callActionButton({
    Key? key,
    required IconData icon,
    required Color color,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: iconColor, size: 28),
      ),
    );
  }
}
