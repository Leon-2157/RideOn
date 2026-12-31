import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import '../header/flexsend_header.dart';
import '../models/flexsend_item_model.dart';
import '../tracking/driver_card_widget.dart';
import 'shopping_completion_dialog.dart';
import 'shopping_items_breakdown_card.dart';
import 'shopping_qris_section.dart';

class ShoppingReceiptView extends StatefulWidget {
  final List<FlexSendLocation> locations;
  final int baseOngkir;
  final int extraStopFee;
  final int itemQuotaFee;
  final int appServiceFee;
  final int discountAmount;
  final String promoCode;
  final int totalOngkir;
  final int totalTalangan;
  final int totalBayar;
  final String? orderId;
  final String? orderCode;
  final String? driverId;
  final String? driverName;
  final String? driverPlate;
  final String? driverVehicleBrand;
  final String? driverRating;
  final String? driverAvatarUrl;
  final String? orderStatus;
  final int? talanganActualOverride;
  final int? parkingFeeOverride;
  final VoidCallback onFinish;

  const ShoppingReceiptView({
    super.key,
    this.locations = const [],
    this.baseOngkir = 12000,
    this.extraStopFee = 0,
    this.itemQuotaFee = 0,
    this.appServiceFee = 0,
    this.discountAmount = 0,
    this.promoCode = '',
    this.totalOngkir = 12000,
    this.totalTalangan = 0,
    this.totalBayar = 12000,
    this.orderId,
    this.orderCode,
    this.driverId,
    this.driverName,
    this.driverPlate,
    this.driverVehicleBrand,
    this.driverRating,
    this.driverAvatarUrl,
    this.orderStatus,
    this.talanganActualOverride,
    this.parkingFeeOverride,
    required this.onFinish,
  });

  @override
  State<ShoppingReceiptView> createState() => _ShoppingReceiptViewState();
}

class _ShoppingReceiptViewState extends State<ShoppingReceiptView> {
  String? _selectedPaymentMethod;
  String? _selectedBankCode;
  bool _isQrScannedAndPaid = false;
  Timer? _qrVerificationTimer;
  Timer? _qrisPollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  QrisPaymentResult? _qrisPayment;
  bool _isCheckingQris = false;
  String? _qrisError;

  late final Map<int, int> _driverActualReceiptPrices;

  @override
  void initState() {
    super.initState();
    _driverActualReceiptPrices = {};
    for (int i = 0; i < widget.locations.length; i++) {
      final loc = widget.locations[i];
      if (loc.subtotal == 0) {
        _driverActualReceiptPrices[i] = CustomerApiService.enableLocalFallback
            ? 35000 + (loc.items.length * 15000)
            : 0;
      } else {
        _driverActualReceiptPrices[i] = loc.subtotal;
      }
    }
  }

  @override
  void dispose() {
    _qrVerificationTimer?.cancel();
    _qrisPollTimer?.cancel();
    _rtdbSub?.cancel();
    super.dispose();
  }

  int get _actualTotalTalangan {
    if ((widget.talanganActualOverride ?? 0) > 0) {
      return widget.talanganActualOverride!;
    }
    if (widget.locations.isEmpty) {
      return CustomerApiService.enableLocalFallback
          ? 35000
          : widget.totalTalangan;
    }
    final sum =
        _driverActualReceiptPrices.values.fold(0, (acc, val) => acc + val);
    if (sum == 0 && widget.totalTalangan > 0) {
      return widget.totalTalangan;
    }
    return sum;
  }

  int get _parkingFee =>
      (widget.parkingFeeOverride ?? 0) > 0 ? widget.parkingFeeOverride! : 0;

  int get _subtotalTalanganAndParking => _actualTotalTalangan + _parkingFee;

  int get _netOngkir {
    final grossComponents =
        widget.baseOngkir + widget.extraStopFee + widget.itemQuotaFee;
    if (widget.totalOngkir == grossComponents &&
        (widget.appServiceFee > 0 || widget.discountAmount > 0)) {
      final net =
          grossComponents + widget.appServiceFee - widget.discountAmount;
      return net < 0 ? 0 : net;
    }
    return widget.totalOngkir < 0 ? 0 : widget.totalOngkir;
  }

  int get _actualGrandTotal {
    final gross = _subtotalTalanganAndParking + _netOngkir;
    return gross < 0 ? 0 : gross;
  }

