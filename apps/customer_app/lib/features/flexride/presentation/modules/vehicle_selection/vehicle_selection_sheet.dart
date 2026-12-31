import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/widgets/bank_va_widgets.dart';
import 'package:rideon/core/widgets/collapsible_map_sheet.dart';
import 'package:rideon/core/widgets/promo_voucher_bar.dart';
import '../shared/flexride_route_card.dart';
import 'vehicle_option_card.dart';

class VehicleSelectionSheet extends StatefulWidget {
  final String pickupText;
  final String destinationText;
  final double? distanceKm;
  final String selectedVehicle;
  final int selectedVehiclePrice;
  final TextEditingController pickupNoteController;
  final Function(String vehicle, int price) onSelectVehicle;
  final VoidCallback onOrder;
  final ValueChanged<String>? onSelectPaymentMethod;
  final ValueChanged<String?>? onSelectBankCode;
  final int? motorEstimate;
  final int? carEstimate;
  final String promoCode;
  final int discountAmount;
  final String? promoFeedbackMessage;
  final bool isEstimatingPromo;
  final ValueChanged<String>? onApplyPromo;
  final VoidCallback? onRemovePromo;

  const VehicleSelectionSheet({
    super.key,
    required this.pickupText,
    required this.destinationText,
    this.distanceKm,
    required this.selectedVehicle,
    required this.selectedVehiclePrice,
    required this.pickupNoteController,
    required this.onSelectVehicle,
    required this.onOrder,
    this.onSelectPaymentMethod,
    this.onSelectBankCode,
    this.motorEstimate,
    this.carEstimate,
    this.promoCode = '',
    this.discountAmount = 0,
    this.promoFeedbackMessage,
    this.isEstimatingPromo = false,
    this.onApplyPromo,
    this.onRemovePromo,
  });

  @override
  State<VehicleSelectionSheet> createState() => _VehicleSelectionSheetState();
}

class _VehicleSelectionSheetState extends State<VehicleSelectionSheet> {
  String _selectedPaymentMethod = 'tunai';
  String? _selectedBankCode;
  Timer? _qrTimer;

  @override
  void dispose() {
    _qrTimer?.cancel();
    super.dispose();
  }

  void _onSelectMethod(String method) {
    widget.onSelectPaymentMethod?.call(method);
    _qrTimer?.cancel();
    setState(() {
      _selectedPaymentMethod = method;
    });
  }

