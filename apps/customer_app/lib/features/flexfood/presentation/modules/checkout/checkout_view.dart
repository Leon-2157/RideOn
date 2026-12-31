import 'package:rideon/core/widgets/food_vouchers.dart';

import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/order_account_guard.dart';
import 'package:rideon/core/widgets/promo_voucher_bar.dart';
import '../header/flexfood_header.dart';
import '../../../data/flexfood_cart.dart';
import 'checkout_address_sheet.dart';
import 'checkout_payment_method_card.dart';
import 'checkout_summary_cards.dart';

class CheckoutView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onAddMoreItems;
  final VoidCallback? onAddFromOtherStore;
  final VoidCallback onPlaceOrder;
  final List<FlexFoodCartItem> cartItems;
  final int extraStoreCount;
  final int extraStoreFee;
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
  final List<String> storeVoucherIds;
  final Map<String, int> storeDiscounts;
  final ValueChanged<VoucherSelection>? onSelectVouchers;
  int get storeDiscount => storeDiscounts.values.fold(0, (a, b) => a + b);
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
    this.onAddFromOtherStore,
    required this.onPlaceOrder,
    this.cartItems = const [],
    this.extraStoreCount = 0,
    this.extraStoreFee = 0,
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
    this.storeVoucherIds = const [],
    this.storeDiscounts = const {},
    this.onSelectVouchers,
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
  String? _selectedBankCode;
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

  static String _formatPrice(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
      }
    });
  }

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
        widget.promoCode != oldWidget.promoCode ||
        widget.storeVoucherIds.join(',') != oldWidget.storeVoucherIds.join(',');
    if (totalChanged &&
        (_selectedPaymentMethod == 'qris' ||
            _selectedPaymentMethod == 'bank_transfer') &&
        !_isQrScannedAndPaid &&
        !CustomerApiService.enableLocalFallback &&
        _createdOrderId != null) {
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      _abandonPendingQrisOrder();
      if (CustomerApiService().hasSession) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              (_selectedPaymentMethod == 'qris' ||
                  _selectedPaymentMethod == 'bank_transfer')) {
            _prepareLiveQrisOrder();
          }
        });
      }
    }
  }

  void _onSelectMethod(String method) {
    if (method == 'tunai' || method == 'dompet') {
      if (_isQrScannedAndPaid) return;
      _qrVerificationTimer?.cancel();
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      _abandonPendingQrisOrder();
      setState(() {
        _selectedPaymentMethod = method;
        _selectedBankCode = null;
        _paymentError = null;
      });
    } else if (method == 'qris' || method == 'bank_transfer') {
      if (_selectedPaymentMethod != method && _createdOrderId != null) {
        _abandonPendingQrisOrder();
      }
      _qrVerificationTimer?.cancel();
      _qrisPollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      setState(() {
        _selectedPaymentMethod = method;
        if (method == 'qris') _selectedBankCode = null;
        _isQrScannedAndPaid = false;
        _paymentError = null;
      });

      if (method == 'bank_transfer') {
        if (_selectedBankCode != null && _selectedBankCode!.isNotEmpty) {
          if (!CustomerApiService.enableLocalFallback &&
              CustomerApiService().hasSession) {
            _prepareLiveQrisOrder();
          }
        }
        return;
      }

      if (!CustomerApiService.enableLocalFallback &&
          CustomerApiService().hasSession) {
        _prepareLiveQrisOrder();
      } else {
        setState(() {
          _paymentError =
              'Silakan masuk ke akun terlebih dahulu untuk membuat pembayaran non-tunai.';
        });
      }
    }
  }

  void _onSelectBank(String bankCode) {
    if (_isQrScannedAndPaid) return;
    if (_selectedBankCode == bankCode && _qrisPayment != null) return;
    if (_createdOrderId != null) {
      _abandonPendingQrisOrder();
    }
    _qrVerificationTimer?.cancel();
    _qrisPollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    setState(() {
      _selectedPaymentMethod = 'bank_transfer';
      _selectedBankCode = bankCode;
      _isQrScannedAndPaid = false;
      _paymentError = null;
    });
    if (!CustomerApiService.enableLocalFallback &&
        CustomerApiService().hasSession) {
      _prepareLiveQrisOrder();
    } else {
      setState(() {
        _paymentError =
            'Silakan masuk ke akun terlebih dahulu untuk membuat pembayaran Virtual Account.';
      });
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
    final itemNotes = widget.customizationSummary.trim().isNotEmpty
        ? widget.customizationSummary.trim()
        : widget.kitchenNotes.trim();
    final List<CustomerOrderItem> orderItems;
    if (widget.cartItems.isNotEmpty) {
      orderItems = widget.cartItems
          .map(
            (e) => CustomerOrderItem(
              menuId: e.menuId,
              storeId: e.storeId,
              itemName: e.title,
              unitPrice: e.unitPrice,
              qty: e.qty,
              notes: e.notes,
            ),
          )
          .toList();
    } else {
      orderItems = [
        CustomerOrderItem(
          menuId: widget.menuId ?? '',
          storeId: targetStoreId,
          itemName: widget.foodTitle,
          unitPrice: unitPrice,
          qty: widget.cartQuantity > 0 ? widget.cartQuantity : 1,
          notes: itemNotes,
        ),
      ];
    }
    final order = await api.createOrder(
      serviceType: 'FLEX_FOOD',
      vehicleType: 'MOTOR',
      paymentMethod: paymentMethod,
      bankCode: paymentMethod == 'BANK_TRANSFER' ? _selectedBankCode : null,
      storeId: targetStoreId.isNotEmpty ? targetStoreId : null,
      pickupAddress: widget.restaurantName,
      dropoffAddress: widget.deliveryAddress,
      pickupLat: widget.pickupLat,
      pickupLng: widget.pickupLng,
      dropoffLat: widget.dropoffLat,
      dropoffLng: widget.dropoffLng,
      itemsSubtotal: widget.subtotalPrice,
      storeVoucherIds: widget.storeVoucherIds,
      expectedDiscount: widget.storeVoucherIds.isNotEmpty||widget.promoCode.isNotEmpty ? widget.discountAmount : null,
      promoCode: widget.promoCode.trim().isNotEmpty
          ? widget.promoCode.trim().toUpperCase()
          : null,
      notes: itemNotes,
      items: orderItems,
    );
    _createdOrderId = order.id;
    widget.onOrderCreated?.call(order.id);
    return order;
  }

  Future<void> _prepareLiveQrisOrder() async {
    if (widget.isEstimatingPromo || _isPreparingQris) return;
    final ready = await ensureAccountReadyForOrder(context);
    if (!ready || !mounted) {
      setState(() => _selectedPaymentMethod = 'tunai');
      return;
    }
    if (widget.onChangeAddress != null &&
        (widget.deliveryAddress.trim().isEmpty ||
            widget.deliveryAddress.toLowerCase().contains('belum diatur'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Harap tentukan alamat pengantaran terlebih dahulu.'),
        ),
      );
      setState(() => _selectedPaymentMethod = 'tunai');
      _openChangeAddressSheet(context);
      return;
    }
    setState(() {
      _isPreparingQris = true;
      _paymentError = null;
    });
    try {
      final api = CustomerApiService();
      final apiMethod =
          _selectedPaymentMethod == 'bank_transfer' ? 'BANK_TRANSFER' : 'QRIS';
      late final CustomerOrder order;
      if (_createdOrderId != null && _createdOrderId!.isNotEmpty) {
        order = await api.getOrder(_createdOrderId!);
      } else {
        order = await _createFoodOrder(apiMethod);
      }
      final base = order.totalCustomerPay > 0
          ? order.totalCustomerPay
          : widget.totalPrice;
      final qris = order.qris ??
          await api.generateOrderQris(
            orderId: order.id,
            baseAmount: base,
            channel: apiMethod,
            bankCode: apiMethod == 'BANK_TRANSFER' ? _selectedBankCode : null,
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
              'Status QRIS (${updated.referenceId}): ${updated.status}. Transfer tepat Rp ${updated.payableAmount.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}.',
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
    if (_isSubmittingOrder || widget.isEstimatingPromo) return;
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
        (_selectedPaymentMethod == 'tunai' ||
            _selectedPaymentMethod == 'dompet') &&
        (_createdOrderId == null || _createdOrderId!.isEmpty)) {
      setState(() => _isSubmittingOrder = true);
      try {
        await _createFoodOrder(
          _selectedPaymentMethod == 'dompet' ? 'WALLET' : 'CASH',
        );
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
        _selectedPaymentMethod == 'dompet' ||
        ((_selectedPaymentMethod == 'qris' ||
                _selectedPaymentMethod == 'bank_transfer') &&
            _isQrScannedAndPaid);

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
                  CheckoutOrderSummaryCard(
                    restaurantName: widget.restaurantName,
                    cartQuantity: widget.cartQuantity,
                    foodTitle: widget.foodTitle,
                    subtotalPrice: widget.subtotalPrice,
                    customizationSummary: widget.customizationSummary,
                    spicyLevel: widget.spicyLevel,
                    extraEgg: widget.extraEgg,
                    kitchenNotes: widget.kitchenNotes,
                    cartItems: widget.cartItems,
                    onAddMoreItems: widget.onAddMoreItems,
                    onAddFromOtherStore: widget.onAddFromOtherStore,
                  ),
                  const SizedBox(height: 14),
                  CheckoutPaymentMethodCard(
                    selectedPaymentMethod: _selectedPaymentMethod,
                    selectedBankCode: _selectedBankCode,
                    isQrScannedAndPaid: _isQrScannedAndPaid,
                    isPreparingQris: _isPreparingQris,
                    isCheckingQris: _isCheckingQris,
                    qrisPayment: _qrisPayment,
                    paymentError: _paymentError,
                    totalPrice: widget.totalPrice,
                    onSelectMethod: _onSelectMethod,
                    onSelectBank: _onSelectBank,
                    onCheckQrisStatus: () => _checkQrisStatus(silent: false),
                  ),
                  const SizedBox(height: 14),
                  if (widget.onApplyPromo != null) ...[
                    if (widget.onSelectVouchers != null &&
                        widget.cartItems.isNotEmpty &&
                        !CustomerApiService.enableLocalFallback)
                      IgnorePointer(
                        ignoring:
                            widget.isEstimatingPromo ||
                            _isPreparingQris ||
                            _isQrScannedAndPaid ||
                            _isSubmittingOrder,
                        child: FoodVouchers(
                          cart: {
                            for (final item in widget.cartItems)
                              if (item.storeId.isNotEmpty)
                                item.storeId: (
                                  name: item.storeName,
                                  subtotal: widget.cartItems
                                      .where((e) => e.storeId == item.storeId)
                                      .fold<int>(
                                        0,
                                        (sum, e) => sum + e.lineTotal,
                                      ),
                                ),
                          },
                          selected: (
                            ids: widget.storeVoucherIds,
                            code: widget.promoCode,
                          ),
                          apply: widget.onSelectVouchers!,
                        ),
                      ),
                    IgnorePointer(
                      ignoring:
                          _isPreparingQris ||
                          _isQrScannedAndPaid ||
                          _isSubmittingOrder,
                      child: PromoVoucherBar(
                      serviceType: 'FLEX_FOOD',
                      storeId: widget.storeId,
                      appliedCode: widget.promoCode,
                      discountAmount: widget.discountAmount - widget.storeDiscount,
                      feedbackMessage: widget.promoFeedbackMessage,
                      isLoading: widget.isEstimatingPromo ||
                            _isPreparingQris ||
                            _isQrScannedAndPaid ||
                            _isSubmittingOrder,
                      onApplyCode: widget.onApplyPromo!,
                      onRemoveCode: widget.onRemovePromo ?? () {},
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  CheckoutPriceBreakdownCard(
                    subtotalPrice: widget.subtotalPrice,
                    distanceKm: widget.distanceKm,
                    deliveryFee: widget.deliveryFee,
                    extraStoreCount: widget.extraStoreCount,
                    extraStoreFee: widget.extraStoreFee,
                    serviceFee: widget.serviceFee,
                    discountAmount: widget.discountAmount - widget.storeDiscount,
                    storeDiscounts: widget.storeDiscounts,
                    promoCode: widget.promoCode,
                    totalPrice: widget.totalPrice,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: (canOrder && !_isSubmittingOrder &&
                            !widget.isEstimatingPromo)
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
                              ? 'Pesan Makanan Sekarang Rp ${_formatPrice(widget.totalPrice)}'
                              : 'Menunggu Pembayaran QRIS Selesai...',
                      style: GoogleFonts.roboto(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
