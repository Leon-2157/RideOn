import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/checkout_availability.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/checkout_availability_notice.dart';

import '../header/flexsend_header.dart';
import '../models/flexsend_item_model.dart';
import 'location_card_widget.dart';

class ShoppingFormView extends StatelessWidget {
  final List<FlexSendLocation> locations;
  final VoidCallback onAddLocation;
  final Function(int locationIndex) onDeleteLocation;
  final Function(int locationIndex) onAddItem;
  final VoidCallback onStartSearching;
  final VoidCallback? onRetryQuote;
  final VoidCallback? onBack;
  final int baseOngkir;
  final int extraStopFee;
  final int itemQuotaFee;
  final int appServiceFee;
  final int discountAmount;
  final String promoCode;
  final String? promoFeedbackMessage;
  final bool isEstimatingPromo;

  final int totalOngkir;
  final int totalTalangan;
  final int totalBayar;
  final bool quoteReady;
  final String? dropoffAddress;
  final VoidCallback? onEditDropoffAddress;

  const ShoppingFormView({
    super.key,
    required this.locations,
    required this.onAddLocation,
    required this.onDeleteLocation,
    required this.onAddItem,
    required this.onStartSearching,
    this.onRetryQuote,
    this.onBack,
    required this.baseOngkir,
    required this.extraStopFee,
    required this.itemQuotaFee,
    this.appServiceFee = 0,
    this.discountAmount = 0,
    this.promoCode = '',
    this.promoFeedbackMessage,
    this.isEstimatingPromo = false,

    required this.totalOngkir,
    required this.totalTalangan,
    required this.totalBayar,
    this.quoteReady = true,
    this.dropoffAddress,
    this.onEditDropoffAddress,
  });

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
            fontSize: 11.5,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
            color: color ?? const Color(0xFF17152B),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Syarat tombol aktif: minimal ada 1 lokasi, dan SEMUA lokasi yang ditambahkan wajib memiliki minimal 1 barang
    final bool hasEmptyLocation = locations.any((loc) => loc.items.isEmpty);
    final bool isReadyToSearch = locations.isNotEmpty && !hasEmptyLocation;
    final trimmed = (dropoffAddress ?? '').trim();
    final hasDropoff =
        trimmed.isNotEmpty &&
        trimmed.toLowerCase() != 'alamat pengantaran' &&
        !trimmed.toLowerCase().contains('belum diatur');

    final int totalItemCount = locations.fold(
      0,
      (sum, loc) => sum + loc.items.length,
    );

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          // Header Gradasi Lavender ke Putih Presisi Figma
          FlexSendHeader(title: 'FlexSend', onBack: onBack),

