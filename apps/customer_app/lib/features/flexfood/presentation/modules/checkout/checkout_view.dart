import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/widgets/confirm_estimate.dart';

import 'package:rideon/core/widgets/order_payment_panel.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/flexride/presentation/modules/shared/order_flow.dart';

import '../../../data/food_cart.dart';
import '../header/flexfood_header.dart';
import 'checkout_address_sheet.dart';
import 'checkout_payment_method_card.dart';
import 'checkout_summary_cards.dart';

class CheckoutView extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onAddMoreItems;
  final VoidCallback onPlaceOrder;
  final FoodCart? cart;
  final void Function(int index, int qty)? onQuantity;
  final ValueChanged<CustomerOrder>? onOrderSnapshot;
  final String? conflict;
  final int? rejectedTotal;
  final ValueChanged<String>? onConflict;
  final VoidCallback? onReload;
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
  final OrderLocation? location;
  final ValueChanged<OrderLocation>? onLocation;
  final OrderEstimate? estimate;
  final bool isEstimatingPromo;
  final double distanceKm;
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;

  final int totalPrice;
  final String? storeId;
  final String? menuId;
  final ValueChanged<String>? onOrderCreated;
  final VoidCallback? onOrderCancelled;

  const CheckoutView({
    super.key,
    required this.onBack,
    required this.onAddMoreItems,
    required this.onPlaceOrder,
    this.cart,
    this.onQuantity,
    this.onOrderSnapshot,
    this.conflict,
    this.rejectedTotal,
    this.onConflict,
    this.onReload,
    this.restaurantName = '',
    this.foodTitle = '',
    this.deliveryLabel = 'Rumah',
    this.deliveryAddress = 'Alamat pengantaran belum diatur',
    this.deliveryNotes = '-',
    this.onChangeAddress,
    this.onAddressCoordinatesChanged,
    this.cartQuantity = 0,
    required this.subtotalPrice,
    this.spicyLevel = 0,
    this.extraEgg = false,
    this.kitchenNotes = '',
    this.customizationSummary = '',
    required this.deliveryFee,
    required this.serviceFee,
    this.discountAmount = 0,
    this.promoCode = '',
    this.promoFeedbackMessage,
    this.isEstimatingPromo = false,
    this.location,
    this.onLocation,
    this.estimate,
    this.distanceKm = 0,
    this.pickupLat = 0,
    this.pickupLng = 0,
    this.dropoffLat = 0,
    this.dropoffLng = 0,

    required this.totalPrice,
    this.storeId,
    this.menuId,
    this.onOrderCreated,
    this.onOrderCancelled,
  });

  List<CustomerOrderItem> get items =>
      cart?.items ??
      [
        if (cartQuantity > 0 && subtotalPrice % cartQuantity == 0)
          CustomerOrderItem(
            menuId: menuId ?? '',
            itemName: foodTitle,
            unitPrice: subtotalPrice ~/ cartQuantity,
            qty: cartQuantity,
            notes: kitchenNotes.trim(),
          ),
      ];

  @override
  State<CheckoutView> createState() => _CheckoutViewState();
}

