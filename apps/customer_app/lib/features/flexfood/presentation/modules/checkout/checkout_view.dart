import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../header/flexfood_header.dart';
import 'checkout_address_sheet.dart';
import 'checkout_payment_method_card.dart';
import 'checkout_summary_cards.dart';

class CheckoutView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onAddMoreItems;
  final VoidCallback onPlaceOrder;
  final String restaurantName;
  final String foodTitle;
  final String deliveryLabel;
  final String deliveryAddress;
  final String deliveryNotes;
  final Function(String label, String address, String notes)? onChangeAddress;
  final Function(double lat, double lng)? onAddressCoordinatesChanged;
  final int cartQuantity;
  final int subtotalPrice;
  final int spicyLevel;
  final bool extraEgg;
  final String kitchenNotes;
  final String customizationSummary;
  final int deliveryFee;
  final int serviceFee;
  final int discountAmount;
  final String promoCode;
  final String? promoFeedbackMessage;
  final bool isEstimatingPromo;
  final double distanceKm;
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;
  final ValueChanged<String>? onApplyPromo;
  final VoidCallback? onRemovePromo;
  final int totalPrice;
  final String? storeId;
  final String? menuId;
  final ValueChanged<String>? onOrderCreated;

  const CheckoutView({
    super.key,
    required this.onBack,
    required this.onAddMoreItems,
    required this.onPlaceOrder,
    this.restaurantName = 'Banku City Resto & Cafe',
    this.foodTitle = 'Nasi Goreng Spesial',
    this.deliveryLabel = 'Rumah',
    this.deliveryAddress = 'Alamat pengantaran belum diatur',
    this.deliveryNotes = '-',
    this.onChangeAddress,
    this.onAddressCoordinatesChanged,
    required this.cartQuantity,
    required this.subtotalPrice,
    required this.spicyLevel,
    required this.extraEgg,
    required this.kitchenNotes,
    this.customizationSummary = '',
    required this.deliveryFee,
    required this.serviceFee,
    this.discountAmount = 0,
    this.promoCode = '',
    this.promoFeedbackMessage,
    this.isEstimatingPromo = false,
    this.distanceKm = 0,
    this.pickupLat = 0,
    this.pickupLng = 0,
    this.dropoffLat = 0,
    this.dropoffLng = 0,
    this.onApplyPromo,
    this.onRemovePromo,
    required this.totalPrice,
    this.storeId,
    this.menuId,
    this.onOrderCreated,
  });

  @override
  State<CheckoutView> createState() => _CheckoutViewState();
}

class _CheckoutViewState extends State<CheckoutView> {
  String _selectedPaymentMethod = 'tunai';
  bool _isQrScannedAndPaid = false;
  Timer? _qrVerificationTimer;
  Timer? _qrisPollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbOrderSub;
  String? _createdOrderId;
  QrisPaymentResult? _qrisPayment;
  bool _isPreparingQris = false;
  bool _isCheckingQris = false;
  bool _isSubmittingOrder = false;
  String? _paymentError;

  @override
  void dispose() {
    _qrVerificationTimer?.cancel();
    _qrisPollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    super.dispose();
  }

  void _abandonPendingQrisOrder() {
    final abandonedId = _createdOrderId;
    _createdOrderId = null;
    _qrisPayment = null;
    if (abandonedId != null &&
        abandonedId.isNotEmpty &&
        !_isQrScannedAndPaid &&
        !CustomerApiService.enableLocalFallback &&
        CustomerApiService().hasSession) {
      unawaited(
        CustomerApiService()
            .cancelOrder(
              abandonedId,
              reason: 'Pelanggan mengubah metode pembayaran / total pesanan',
            )
            .catchError((_) {}),
      );
    }
  }

