import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/private_media_image.dart';

import '../header/flexsend_header.dart';
import '../models/flexsend_item_model.dart';
import '../tracking/driver_card_widget.dart';
import 'shopping_completion_dialog.dart';
import 'shopping_items_breakdown_card.dart';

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
  final String receiptPhotoUrl;
  final String parkingPhotoUrl;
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
    this.receiptPhotoUrl = '',
    this.parkingPhotoUrl = '',
    required this.onFinish,
  });

  @override
  State<ShoppingReceiptView> createState() => _ShoppingReceiptViewState();
}

class _ShoppingReceiptViewState extends State<ShoppingReceiptView> {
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

  int get _actualTotalTalangan {
    if (widget.talanganActualOverride != null) {
      return widget.talanganActualOverride!;
    }
    if (widget.locations.isEmpty) {
      return CustomerApiService.enableLocalFallback
          ? 35000
          : widget.totalTalangan;
    }
    final sum = _driverActualReceiptPrices.values.fold(
      0,
      (acc, val) => acc + val,
    );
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

  Widget _proofLink(String title, String reference, IconData icon) {
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(title: Text(title), leading: const CloseButton()),
            body: SafeArea(
              child: Center(
                child: PrivateMediaImage(
                  reference: reference,
                  fallback: const Text('Bukti tidak dapat dimuat.'),
                  loading: const CircularProgressIndicator(),
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
          ),
        ),
      ),
      icon: Icon(icon),
      label: Text('Lihat $title'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = CustomerApiService();
    final orderId = widget.orderId;
    final canOpenCompletion =
        api.hasSession &&
        !CustomerApiService.enableLocalFallback &&
        widget.orderStatus == 'COMPLETED' &&
        orderId != null &&
        orderId.isNotEmpty;
    final hasReceipt =
        api.resolvePrivateMediaUri(widget.receiptPhotoUrl) != null;
    final hasParkingProof =
        api.resolvePrivateMediaUri(widget.parkingPhotoUrl) != null;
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
                              if (hasReceipt) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'Driver telah melampirkan nota struk fisik pembelian',
                                  style: GoogleFonts.roboto(
                                    fontSize: 10.5,
                                    color: const Color(0xFF6B6680),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasReceipt || hasParkingProof)
                    Wrap(
                      spacing: 8,
                      children: [
                        if (hasReceipt)
                          _proofLink(
                            'nota belanja',
                            widget.receiptPhotoUrl,
                            Icons.receipt_long_outlined,
                          ),
                        if (hasParkingProof)
                          _proofLink(
                            'bukti parkir',
                            widget.parkingPhotoUrl,
                            Icons.local_parking_outlined,
                          ),
                      ],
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
                  const Text(
                    'FlexSend hanya mendukung tunai. Nota ini bukan bukti pembayaran.',
                  ),
                  TextButton(
                    onPressed: canOpenCompletion
                        ? () => showFlexSendCompletionDialog(
                            context,
                            locations: widget.locations,
                            orderId: orderId,
                            orderCode: widget.orderCode,
                            driverName: widget.driverName,
                            driverPlate: widget.driverPlate,
                            actualGrandTotal: _actualGrandTotal,
                            onFinish: () {
                              if (mounted &&
                                  widget.orderId == orderId &&
                                  widget.orderStatus == 'COMPLETED') {
                                widget.onFinish();
                              }
                            },
                          )
                        : widget.onFinish,
                    child: Text(
                      canOpenCompletion
                          ? 'Lihat ringkasan selesai'
                          : 'Tutup rincian',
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