          // Scrollable Body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CheckoutAvailabilityNotice(
                    service: CheckoutService.send,
                  ),
                  // Title: FlexSend Titip Belanja Manual
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.inventory_2_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'FlexSend',
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Titip Belanja Manual',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Shield Info Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F5FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFC6BCFF)),
                    ),
                    child: Row(
                      children: [
                        Image.asset(
                          'assets/images/illustrations/il_driver_talangi.png',
                          width: 24,
                          height: 29,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2DCFE),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.shield_outlined,
                                  size: 16,
                                  color: Color(0xFF6B48FC),
                                ),
                              ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Driver Talangi Dulu di Tempat',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Talangan mengikuti kemampuan kas driver.',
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
                  const SizedBox(height: 14),

                  // Alamat Pengantaran Card (hanya tampil saat disediakan, mis. mode live)
                  if (dropoffAddress != null ||
                      onEditDropoffAddress != null) ...[
                    Builder(
                      builder: (context) {
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onEditDropoffAddress,
                          child: Container(
                            key: const Key('flexsend_dropoff_card'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: hasDropoff
                                    ? const Color(0xFFE2DCFE)
                                    : const Color(0xFF6B48FC)
                                          .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEDE8FF),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.location_on_rounded,
                                    size: 18,
                                    color: Color(0xFF6B48FC),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Alamat Pengantaran',
                                        style: GoogleFonts.poppins(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF17152B),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        hasDropoff ? trimmed : 'Belum diatur — pilih tujuan pengantaran',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.roboto(
                                          fontSize: 11,
                                          color: hasDropoff
                                              ? const Color(0xFF6B6680)
                                              : const Color(0xFF6B48FC),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (onEditDropoffAddress != null) ...[
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    key: const Key('btn_edit_dropoff_address'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: onEditDropoffAddress,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF2EFFF),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Ubah',
                                        style: GoogleFonts.roboto(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF6B48FC),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Empty State: Jika belum ada lokasi toko/pasar yang ditambahkan
                  if (locations.isEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFE2DCFE),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF2EFFF),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              Icons.storefront_rounded,
                              size: 34,
                              color: Color(0xFF6B48FC),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Belum Ada Toko Belanja',
                            style: GoogleFonts.poppins(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tambahkan pasar atau toko tempat driver akan membelikan barang pesananmu.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.roboto(
                              fontSize: 11.5,
                              color: const Color(0xFF6B6680),
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: onAddLocation,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6B48FC),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.add_location_alt_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '+ Masukkan Toko / Pasar Pertama',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.roboto(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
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
                    const SizedBox(height: 16),
                  ] else ...[
                    // Tampilkan List Lokasi yang telah ditambahkan
                    ...List.generate(locations.length, (index) {
                      final loc = locations[index];
                      final locNumber = index + 1;
                      final isFirst = index == 0;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14.0),
                        child: LocationCardWidget(
                          locationIndex: locNumber,
                          locationName: loc.name,
                          badgeText: isFirst
                              ? (CustomerApiService.enableLocalFallback
                                    ? 'Lokasi 1 (Pasar Utama)'
                                    : 'Lokasi 1')
                              : (CustomerApiService.enableLocalFallback
                                    ? 'Lokasi $locNumber (+Rp 2.000 Ongkir)'
                                    : 'Lokasi $locNumber (Singgah Tambahan)'),
                          badgeColor: isFirst
                              ? const Color(0xFFD8E7FE)
                              : const Color(0xFFFFECC8),
                          items: loc.items,
                          onAddItem: () => onAddItem(index),
                          onDeleteLocation: isFirst
                              ? null
                              : () => onDeleteLocation(index),
                        ),
                      );
                    }),

                    // Add Location Button (Hanya jika belum mencapai 3 lokasi)
                    if (locations.length < 3) ...[
                      GestureDetector(
                        key: const Key('btn_add_location'),
                        onTap: onAddLocation,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF6B48FC)
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                size: 16,
                                color: Color(0xFF6B48FC),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '+ Tambah Lokasi Singgah Lain (Maks. 3 Tempat)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.roboto(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF6B48FC),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    const Text(
                      'FlexSend hanya menerima tunai. QRIS, promo dan diskon belum tersedia.',
                    ),
                    const SizedBox(height: 14),

                    if (!quoteReady) ...[
                      Text(
                        isEstimatingPromo
                            ? 'Memuat tarif…'
                            : promoFeedbackMessage ?? 'Tarif belum tersedia. Periksa alamat dan barang, lalu coba lagi.',
                      ),
                      if (isReadyToSearch &&
                          hasDropoff &&
                          !isEstimatingPromo &&
                          onRetryQuote != null)
                        TextButton(
                          onPressed: onRetryQuote,
                          child: const Text('Muat ulang tarif'),
                        ),
                    ] else
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFE2DCFE)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ongkos Kirim Aplikasi',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF17152B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _buildPriceRow(
                              'Ongkos Kirim Dasar',
                              'Rp ${_formatRupiah(baseOngkir)}',
                            ),
                            if (extraStopFee > 0) ...[
                              const SizedBox(height: 6),
                              _buildPriceRow(
                                'Biaya Singgah Tambahan',
                                '+Rp ${_formatRupiah(extraStopFee)}',
                                color: const Color(0xFF6B48FC),
                              ),
                            ],
                            if (itemQuotaFee > 0) ...[
                              const SizedBox(height: 6),
                              _buildPriceRow(
                                'Biaya Kuota Barang (>3 item)',
                                '+Rp ${_formatRupiah(itemQuotaFee)}',
                                color: const Color(0xFF6B48FC),
                              ),
                            ],
                            if (appServiceFee > 0) ...[
                              const SizedBox(height: 6),
                              _buildPriceRow(
                                'Biaya Layanan Aplikasi',
                                '+Rp ${_formatRupiah(appServiceFee)}',
                              ),
                            ],
                            if (discountAmount > 0) ...[
                              const SizedBox(height: 6),
                              _buildPriceRow(
                                promoCode.isNotEmpty
                                    ? 'Diskon Promo ($promoCode)'
                                    : 'Diskon Promo',
                                '-Rp ${_formatRupiah(discountAmount)}',
                                color: const Color(0xFF16A34A),
                              ),
                            ],
                            const Divider(height: 20, color: Color(0xFFE2DCFE)),
                            _buildPriceRow(
                              'Total Ongkir Aplikasi',
                              'Rp ${_formatRupiah(totalOngkir)}',
                              isBold: true,
                              color: const Color(0xFF6B48FC),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),

                    // Catatan Driver info card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9F8FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF6B48FC).withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: Color(0xFF6B48FC),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Harga belanja akan disesuaikan dengan struk asli pembelian oleh driver.',
                              style: GoogleFonts.roboto(
                                fontSize: 10.5,
                                color: const Color(0xFF6B6680),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Bottom Bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total Titip Belanja',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.roboto(
                            fontSize: 10.5,
                            color: const Color(0xFF6B6680),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$totalItemCount Barang (${locations.length} Toko)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: GestureDetector(
                      onTap: !isReadyToSearch
                          ? () {
                              String message =
                                  'Silakan masukkan toko dan barang belanjaan terlebih dahulu';
                              if (locations.isEmpty) {
                                message =
                                    'Silakan masukkan minimal 1 toko belanja';
                              } else if (hasEmptyLocation) {
                                message = 'Setiap tempat belanja wajib memiliki minimal 1 barang';
                              }

                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(message),
                                  backgroundColor: const Color(0xFF6B48FC),
                                ),
                              );
                            }
                          : quoteReady
                          ? onStartSearching
                          : !hasDropoff
                          ? onEditDropoffAddress
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: !isReadyToSearch || !quoteReady
                              ? const Color(0xFFB0B0C0)
                              : const Color(0xFF17152B),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Cari Driver Belanja',
                            maxLines: 1,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