  Future<void> _prepareLiveQris({
    String channel = 'QRIS',
    String? bankCode,
  }) async {
    final oid = widget.orderId ?? '';
    if (oid.isEmpty) return;
    setState(() => _qrisError = null);
    try {
      final res = await CustomerApiService().generateOrderQris(
        orderId: oid,
        baseAmount: _actualGrandTotal,
        channel: channel,
        bankCode: bankCode,
      );
      if (!mounted) return;
      setState(() {
        _qrisPayment = res;
        _isQrScannedAndPaid = res.isPaid;
      });
      if (Firebase.apps.isNotEmpty) {
        _rtdbSub?.cancel();
        _rtdbSub = FirebaseDatabase.instance
            .ref('live_orders/$oid')
            .onValue
            .listen((event) {
          final raw = event.snapshot.value;
          if (raw is Map && mounted) {
            final pay = (raw['payment_status'] ?? '').toString().toUpperCase();
            if (pay == 'PAID' || pay == 'SETTLEMENT') {
              _qrisPollTimer?.cancel();
              setState(() => _isQrScannedAndPaid = true);
            }
          }
        }, onError: (_) {});
      }
      _qrisPollTimer?.cancel();
      _qrisPollTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _checkLiveQris(silent: true),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _qrisError = e.toString());
      }
    }
  }

  Future<void> _checkLiveQris({bool silent = false}) async {
    final ref = _qrisPayment?.referenceId ?? '';
    if (ref.isEmpty) return;
    if (!silent && mounted) setState(() => _isCheckingQris = true);
    try {
      final res = await CustomerApiService().getQrisStatus(ref);
      if (!mounted) return;
      setState(() {
        _qrisPayment = res;
        _isCheckingQris = false;
        if (res.isPaid) {
          _isQrScannedAndPaid = true;
          _qrisPollTimer?.cancel();
        }
      });
      if (!silent && !res.isPaid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Status QRIS: ${res.status}. Transfer tepat Rp ${_formatRupiah(res.payableAmount)}.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _isCheckingQris = false);
    }
  }

  String _formatRupiah(int amount) {
    return amount.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
        );
  }

  @override
  Widget build(BuildContext context) {
    final bool canCompletePayment = _selectedPaymentMethod == 'tunai' ||
        (_selectedPaymentMethod == 'dompet' && _isQrScannedAndPaid) ||
        ((_selectedPaymentMethod == 'qris' ||
                _selectedPaymentMethod == 'bank_transfer') &&
            _isQrScannedAndPaid);

    return Scaffold(
      backgroundColor: const Color(0xFFF7F5FF),
      body: Column(
        children: [
          FlexSendHeader(title: 'Rincian Belanja', onBack: widget.onFinish),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFEAFF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFC6BCFF)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: Color(0xFF6B48FC),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.receipt_long_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TOTAL RINCIAN BELANJA ASLI',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Driver telah melampirkan nota struk fisik pembelian',
                                style: GoogleFonts.roboto(
                                  fontSize: 10.5,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  DriverCardWidget(
                    orderId: widget.orderId,
                    driverId: widget.driverId,
                    driverName: widget.driverName,
                    driverPlate: widget.driverPlate,
                    driverVehicleBrand: widget.driverVehicleBrand,
                    driverRating: widget.driverRating,
                    driverAvatarUrl: widget.driverAvatarUrl,
                    orderStatus: widget.orderStatus,
                  ),
                  const SizedBox(height: 12),
                  ShoppingTalanganCard(
                    locations: widget.locations,
                    driverActualReceiptPrices: _driverActualReceiptPrices,
                    talanganActualOverride: widget.talanganActualOverride,
                    actualTotalTalangan: _actualTotalTalangan,
                    parkingFee: _parkingFee,
                    subtotalTalanganAndParking: _subtotalTalanganAndParking,
                  ),
                  const SizedBox(height: 12),
                  ShoppingOngkirCard(
                    baseOngkir: widget.baseOngkir,
                    extraStopFee: widget.extraStopFee,
                    itemQuotaFee: widget.itemQuotaFee,
                    appServiceFee: widget.appServiceFee,
                    discountAmount: widget.discountAmount,
                    promoCode: widget.promoCode,
                    netOngkir: _netOngkir,
                  ),
                  const SizedBox(height: 14),
                  ShoppingTotalPelunasanBanner(
                    actualGrandTotal: _actualGrandTotal,
                  ),
                  const SizedBox(height: 16),
                  ShoppingPaymentMethodSection(
                    selectedPaymentMethod: _selectedPaymentMethod,
                    selectedBankCode: _selectedBankCode,
                    isQrScannedAndPaid: _isQrScannedAndPaid,
                    isCheckingQris: _isCheckingQris,
                    driverName: widget.driverName,
                    qrisPayment: _qrisPayment,
                    qrisError: _qrisError,
                    actualGrandTotal: _actualGrandTotal,
                    onSelectTunai: () {
                      _qrVerificationTimer?.cancel();
                      setState(() => _selectedPaymentMethod = 'tunai');
                    },
                    onSelectDompet: () async {
                      _qrVerificationTimer?.cancel();
                      _qrisPollTimer?.cancel();
                      _rtdbSub?.cancel();
                      setState(() {
                        _selectedPaymentMethod = 'dompet';
                        _qrisError = null;
                      });
                      if (CustomerApiService.enableLocalFallback) {
                        setState(() => _isQrScannedAndPaid = true);
                        return;
                      }
                      final oid = widget.orderId ?? '';
                      if (oid.isEmpty || !CustomerApiService().hasSession) {
                        setState(() {
                          _qrisError =
                              'Order belum terdaftar di server untuk pembayaran Dompet.';
                        });
                        return;
                      }
                      try {
                        await CustomerApiService().payOrderWithWallet(
                          orderId: oid,
                          amount: _actualGrandTotal,
                        );
                        if (!mounted) return;
                        setState(() => _isQrScannedAndPaid = true);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Pembayaran via Dompet RideOn berhasil!',
                            ),
                          ),
                        );
                      } catch (e) {
                        if (!mounted) return;
                        setState(() => _selectedPaymentMethod = 'tunai');
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Gagal bayar via Dompet: $e')),
                        );
                      }
                    },
                    onSelectBankTransfer: () {
                      _qrVerificationTimer?.cancel();
                      _qrisPollTimer?.cancel();
                      _rtdbSub?.cancel();
                      setState(() {
                        _selectedPaymentMethod = 'bank_transfer';
                        _isQrScannedAndPaid = false;
                        _qrisError = null;
                      });
                      if (_selectedBankCode != null &&
                          _selectedBankCode!.isNotEmpty &&
                          !CustomerApiService.enableLocalFallback &&
                          (widget.orderId ?? '').isNotEmpty &&
                          CustomerApiService().hasSession) {
                        _prepareLiveQris(
                          channel: 'BANK_TRANSFER',
                          bankCode: _selectedBankCode,
                        );
                      }
                    },
                    onSelectBank: (bankCode) {
                      _qrVerificationTimer?.cancel();
                      _qrisPollTimer?.cancel();
                      _rtdbSub?.cancel();
                      setState(() {
                        _selectedPaymentMethod = 'bank_transfer';
                        _selectedBankCode = bankCode;
                        _isQrScannedAndPaid = false;
                        _qrisPayment = null;
                        _qrisError = null;
                      });
                      if (!CustomerApiService.enableLocalFallback) {
                        if ((widget.orderId ?? '').isNotEmpty &&
                            CustomerApiService().hasSession) {
                          _prepareLiveQris(
                            channel: 'BANK_TRANSFER',
                            bankCode: bankCode,
                          );
                        } else {
                          setState(() {
                            _qrisError =
                                'Order belum terdaftar di server untuk Transfer Bank.';
                          });
                        }
                      } else {
                        _qrVerificationTimer =
                            Timer(const Duration(seconds: 5), () {
                          if (mounted &&
                              _selectedPaymentMethod == 'bank_transfer') {
                            setState(() => _isQrScannedAndPaid = true);
                          }
                        });
                      }
                    },
                    onSelectQris: () {
                      _qrVerificationTimer?.cancel();
                      _qrisPollTimer?.cancel();
                      _rtdbSub?.cancel();
                      setState(() {
                        _selectedPaymentMethod = 'qris';
                        _isQrScannedAndPaid = false;
                      });
                      if (!CustomerApiService.enableLocalFallback) {
                        if ((widget.orderId ?? '').isNotEmpty &&
                            CustomerApiService().hasSession) {
                          _prepareLiveQris(channel: 'QRIS');
                        } else {
                          setState(() {
                            _qrisError =
                                'Order belum terdaftar di server untuk membuat QRIS.';
                          });
                        }
                      } else {
                        _qrVerificationTimer =
                            Timer(const Duration(seconds: 5), () {
                          if (mounted && _selectedPaymentMethod == 'qris') {
                            setState(() => _isQrScannedAndPaid = true);
                          }
                        });
                      }
                    },
                    onCheckLiveQris: () => _checkLiveQris(silent: false),
                    onCancelQrisToTunai: () {
                      _qrVerificationTimer?.cancel();
                      _qrisPollTimer?.cancel();
                      setState(() => _selectedPaymentMethod = 'tunai');
                    },
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: SizedBox(
                      width: 250,
                      height: 46,
                      child: ElevatedButton(
                        key: const Key('btn_pembayaran_selesai'),
                        onPressed: canCompletePayment
                            ? () => showFlexSendCompletionDialog(
                                  context,
                                  locations: widget.locations,
                                  orderId: widget.orderId,
                                  orderCode: widget.orderCode,
                                  driverName: widget.driverName,
                                  driverPlate: widget.driverPlate,
                                  selectedPaymentMethod:
                                      _selectedPaymentMethod,
                                  actualGrandTotal: _actualGrandTotal,
                                  onFinish: widget.onFinish,
                                )
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF17152B),
                          disabledBackgroundColor: const Color(0xFFCCC8E0),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              canCompletePayment
                                  ? Icons.check_circle_rounded
                                  : Icons.lock_outline_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Pembayaran Selesai',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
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
    );
  }
}
