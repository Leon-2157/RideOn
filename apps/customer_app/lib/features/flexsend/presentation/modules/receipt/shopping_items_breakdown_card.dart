import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../models/flexsend_item_model.dart';

String _formatRupiah(int amount) {
  return amount.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (Match m) => '${m[1]}.',
      );
}

Widget _buildPriceRow(
  String label,
  String value, {
  bool isBold = false,
  Color? color,
}) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          label,
          style: GoogleFonts.roboto(
            fontSize: 11.5,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
            color: color ?? const Color(0xFF17152B),
          ),
        ),
      ),
      Text(
        value,
        style: GoogleFonts.roboto(
          fontSize: 12,
          fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? const Color(0xFF17152B),
        ),
      ),
    ],
  );
}

class ShoppingTalanganCard extends StatelessWidget {
  final List<FlexSendLocation> locations;
  final Map<int, int> driverActualReceiptPrices;
  final int? talanganActualOverride;
  final int actualTotalTalangan;
  final int parkingFee;
  final int subtotalTalanganAndParking;

  const ShoppingTalanganCard({
    super.key,
    required this.locations,
    required this.driverActualReceiptPrices,
    required this.talanganActualOverride,
    required this.actualTotalTalangan,
    required this.parkingFee,
    required this.subtotalTalanganAndParking,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2DCFE)),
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
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF2EFFF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'BIAYA BELANJAAN',
                  style: GoogleFonts.roboto(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Talangan Riil Driver',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (locations.isEmpty)
            _buildPriceRow(
              CustomerApiService.enableLocalFallback
                  ? 'Nota Pasar Tradisional Terdekat'
                  : 'Nota Belanjaan',
              'Rp ${_formatRupiah(actualTotalTalangan)}',
            )
          else ...[
            ...locations.asMap().entries.map((entry) {
              final idx = entry.key;
              final loc = entry.value;
              final rawPrice = driverActualReceiptPrices[idx] ??
                  (CustomerApiService.enableLocalFallback ? 35000 : 0);
              final hasAggregateOverride =
                  rawPrice == 0 && (talanganActualOverride ?? 0) > 0;
              final valueText = hasAggregateOverride
                  ? (locations.length == 1
                      ? 'Rp ${_formatRupiah(talanganActualOverride!)}'
                      : 'Sesuai struk')
                  : 'Rp ${_formatRupiah(rawPrice)}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildPriceRow(
                  'Nota Toko ${idx + 1}: ${loc.name} (${loc.items.length} item)',
                  valueText,
                ),
              );
            }),
            if (locations.length > 1 &&
                (talanganActualOverride ?? 0) > 0 &&
                driverActualReceiptPrices.values.every((v) => v == 0))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildPriceRow(
                  'Total Struk Belanja Driver',
                  'Rp ${_formatRupiah(talanganActualOverride!)}',
                ),
              ),
          ],
          _buildPriceRow(
            'Retribusi Parkir Belanja',
            parkingFee > 0 ? 'Rp ${_formatRupiah(parkingFee)}' : 'Rp 0 (Gratis)',
            color: parkingFee > 0
                ? const Color(0xFF17152B)
                : const Color(0xFF28A745),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(color: Color(0xFFE2DCFE), height: 1),
          ),
          _buildPriceRow(
            'Subtotal Uang Talangan:',
            'Rp ${_formatRupiah(subtotalTalanganAndParking)}',
            isBold: true,
          ),
        ],
      ),
    );
  }
}

class ShoppingOngkirCard extends StatelessWidget {
  final int baseOngkir;
  final int extraStopFee;
  final int itemQuotaFee;
  final int appServiceFee;
  final int discountAmount;
  final String promoCode;
  final int netOngkir;

  const ShoppingOngkirCard({
    super.key,
    required this.baseOngkir,
    required this.extraStopFee,
    required this.itemQuotaFee,
    required this.appServiceFee,
    required this.discountAmount,
    required this.promoCode,
    required this.netOngkir,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2DCFE)),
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
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF2EFFF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'ONGKOS KIRIM',
                  style: GoogleFonts.roboto(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Ongkos Kirim Aplikasi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildPriceRow(
            'Ongkir Rute Perjalanan',
            'Rp ${_formatRupiah(baseOngkir)}',
          ),
          if (extraStopFee > 0) ...[
            const SizedBox(height: 8),
            _buildPriceRow(
              'Biaya Lokasi Singgah Tambahan',
              'Rp ${_formatRupiah(extraStopFee)}',
            ),
          ],
          if (itemQuotaFee > 0) ...[
            const SizedBox(height: 8),
            _buildPriceRow(
              'Biaya Kuota Item Tambahan',
              'Rp ${_formatRupiah(itemQuotaFee)}',
            ),
          ],
          if (appServiceFee > 0) ...[
            const SizedBox(height: 8),
            _buildPriceRow(
              'Biaya Layanan Aplikasi',
              'Rp ${_formatRupiah(appServiceFee)}',
            ),
          ],
          if (discountAmount > 0) ...[
            const SizedBox(height: 8),
            _buildPriceRow(
              promoCode.isNotEmpty
                  ? 'Diskon Promo ($promoCode)'
                  : 'Diskon Promo',
              '-Rp ${_formatRupiah(discountAmount)}',
              color: const Color(0xFF16A34A),
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(color: Color(0xFFE2DCFE), height: 1),
          ),
          _buildPriceRow(
            'Subtotal Ongkir Driver:',
            'Rp ${_formatRupiah(netOngkir)}',
            isBold: true,
          ),
        ],
      ),
    );
  }
}

class ShoppingTotalPelunasanBanner extends StatelessWidget {
  final int actualGrandTotal;

  const ShoppingTotalPelunasanBanner({
    super.key,
    required this.actualGrandTotal,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF17152B),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TOTAL PELUNASAN',
                  style: GoogleFonts.roboto(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Talangan Riil + Ongkir',
                  style: GoogleFonts.roboto(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Rp ${_formatRupiah(actualGrandTotal)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