  @override
  void didUpdateWidget(covariant CheckoutView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final totalChanged = widget.totalPrice != oldWidget.totalPrice ||
        widget.promoCode != oldWidget.promoCode;
    if (totalChanged &&
        _selectedPaymentMethod == 'qris' &&
        !_isQrScannedAndPaid &&
        !CustomerApiService.enableLocalFallback &&
        _createdOrderId != null) {
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      _abandonPendingQrisOrder();
      if (CustomerApiService().hasSession) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _selectedPaymentMethod == 'qris') {
            _prepareLiveQrisOrder();
          }
        });
      }
    }
  }

  void _onSelectMethod(String method) {
    if (method == 'tunai') {
      if (_isQrScannedAndPaid) return;
      _qrVerificationTimer?.cancel();
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      setState(() {
        _selectedPaymentMethod = 'tunai';
        _paymentError = null;
      });
    } else if (method == 'qris') {
      _qrVerificationTimer?.cancel();
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      setState(() {
        _selectedPaymentMethod = 'qris';
        _isQrScannedAndPaid = false;
        _paymentError = null;
      });

      if (CustomerApiService().hasSession &&
          !CustomerApiService.enableLocalFallback) {
        _prepareLiveQrisOrder();
      } else {
        _qrVerificationTimer = Timer(const Duration(seconds: 5), () {
          if (mounted && _selectedPaymentMethod == 'qris') {
            setState(() {
              _isQrScannedAndPaid = true;
            });
          }
        });
      }
    }
  }

  Future<CustomerOrder> _createFoodOrder(String paymentMethod) async {
    final api = CustomerApiService();
    var targetStoreId = widget.storeId ?? '';
    if (targetStoreId.isEmpty) {
      final stores = await api.getStores();
      if (stores.isNotEmpty) {
        targetStoreId = stores.first.id;
      }
    }
    final unitPrice = widget.cartQuantity > 0
        ? (widget.subtotalPrice / widget.cartQuantity).round()
        : widget.subtotalPrice;
    final notesParts = <String>[
      if (widget.spicyLevel > 0) 'Level pedas ${widget.spicyLevel}',
      if (widget.extraEgg) 'Tambah telur',
      if (widget.kitchenNotes.trim().isNotEmpty) widget.kitchenNotes.trim(),
    ];
    final order = await api.createOrder(
      serviceType: 'FLEX_FOOD',
      vehicleType: 'MOTOR',
      paymentMethod: paymentMethod,
      storeId: targetStoreId.isNotEmpty ? targetStoreId : null,
      pickupAddress: widget.restaurantName,
      dropoffAddress: widget.deliveryAddress,
      itemsSubtotal: widget.subtotalPrice,
      notes: notesParts.join(' • '),
      items: [
        CustomerOrderItem(
          menuId: widget.menuId ?? '',
          itemName: widget.foodTitle,
          unitPrice: unitPrice,
          qty: widget.cartQuantity > 0 ? widget.cartQuantity : 1,
          notes: widget.kitchenNotes,
        ),
      ],
    );
    _createdOrderId = order.id;
    widget.onOrderCreated?.call(order.id);
    return order;
  }

  Future<void> _prepareLiveQrisOrder() async {
    setState(() {
      _isPreparingQris = true;
      _paymentError = null;
    });
    try {
      final api = CustomerApiService();
      late final CustomerOrder order;
      if (_createdOrderId != null && _createdOrderId!.isNotEmpty) {
        order = await api.getOrder(_createdOrderId!);
      } else {
        order = await _createFoodOrder('QRIS');
      }
      final base = order.totalCustomerPay > 0
          ? order.totalCustomerPay
          : widget.totalPrice;
      final qris = order.qris ??
          await api.generateOrderQris(
            orderId: order.id,
            baseAmount: base,
          );
      if (!mounted) return;
      setState(() {
        _qrisPayment = qris;
        _isQrScannedAndPaid = qris.isPaid;
        _isPreparingQris = false;
      });
      _subscribeOrderPayment(order.id);
      _qrisPollTimer?.cancel();
      _qrisPollTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _checkQrisStatus(silent: true),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPreparingQris = false;
        _paymentError = e.toString().replaceFirst('CustomerApiException', '');
      });
    }
  }

  void _subscribeOrderPayment(String orderId) {
    if (Firebase.apps.isEmpty || orderId.isEmpty) return;
    _rtdbOrderSub?.cancel();
    _rtdbOrderSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map) {
        final payStatus = (raw['payment_status'] ?? '').toString().toUpperCase();
        if ((payStatus == 'PAID' || payStatus == 'SETTLEMENT') && mounted) {
          _qrisPollTimer?.cancel();
          setState(() {
            _paymentError =
                'Silakan masuk ke akun terlebih dahulu untuk membuat QRIS pembayaran.';
          });
        }
      }
    }, onError: (_) {});
  }

  Future<void> _checkQrisStatus({bool silent = false}) async {
    final refId = _qrisPayment?.referenceId ?? '';
    if (refId.isEmpty) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Menyiapkan QRIS pembayaran...'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    if (!silent && mounted) {
      setState(() => _isCheckingQris = true);
    }
    try {
      final updated = await CustomerApiService().getQrisStatus(refId);
      if (!mounted) return;
      setState(() {
        _qrisPayment = updated;
        _isCheckingQris = false;
        if (updated.isPaid) {
          _isQrScannedAndPaid = true;
          _qrisPollTimer?.cancel();
        }
      });
      if (!silent && !updated.isPaid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Status QRIS (${updated.referenceId}): ${updated.status}. Transfer tepat Rp ${updated.payableAmount}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCheckingQris = false);
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memeriksa QRIS: $e')),
        );
      }
    }
  }

  Future<void> _handlePlaceOrderPressed() async {
    if (_isSubmittingOrder) return;
    if (CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback &&
        _selectedPaymentMethod == 'tunai' &&
        (_createdOrderId == null || _createdOrderId!.isEmpty)) {
      setState(() => _isSubmittingOrder = true);
      try {
        await _createFoodOrder('CASH');
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal membuat pesanan: $e')),
          );
          setState(() => _isSubmittingOrder = false);
        }
        return;
      }
      if (mounted) {
        setState(() => _isSubmittingOrder = false);
      }
    }
    widget.onPlaceOrder();
  }

  void _subscribeOrderPayment(String orderId) {
    if (Firebase.apps.isEmpty || orderId.isEmpty) return;
    _rtdbOrderSub?.cancel();
    _rtdbOrderSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map) {
        final payStatus = (raw['payment_status'] ?? '').toString().toUpperCase();
        if ((payStatus == 'PAID' || payStatus == 'SETTLEMENT') && mounted) {
          _qrisPollTimer?.cancel();
          setState(() => _isQrScannedAndPaid = true);
        }
      }
    }, onError: (_) {});
  }

  Future<void> _checkQrisStatus({bool silent = false}) async {
    final refId = _qrisPayment?.referenceId ?? '';
    if (refId.isEmpty) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Menyiapkan QRIS pembayaran...'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    if (!silent && mounted) {
      setState(() => _isCheckingQris = true);
    }
    try {
      final updated = await CustomerApiService().getQrisStatus(refId);
      if (!mounted) return;
      setState(() {
        _qrisPayment = updated;
        _isCheckingQris = false;
        if (updated.isPaid) {
          _isQrScannedAndPaid = true;
          _qrisPollTimer?.cancel();
        }
      });
      if (!silent && !updated.isPaid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Status QRIS (${updated.referenceId}): ${updated.status}. Transfer tepat Rp ${updated.payableAmount}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCheckingQris = false);
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memeriksa QRIS: $e')),
        );
      }
    }
  }

  Future<void> _handlePlaceOrderPressed() async {
    if (_isSubmittingOrder) return;
    if (!CustomerApiService.enableLocalFallback) {
      final ready = await ensureAccountReadyForOrder(context);
      if (!ready || !mounted) return;
      final trimmedAddr = widget.deliveryAddress.trim();
      if (trimmedAddr.isEmpty ||
          trimmedAddr.toLowerCase().contains('belum diatur')) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Harap tentukan alamat pengantaran terlebih dahulu.'),
          ),
        );
        _openChangeAddressSheet(context);
        return;
      }
    }
    if (CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback &&
        _selectedPaymentMethod == 'tunai' &&
        (_createdOrderId == null || _createdOrderId!.isEmpty)) {
      setState(() => _isSubmittingOrder = true);
      try {
        await _createFoodOrder('CASH');
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal membuat pesanan: $e')),
          );
          setState(() => _isSubmittingOrder = false);
        }
        return;
      }
      if (mounted) {
        setState(() => _isSubmittingOrder = false);
      }
    }
    widget.onPlaceOrder();
  }

  void _openChangeAddressSheet(BuildContext context) {
    showCheckoutChangeAddressSheet(
      context,
      initialLabel: widget.deliveryLabel,
      onAddressCoordinatesChanged: widget.onAddressCoordinatesChanged,
      onChangeAddress: widget.onChangeAddress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool canOrder = _selectedPaymentMethod == 'tunai' ||
        (_selectedPaymentMethod == 'qris' && _isQrScannedAndPaid);

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          FlexFoodHeader(
            title: 'Konfirmasi Pesanan',
            onBack: widget.onBack,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CheckoutAddressCard(
                    deliveryLabel: widget.deliveryLabel,
                    deliveryAddress: widget.deliveryAddress,
                    deliveryNotes: widget.deliveryNotes,
                    onChangeAddressTap: () => _openChangeAddressSheet(context),
                  ),
                  const SizedBox(height: 14),

                  // Order Summary Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              const Color(0xFF6B48FC).withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.storefront_rounded,
                              size: 16,
                              color: Color(0xFF6B48FC),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                widget.restaurantName,
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${widget.cartQuantity}x ${widget.foodTitle}',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            Text(
                              'Rp ${widget.subtotalPrice}',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Level ${widget.spicyLevel} ${widget.extraEgg ? 'Ekstra Telur, ' : ''}Catatan: ${widget.kitchenNotes}',
                          style: GoogleFonts.roboto(
                            fontSize: 10.5,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                        const SizedBox(height: 12),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onAddMoreItems,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.add_circle_outline_rounded,
                                  size: 15,
                                  color: Color(0xFF6B48FC),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Tambah menu lain dari restoran ini',
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.roboto(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6B48FC),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Metode Pembayaran Card (Default: Bayar Tunai ke Driver)
                  // Metode Pembayaran Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              const Color(0xFF6B48FC).withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pilih Metode Pembayaran',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Opsi 1: Tunai / Cash Langsung
                        Opacity(
                          opacity: _isQrScannedAndPaid ? 0.45 : 1.0,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _isQrScannedAndPaid
                                ? null
                                : () => _onSelectMethod('tunai'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: _selectedPaymentMethod == 'tunai'
                                    ? const Color(0xFFF7F7FA)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _selectedPaymentMethod == 'tunai'
                                      ? const Color(0xFF6B48FC)
                                      : AppColors.divider,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF5F3FF),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(
                                      Icons.payments_rounded,
                                      color: Color(0xFF10B981),
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Tunai / Cash Langsung',
                                          style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            fontWeight:
                                                _selectedPaymentMethod == 'tunai'
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                            color: const Color(0xFF17152B),
                                          ),
                                        ),
                                        Text(
                                          'Bayar langsung ke driver saat pesanan tiba',
                                          style: GoogleFonts.poppins(
                                            fontSize: 9.5,
                                            color: const Color(0xFF8E88A8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    _selectedPaymentMethod == 'tunai'
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    color: _selectedPaymentMethod == 'tunai'
                                        ? const Color(0xFF6B48FC)
                                        : AppColors.divider,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Opsi 2: QRIS (Non-Tunai)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _onSelectMethod('qris'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: _selectedPaymentMethod == 'qris'
                                  ? const Color(0xFFF7F7FA)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _selectedPaymentMethod == 'qris'
                                    ? const Color(0xFF6B48FC)
                                    : AppColors.divider,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF5F3FF),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.qr_code_2_rounded,
                                    color: Color(0xFF6B48FC),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'QRIS (Non-Tunai)',
                                        style: GoogleFonts.poppins(
                                          fontSize: 12,
                                          fontWeight:
                                              _selectedPaymentMethod == 'qris'
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                          color: const Color(0xFF17152B),
                                        ),
                                      ),
                                      Text(
                                        'Scan barcode pembayaran ke driver/resto',
                                        style: GoogleFonts.poppins(
                                          fontSize: 9.5,
                                          color: const Color(0xFF8E88A8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  _selectedPaymentMethod == 'qris'
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  color: _selectedPaymentMethod == 'qris'
                                      ? const Color(0xFF6B48FC)
                                      : AppColors.divider,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Jika QRIS dipilih: Muncul Barcode Box & Status Verifikasi Sistem
                        if (_selectedPaymentMethod == 'qris') ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9F8FD),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFF6B48FC)
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  'Scan QRIS Pembayaran',
                                  style: GoogleFonts.poppins(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Nominal: Rp ${_qrisPayment?.payableAmount ?? widget.totalPrice}',
                                  style: GoogleFonts.poppins(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                                if (_qrisPayment != null) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFFE2DCFE),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Base: Rp ${_qrisPayment!.baseAmount} • Kode Unik: +${_qrisPayment!.uniqueCode}',
                                          style: GoogleFonts.roboto(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF4B4763),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Transfer Tepat: Rp ${_qrisPayment!.payableAmount}',
                                          style: GoogleFonts.roboto(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF6B48FC),
                                          ),
                                        ),
                                        if (_qrisPayment!.qrisPayload.isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 6),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    _qrisPayment!.qrisPayload,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: GoogleFonts.roboto(
                                                      fontSize: 9.5,
                                                      color: const Color(
                                                          0xFF6B6680),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                InkWell(
                                                  key: const ValueKey(
                                                      'btn_copy_qris_payload'),
                                                  onTap: () {
                                                    Clipboard.setData(
                                                      ClipboardData(
                                                        text: _qrisPayment!
                                                            .qrisPayload,
                                                      ),
                                                    );
                                                    ScaffoldMessenger.of(
                                                            context)
                                                        .showSnackBar(
                                                      const SnackBar(
                                                        content: Text(
                                                          'Payload QRIS disalin!',
                                                        ),
                                                        duration: Duration(
                                                            seconds: 1),
                                                      ),
                                                    );
                                                  },
                                                  child: const Padding(
                                                    padding:
                                                        EdgeInsets.all(4),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons.copy_rounded,
                                                          size: 13,
                                                          color:
                                                              Color(0xFF6B48FC),
                                                        ),
                                                        SizedBox(width: 2),
                                                        Text(
                                                          'Salin',
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: Color(
                                                                0xFF6B48FC),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (_paymentError != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    _paymentError!,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.roboto(
                                      fontSize: 10.5,
                                      color: const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),

                                // Box QR Code
                                Container(
                                  width: 130,
                                  height: 130,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: _isQrScannedAndPaid
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF6B48FC),
                                      width: 2,
                                    ),
                                  ),
                                  child: Center(
                                    child: _isPreparingQris
                                        ? const CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              Color(0xFF6B48FC),
                                            ),
                                          )
                                        : _isQrScannedAndPaid
                                        ? Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.check_circle_rounded,
                                                color: Color(0xFF10B981),
                                                size: 44,
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                'Saldo Masuk & Lunas',
                                                textAlign: TextAlign.center,
                                                style: GoogleFonts.poppins(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      const Color(0xFF10B981),
                                                ),
                                              ),
                                            ],
                                          )
                                        : Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.qr_code_scanner_rounded,
                                                color: Color(0xFF6B48FC),
                                                size: 46,
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                _qrisPayment != null
                                                    ? 'Ref: ${_qrisPayment!.referenceId}'
                                                    : 'Tunjukkan ke Kasir/Driver',
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.poppins(
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.w500,
                                                  color:
                                                      const Color(0xFF6B6680),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Status Verifikasi Otomatis Sistem
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _isQrScannedAndPaid
                                        ? const Color(0xFFE8F8F0)
                                        : const Color(0xFFF0EDFF),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (!_isQrScannedAndPaid)
                                        const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                    Color(0xFF6B48FC)),
                                          ),
                                        )
                                      else
                                        const Icon(
                                          Icons.check_circle,
                                          color: Color(0xFF10B981),
                                          size: 14,
                                        ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          _isQrScannedAndPaid
                                              ? 'Verifikasi Pembayaran Berhasil'
                                              : 'Menunggu sistem mendeteksi pembayaran...',
                                          style: GoogleFonts.poppins(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: _isQrScannedAndPaid
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF6B48FC),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!_isQrScannedAndPaid) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    key: const ValueKey('btn_check_qris_status'),
                                    onPressed: _isCheckingQris
                                        ? null
                                        : () => _checkQrisStatus(silent: false),
                                    icon: _isCheckingQris
                                        ? const SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : const Icon(Icons.refresh_rounded,
                                            size: 14),
                                    label: Text(
                                      'Cek Status Pembayaran',
                                      style: GoogleFonts.poppins(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  GestureDetector(
                                    onTap: () => _onSelectMethod('tunai'),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: const Color(0xFFE2DCFE),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.close_rounded,
                                            size: 14,
                                            color: Color(0xFF6B6680),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Batal / Ganti ke Tunai',
                                            style: GoogleFonts.poppins(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF6B6680),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (widget.onApplyPromo != null) ...[
                    PromoVoucherBar(
                      serviceType: 'FLEX_FOOD',
                      storeId: widget.storeId,
                      appliedCode: widget.promoCode,
                      discountAmount: widget.discountAmount,
                      feedbackMessage: widget.promoFeedbackMessage,
                      isLoading: widget.isEstimatingPromo,
                      onApplyCode: widget.onApplyPromo!,
                      onRemoveCode: widget.onRemovePromo ?? () {},
                    ),
                    const SizedBox(height: 14),
                  ],
                  CheckoutPriceBreakdownCard(
                    subtotalPrice: widget.subtotalPrice,
                    distanceKm: widget.distanceKm,
                    deliveryFee: widget.deliveryFee,
                    serviceFee: widget.serviceFee,
                    discountAmount: widget.discountAmount,
                    promoCode: widget.promoCode,
                    totalPrice: widget.totalPrice,
                  ),
                  const SizedBox(height: 24),

                  // Bottom Button: Pesan Makanan Sekarang
                  Builder(
                    builder: (context) {
                      final bool canOrder = _selectedPaymentMethod == 'tunai' ||
                          (_selectedPaymentMethod == 'qris' &&
                              _isQrScannedAndPaid);

                      return ElevatedButton(
                        onPressed:
                            (canOrder && !_isSubmittingOrder)
                                ? _handlePlaceOrderPressed
                                : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1B1832),
                          disabledBackgroundColor: const Color(0xFFCCC8E0),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white70,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          _isSubmittingOrder
                              ? 'Membuat Pesanan...'
                              : canOrder
                                  ? 'Pesan Makanan Sekarang Rp ${widget.totalPrice}'
                                  : 'Menunggu Pembayaran QRIS Selesai...',
                          style: GoogleFonts.roboto(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
