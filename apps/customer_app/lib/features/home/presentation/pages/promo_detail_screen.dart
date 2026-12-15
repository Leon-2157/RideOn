import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_item_model.dart';

/// Halaman Detail Promo (Temuan A2) dengan informasi lengkap dari MySQL,
/// tombol salin voucher, dan tombol "Gunakan Promo Sekarang" yang meng-auto-apply
/// kode promo serta deep-link langsung ke restoran terkait bila `promo.storeId` terisi.
class PromoDetailScreen extends StatelessWidget {
  final PromoItemModel promo;
  final void Function(PromoItemModel promo)? onUsePromo;

  const PromoDetailScreen({
    super.key,
    required this.promo,
    this.onUsePromo,
  });

  String _formatRp(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return 'Rp $buf';
  }

  String _serviceLabel() {
    switch (promo.serviceType.toUpperCase()) {
      case 'FLEX_FOOD':
        return promo.storeName.isNotEmpty
            ? 'Khusus Restoran • ${promo.storeName}'
            : 'Khusus Layanan FlexFood';
      case 'FLEX_RIDE':
        return 'Khusus Layanan FlexRide';
      case 'FLEX_SEND':
        return 'Khusus Layanan FlexSend';
      default:
        return 'Berlaku untuk Semua Layanan RideOn';
    }
  }

  String _discountBadge() {
    if (promo.discountValue <= 0) return 'Promo Spesial';
    if (promo.discountType.toUpperCase() == 'PERCENTAGE') {
      final maxStr = promo.maxDiscountAmount > 0
          ? ' s/d ${_formatRp(promo.maxDiscountAmount)}'
          : '';
      return 'Diskon ${promo.discountValue}%$maxStr';
    }
    return 'Potongan ${_formatRp(promo.discountValue)}';
  }

  String _formatEndDate(String iso) {
    if (iso.trim().isEmpty) return 'Selama periode promo berlangsung';
    try {
      final dt = DateTime.parse(iso).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
      ];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso;
    }
  }

  void _handleUsePromo(BuildContext context) {
    if (onUsePromo != null) {
      onUsePromo!(promo);
      return;
    }
    final code = (promo.voucherCode ?? '').trim().toUpperCase();
    final st = promo.serviceType.toUpperCase();

    if (promo.storeId.trim().isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FlexFoodScreen(
            initialState: FlexFoodState.restaurant,
            initialStoreId: promo.storeId.trim(),
            initialRestaurantName:
                promo.storeName.isNotEmpty ? promo.storeName : null,
            initialPromoCode: code.isNotEmpty ? code : null,
          ),
        ),
      );
      return;
    }

    if (st == 'FLEX_FOOD') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FlexFoodScreen(
            initialPromoCode: code.isNotEmpty ? code : null,
          ),
        ),
      );
      return;
    }

    if (st == 'FLEX_SEND') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FlexSendScreen(
            initialPromoCode: code.isNotEmpty ? code : null,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FlexRideScreen(
          initialPromoCode: code.isNotEmpty ? code : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final code = (promo.voucherCode ?? '').trim().toUpperCase();
    final remainingQuota =
        promo.quota > 0 ? (promo.quota - promo.usedCount).clamp(0, promo.quota) : null;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF9F88FD),
                  Color(0xFFBAA7FD),
                  Color(0xFFEFEAFF),
                  Color(0xFFFFFFFF),
                ],
                stops: [0.0, 0.45, 0.85, 1.0],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          size: 20,
                          color: Color(0xFF17152B),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          'Detail Promo',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 36),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 2.1,
                      child: RideOnNetworkImage(
                        imageUrl: promo.imageAsset,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.local_offer_rounded,
                        fallbackIconSize: 44,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6B48FC),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _discountBadge(),
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3EFFF),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFDCD7FF)),
                        ),
                        child: Text(
                          _serviceLabel(),
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    promo.title ?? 'Promo RideOn',
                    style: GoogleFonts.poppins(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (promo.description.isNotEmpty)
                    Text(
                      promo.description,
                      style: GoogleFonts.roboto(
                        fontSize: 13.5,
                        height: 1.5,
                        color: const Color(0xFF4A4763),
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (code.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3EFFF),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFC7BCFE)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.confirmation_number_rounded,
                            color: Color(0xFF6B48FC),
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'KODE VOUCHER',
                                  style: GoogleFonts.roboto(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                    color: const Color(0xFF6B6880),
                                  ),
                                ),
                                Text(
                                  code,
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: const Color(0xFF17152B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('btn_copy_promo_code'),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: code));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Kode voucher $code disalin!'),
                                  backgroundColor: const Color(0xFF6B48FC),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('Salin'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF6B48FC),
                              side: const BorderSide(color: Color(0xFF6B48FC)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF9FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDCD7FF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Syarat & Ketentuan',
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildMetaRow(
                          Icons.calendar_today_rounded,
                          'Berlaku Hingga',
                          _formatEndDate(promo.endAt),
                        ),
                        const SizedBox(height: 8),
                        _buildMetaRow(
                          Icons.shopping_bag_outlined,
                          'Minimal Transaksi',
                          promo.minOrderAmount > 0
                              ? _formatRp(promo.minOrderAmount)
                              : 'Tanpa minimal transaksi',
                        ),
                        if (remainingQuota != null) ...[
                          const SizedBox(height: 8),
                          _buildMetaRow(
                            Icons.people_outline_rounded,
                            'Sisa Kuota',
                            '$remainingQuota dari ${promo.quota} kuota',
                          ),
                        ],
                        if (promo.storeName.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          _buildMetaRow(
                            Icons.storefront_rounded,
                            'Restoran Berlaku',
                            promo.storeName,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  key: const Key('btn_use_promo_now'),
                  onPressed: () => _handleUsePromo(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6B48FC),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    promo.storeName.isNotEmpty
                        ? 'Gunakan Promo di ${promo.storeName}'
                        : 'Gunakan Promo Sekarang',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF6B48FC)),
        const SizedBox(width: 8),
        Text(
          '$label:',
          style: GoogleFonts.roboto(
            fontSize: 12.5,
            color: const Color(0xFF6B6880),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: GoogleFonts.roboto(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF17152B),
            ),
          ),
        ),
      ],
    );
  }
}