  Widget _buildRideMethodOption({
    required String keyName,
    required IconData icon,
    required Color iconColor,
    required String label,
  }) {
    final isSel = _selectedPaymentMethod == keyName;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _onSelectMethod(keyName),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFFF2EFFF) : const Color(0xFFF9F8FF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? const Color(0xFF6B48FC) : const Color(0xFFE9E4FF),
            width: isSel ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B),
                ),
              ),
            ),
            Icon(
              isSel
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 18,
              color:
                  isSel ? const Color(0xFF6B48FC) : const Color(0xFFC6BCFF),
            ),
          ],
        ),
      ),
    );
  }

  String _formatPrice(int price) {
    return price.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
        );
  }

  @override
  Widget build(BuildContext context) {
    final bool canOrder = _selectedPaymentMethod == 'tunai' ||
        _selectedPaymentMethod == 'dompet' ||
        _selectedPaymentMethod == 'qris' ||
        (_selectedPaymentMethod == 'bank_transfer' &&
            (_selectedBankCode ?? '').isNotEmpty);

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: CollapsibleMapSheet(
        maxExpandedHeightFactor: 0.75,
        expandedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        collapsedPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        collapsedChild: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFF6B48FC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  widget.selectedVehicle.toLowerCase().contains('mobil')
                      ? Icons.directions_car_rounded
                      : Icons.two_wheeler_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.selectedVehicle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    Text(
                      'Rp ${_formatPrice(widget.selectedVehiclePrice)}'
                      '${widget.distanceKm != null && widget.distanceKm! > 0 ? ' • ${widget.distanceKm!.toStringAsFixed(1)} km' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B48FC),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: canOrder ? widget.onOrder : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF17152B),
                  disabledBackgroundColor: const Color(0xFFCCC8E0),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  minimumSize: const Size(88, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'Pesan',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // SECTION 1: LOKASI JEMPUT - LOKASI TUJUAN + JARAK KM
            FlexRideRouteCard(
              pickupText: widget.pickupText,
              destinationText: widget.destinationText,
              distanceKm: widget.distanceKm,
            ),

                // SECTION 2: PILIHAN KENDARAAN
                Builder(
                  builder: (context) {
                    final motorPrice = widget.motorEstimate ?? 14000;
                    final carPrice = widget.carEstimate ?? 30000;
                    return Column(
                      children: [
                        VehicleOptionCard(
                          name: 'Flex Motor',
                          desc: 'Tercepat (1-2 mnt Penjemputan)',
                          price: 'Rp ${_formatPrice(motorPrice)}',
                          icon: Icons.two_wheeler_rounded,
                          isSelected: widget.selectedVehicle == 'Flex Motor',
                          onTap: () =>
                              widget.onSelectVehicle('Flex Motor', motorPrice),
                        ),
                        const SizedBox(height: 8),
                        VehicleOptionCard(
                          name: 'Flex Mobil',
                          desc: 'Nyaman & ber-AC dingin',
                          price: 'Rp ${_formatPrice(carPrice)}',
                          icon: Icons.directions_car_rounded,
                          isSelected: widget.selectedVehicle == 'Flex Mobil',
                          onTap: () =>
                              widget.onSelectVehicle('Flex Mobil', carPrice),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),

                // Patokan Penjemputan (Optional Note)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.edit_note_rounded,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: widget.pickupNoteController,
                          style: GoogleFonts.roboto(
                            fontSize: 11.5,
                            color: const Color(0xFF17152B),
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            border: InputBorder.none,
                            hintText: 'Masukkan patokan penjemputan Anda',
                            hintStyle: GoogleFonts.roboto(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Promo Voucher Bar (Temuan H2)
                if (widget.onApplyPromo != null) ...[
                  PromoVoucherBar(
                    serviceType: widget.selectedVehicle
                            .toLowerCase()
                            .contains('mobil')
                        ? 'RIDE_MOBIL'
                        : 'RIDE_MOTOR',
                    appliedCode: widget.promoCode,
                    discountAmount: widget.discountAmount,
                    feedbackMessage: widget.promoFeedbackMessage,
                    isLoading: widget.isEstimatingPromo,
                    onApplyCode: widget.onApplyPromo!,
                    onRemoveCode: widget.onRemovePromo ?? () {},
                  ),
                  const SizedBox(height: 10),
                ],

                // SECTION 3: METODE PEMBAYARAN (Tunai & QRIS)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Metode Pembayaran',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 8),

                      _buildRideMethodOption(
                        keyName: 'tunai',
                        icon: Icons.money_rounded,
                        iconColor: const Color(0xFF22C55E),
                        label: 'Tunai / Cash Langsung',
                      ),
                      const SizedBox(height: 6),
                      _buildRideMethodOption(
                        keyName: 'dompet',
                        icon: Icons.account_balance_wallet_rounded,
                        iconColor: const Color(0xFFF59E0B),
                        label: 'Dompet RideOn',
                      ),
                      const SizedBox(height: 6),
                      _buildRideMethodOption(
                        keyName: 'qris',
                        icon: Icons.qr_code_2_rounded,
                        iconColor: const Color(0xFF6B48FC),
                        label: 'QRIS (Midtrans)',
                      ),
                      const SizedBox(height: 6),
                      _buildRideMethodOption(
                        keyName: 'bank_transfer',
                        icon: Icons.account_balance_rounded,
                        iconColor: const Color(0xFF2563EB),
                        label: 'Transfer Bank / Virtual Account',
                      ),
                      if (_selectedPaymentMethod == 'bank_transfer') ...[
                        const SizedBox(height: 8),
                        VaBankSelector(
                          selectedBankCode: _selectedBankCode,
                          onSelectBank: (bankCode) {
                            setState(() => _selectedBankCode = bankCode);
                            widget.onSelectBankCode?.call(bankCode);
                          },
                        ),
                      ],

                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // SECTION 4: TOMBOL ORDER (Aktif jika Tunai atau QRIS Lunas)
                SafeArea(
                  top: false,
                  child: Align(
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: 260,
                    height: 44,
                    child: ElevatedButton(
                      key: const Key('btn_pesan_flexride_order'),
                      onPressed: canOrder ? widget.onOrder : null,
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
                            canOrder
                                ? Icons.check_circle_rounded
                                : Icons.lock_outline_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Pesan ${widget.selectedVehicle} Sekarang',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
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
}