class _CheckoutViewState extends State<CheckoutView>
    with OrderFlow<CheckoutView> {
  static const _selectedPaymentMethod = 'qris';
  bool _isQrScannedAndPaid = false;
  bool _placed = false;
  CustomerOrder? _bill;
  CustomerOrder? _initialBill;
  bool get _isPreparingQris => orderBusy && activeOrderId == null;
  String? _paymentError;
  // Pin the immutable inputs before the POST, not when its response arrives.
  CheckoutView? _submitted;
  String? _serverAddress;
  String? _serverNotes;
  bool _terminal = false;
  String? _rejected;

  bool get _locked => activeOrderId != null || orderBusy || _placed;
  String? get _problem {
    if (CustomerApiService.enableLocalFallback) return null;
    final reason = widget.conflict ?? _rejected ?? widget.cart?.problem;
    if (reason != null) return reason;
    if (widget.totalPrice <= 0 ||
        widget.discountAmount != 0 ||
        widget.promoCode.isNotEmpty ||
        widget.estimate?.eligibleForCheckout == false) {
      return 'Tarif harus positif dan tanpa promo atau diskon.';
    }
    return null;
  }

  bool get _canSubmit =>
      !_locked &&
      !_terminal &&
      _problem == null &&
      (CustomerApiService.enableLocalFallback ||
          (!widget.isEstimatingPromo &&
              widget.estimate != null &&
              widget.estimate!.matches('FLEX_FOOD', 'MOTOR') &&
              widget.estimate!.itemsSubtotal == widget.subtotalPrice &&
              widget.estimate!.totalCustomerPay == widget.totalPrice));

  @override
  void didUpdateWidget(CheckoutView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conflict != null && widget.conflict == null) _rejected = null;
  }

  @override
  void onOrderCancelled() {
    final latest = activeOrderId == null
        ? null
        : CustomerApiService().latestOrder(activeOrderId!);
    if (_isQrScannedAndPaid || _paid(latest)) {
      _stopTerminal();
      return;
    }
    clearOrder();
    _bill = _initialBill = null;
    _submitted = null;
    _serverAddress = null;
    _serverNotes = null;
    setState(() {
      _isQrScannedAndPaid = false;
      _paymentError = null;
    });
    widget.onOrderCancelled?.call();
    showOrderMessage('Pesanan QRIS dibatalkan.');
  }

  bool _paid(CustomerOrder? order) => order?.paymentStatus == 'PAID';

  bool get _canCancelForEdit =>
      !_terminal &&
      !_isQrScannedAndPaid &&
      !const {
        'RECEIVED',
        'REVIEW',
        'SETTLEMENT',
      }.contains(_bill?.paymentStatus);

  void _stopTerminal() {
    setState(() {
      _terminal = true;
      _paymentError = 'Pesanan sudah berakhir. Periksa Aktivitas.';
    });
    showOrderMessage(
      'Pesanan sudah berakhir. Periksa pesanan dan pembayaran di Aktivitas.',
    );
  }

  @override
  void applyOrderSnapshot(CustomerOrder order) {
    if (order.isTerminal) {
      _stopTerminal();
      return;
    }
    setState(() {
      _bill = order;
      if (order.dropoffAddress.trim().isNotEmpty) {
        _serverAddress = order.dropoffAddress;
      }
      if (order.notes.isNotEmpty) _serverNotes = order.notes;
      if (_paid(order)) {
        _isQrScannedAndPaid = true;
      }
    });
    widget.onOrderSnapshot?.call(order);
  }

  void _editCheckout(VoidCallback edit) {
    if (!orderScreenActive || orderBusy || _placed || _terminal) return;
    if (activeOrderId != null) {
      showOrderMessage(
        'Pesanan sudah dibuat. Periksa status di Aktivitas sebelum mengubah pesanan.',
      );
      return;
    }
    edit();
  }

  Future<void> _confirmCancelForEdit(String id) async {
    final generation = orderGeneration;
    if (orderBusy ||
        _placed ||
        !_canCancelForEdit ||
        !watching(id, generation)) {
      return;
    }
    setState(() => orderBusy = true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Batalkan pesanan QRIS?'),
        content: const Text(
          'Batalkan pesanan ini sebelum mengubah alamat atau keranjang. Jangan batalkan jika sudah membayar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Tetap QRIS'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Batalkan pesanan'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => orderBusy = false);
    if (confirmed == true && watching(id, generation) && _canCancelForEdit) {
      await cancelActiveOrder('Pelanggan ingin mengubah pesanan QRIS');
    }
  }

  void _onSelectMethod(String method) {
    final id = activeOrderId;
    if (method == 'qris' &&
        id != null &&
        !orderBusy &&
        !_terminal &&
        !_placed) {
      refreshOrder(id);
    }
  }

  Future<CustomerOrder?> _createFoodOrder() async {
    final api = CustomerApiService();
    final draft = widget;
    final targetStoreId = draft.storeId;
    final items = draft.items;
    if (_problem != null ||
        !OrderSession.validId(targetStoreId) ||
        (draft.cart != null && draft.cart!.store.id != targetStoreId) ||
        items.isEmpty ||
        !OrderLocation.validPoint(widget.pickupLat, widget.pickupLng) ||
        !OrderLocation.validPoint(widget.dropoffLat, widget.dropoffLng)) {
      throw CustomerApiException('Konfirmasi restoran dan pin pengantaran.');
    }
    if (draft.onLocation != null || draft.cart != null) {
      final est = draft.estimate;
      if (widget.location?.matches(widget.deliveryAddress) != true ||
          widget.location?.pin.latitude != widget.dropoffLat ||
          widget.location?.pin.longitude != widget.dropoffLng ||
          est == null ||
          !est.matches('FLEX_FOOD', 'MOTOR') ||
          est.itemsSubtotal != widget.subtotalPrice ||
          est.totalCustomerPay != widget.totalPrice ||
          widget.isEstimatingPromo) {
        throw CustomerApiException('Periksa alamat dan muat ulang tarif.');
      }
      if (draft.rejectedTotal != null) {
        final agreed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Konfirmasi ulang pesanan'),
            content: Text(
              'Total sebelumnya Rp ${draft.rejectedTotal}. Total terbaru Rp ${draft.totalPrice}. Lanjutkan dengan menu dan harga terbaru?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Periksa lagi'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Setujui pesanan'),
              ),
            ],
          ),
        );
        if (!mounted ||
            !orderScreenActive ||
            widget != draft ||
            agreed != true) {
          return null;
        }
      }
      if (!await confirmApproximateFare(context, est) ||
          !orderScreenActive ||
          est != widget.estimate ||
          draft.location?.matches(draft.deliveryAddress) != true) {
        return null;
      }
    }
    if (!orderScreenActive || !orderSession.signedIn || widget != draft) {
      return null;
    }
    final storeAddress = draft.cart?.store.address.trim() ?? '';
    setState(() => _submitted = draft);
    try {
      final order = await api.createOrder(
        serviceType: 'FLEX_FOOD',
        vehicleType: 'MOTOR',
        paymentMethod: 'QRIS',
        storeId: targetStoreId,
        pickupAddress: storeAddress.isEmpty
            ? draft.restaurantName
            : storeAddress,
        dropoffAddress: draft.deliveryAddress,
        pickupLat: draft.pickupLat,
        pickupLng: draft.pickupLng,
        dropoffLat: draft.dropoffLat,
        dropoffLng: draft.dropoffLng,
        itemsSubtotal: draft.subtotalPrice,
        notes: draft.deliveryNotes == '-' ? '' : draft.deliveryNotes,
        expectedTotal: draft.totalPrice,
        items: items,
      );
      if (!bindOrder(order)) return null;
      _initialBill = order;
      applyOrderSnapshot(order);
      widget.onOrderCreated?.call(order.id);
      return order;
    } on CustomerApiException catch (error) {
      if (!const {409, 503}.contains(error.statusCode) || !orderScreenActive) {
        rethrow;
      }
      final reason = error.statusCode == 503
          ? 'Pembayaran belum tersedia. Periksa pesanan di Aktivitas.'
          : error.message;
      _rejected = reason;
      widget.onConflict?.call(reason);
      showOrderMessage('$reason Muat ulang dan konfirmasi kembali.');
      return null;
    } finally {
      if (mounted && activeOrderId == null) {
        setState(() => _submitted = null);
      }
    }
  }

  Future<void> _prepareLiveQrisOrder() async {
    if (widget.deliveryAddress.trim().isEmpty ||
        widget.deliveryAddress.toLowerCase().contains('belum diatur')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Harap tentukan alamat pengantaran terlebih dahulu.'),
        ),
      );
      _openChangeAddressSheet(context);
      return;
    }
    await _createFoodOrder();
  }

  void _handlePlaceOrderPressed() {
    if (!_canSubmit) return;
    if (CustomerApiService.enableLocalFallback) {
      widget.onPlaceOrder();
      return;
    }
    final draft = widget;
    submitOrder(() async {
      if (draft == widget) await _prepareLiveQrisOrder();
    });
  }

  void _openChangeAddressSheet(BuildContext context) {
    showCheckoutChangeAddressSheet(
      context,
      initialLabel: widget.deliveryLabel,
      initial: widget.location,
      onLocation: widget.onLocation == null
          ? null
          : (choice) => _editCheckout(() => widget.onLocation?.call(choice)),
      onAddressCoordinatesChanged: (lat, lng) => _editCheckout(
        () => widget.onAddressCoordinatesChanged?.call(lat, lng),
      ),
      onChangeAddress: (label, address, notes) => _editCheckout(
        () => widget.onChangeAddress?.call(label, address, notes),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = _submitted ?? widget;
    final problem = _problem;

    return PopScope(
      canPop: _locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_locked) widget.onBack();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            FlexFoodHeader(
              title: 'Konfirmasi Pesanan',
              onBack: () {
                if (activeOrderId != null || orderBusy) {
                  Navigator.of(context).maybePop();
                } else {
                  widget.onBack();
                }
              },
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckoutAddressCard(
                      deliveryLabel: view.deliveryLabel,
                      deliveryAddress: _serverAddress ?? view.deliveryAddress,
                      deliveryNotes: _serverNotes ?? view.deliveryNotes,
                      onChangeAddressTap: () {
                        if (activeOrderId != null &&
                            !orderBusy &&
                            _canCancelForEdit) {
                          _confirmCancelForEdit(activeOrderId!);
                        } else {
                          _editCheckout(() => _openChangeAddressSheet(context));
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    CheckoutOrderSummaryCard(
                      restaurantName: view.restaurantName,
                      items: view.items,
                      variantTitle: (id) =>
                          view.cart
                              ?.menu(id)
                              ?.customization
                              ?.variantGroup
                              ?.title ??
                          'Varian',
                      onQuantity: _locked || view.onQuantity == null
                          ? null
                          : (index, qty) => _editCheckout(
                              () => view.onQuantity!(index, qty),
                            ),
                      onAddMoreItems: _locked
                          ? null
                          : () => _editCheckout(view.onAddMoreItems),
                    ),
                    const SizedBox(height: 14),
                    if (activeOrderId == null &&
                        (problem != null ||
                            (view.onReload != null &&
                                view.estimate == null &&
                                !view.isEstimatingPromo &&
                                view.location != null))) ...[
                      Text(
                        problem ??
                            view.promoFeedbackMessage ??
                            'Tarif belum tersedia.',
                      ),
                      if (view.onReload != null)
                        TextButton(
                          onPressed: _locked || view.isEstimatingPromo
                              ? null
                              : () => _editCheckout(view.onReload!),
                          child: const Text('Muat ulang menu dan tarif'),
                        ),
                    ],
                    if (activeOrderId != null && _canCancelForEdit)
                      TextButton(
                        onPressed: orderBusy
                            ? null
                            : () => _confirmCancelForEdit(activeOrderId!),
                        child: const Text(
                          'Batalkan QRIS untuk mengubah pesanan',
                        ),
                      ),
                    CheckoutPaymentMethodCard(
                      selectedPaymentMethod: _selectedPaymentMethod,
                      isQrScannedAndPaid: _isQrScannedAndPaid,
                      isPreparingQris: _isPreparingQris,
                      paymentError: _paymentError,
                      totalPrice: view.totalPrice,
                      onSelectMethod: _onSelectMethod,
                      panel: _bill == null || _terminal
                          ? null
                          : OrderPaymentPanel(
                              key: ValueKey((
                                _bill!.id,
                                _bill!.orderVersion,
                                _bill!.totalCustomerPay,
                                _bill!.paymentStatus,
                                _bill!.status,
                              )),
                              bill: _bill!,
                              service: 'FLEX_FOOD',
                              prepare: identical(_bill, _initialBill),
                              onBillChanged: (order) {
                                if (watching(order.id, orderGeneration)) {
                                  applyOrderSnapshot(order);
                                }
                              },
                              onContinue: (order) {
                                if (!_placed &&
                                    !orderBusy &&
                                    watching(order.id, orderGeneration)) {
                                  _placed = true;
                                  widget.onOrderSnapshot?.call(order);
                                  widget.onPlaceOrder();
                                }
                              },
                            ),
                    ),
                    const SizedBox(height: 14),
                    if (_submitted == null)
                      const Text(
                        'Promo dan diskon belum tersedia untuk pesanan baru.',
                      ),
                    const SizedBox(height: 14),
                    CheckoutPriceBreakdownCard(
                      subtotalPrice: view.subtotalPrice,
                      distanceKm: view.distanceKm,
                      deliveryFee: view.deliveryFee,
                      serviceFee: view.serviceFee,
                      discountAmount: view.discountAmount,
                      promoCode: view.promoCode,
                      totalPrice: view.totalPrice,
                    ),
                    const SizedBox(height: 24),
                    if (activeOrderId == null)
                      ElevatedButton(
                        onPressed: _canSubmit ? _handlePlaceOrderPressed : null,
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
                          orderBusy
                              ? 'Membuat Pesanan...'
                              : 'Pesan Makanan Sekarang Rp ${view.totalPrice}',
                          style: GoogleFonts.roboto(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
