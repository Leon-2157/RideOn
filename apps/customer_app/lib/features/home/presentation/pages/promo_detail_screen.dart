import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/flexsend/presentation/pages/flexsend_screen.dart';
import 'package:rideon/features/home/presentation/modules/cek_promo/promo_item_model.dart';

/// Catalog links remain available without applying a voucher to a new order.
class PromoDetailScreen extends StatefulWidget {
  final PromoItemModel promo;
  final void Function(PromoItemModel promo)? onUsePromo;

  const PromoDetailScreen({super.key, required this.promo, this.onUsePromo});

  @override
  State<PromoDetailScreen> createState() => _PromoDetailScreenState();
}

class _PromoDetailScreenState extends State<PromoDetailScreen> {
  PromoItemModel get promo => widget.promo;
  bool _checking = false;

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
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'Mei',
        'Jun',
        'Jul',
        'Agu',
        'Sep',
        'Okt',
        'Nov',
        'Des',
      ];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso;
    }
  }

  Future<void> _handleUsePromo() async {
    if (widget.onUsePromo != null) {
      widget.onUsePromo!(promo);
      return;
    }
    final code = promo.voucherCode?.trim().toUpperCase() ?? '';
    if (code.isEmpty || _checking) return;
    var current = promo;
    setState(() => _checking = true);
    try {
      if (!CustomerApiService.enableLocalFallback) {
        final items = await CustomerApiService().getPromotions();
        if (!mounted) return;
        final matches = items.where(
          (p) => p.isActive && p.id == promo.id && p.code.toUpperCase() == code,
        );
        if (matches.isEmpty) {
          _message('Kode promo ini sudah tidak tersedia.');
          return;
        }
        current = PromoItemModel.fromPromotion(matches.first);
      }
      final String? service;
      if (current.storeId.isNotEmpty) {
        service = 'FLEX_FOOD';
      } else if (current.serviceType == 'ALL') {
        service = await showModalBottomSheet<String>(
          context: context,
          builder: (sheetContext) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ListTile(title: Text('Pilih layanan tanpa promo')),
                  for (final (value, label) in [
                    ('FLEX_FOOD', 'FlexFood'),
                    ('FLEX_RIDE', 'FlexRide'),
                    ('FLEX_SEND', 'FlexSend'),
                  ])
                    ListTile(
                      title: Text(label),
                      onTap: () => Navigator.pop(sheetContext, value),
                    ),
                ],
              ),
            ),
          ),
        );
      } else {
        service = current.serviceType;
      }
      if (!mounted || service == null) return;
      final Widget? screen = switch (service) {
        'FLEX_FOOD' => FlexFoodScreen(
          initialState: current.storeId.isEmpty
              ? FlexFoodState.grid
              : FlexFoodState.restaurant,
          initialStoreId: current.storeId.isEmpty ? null : current.storeId,
          initialRestaurantName: current.storeName,
        ),
        'FLEX_RIDE' => const FlexRideScreen(),
        'FLEX_SEND' => const FlexSendScreen(),
        _ => null,
      };
      if (screen != null) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
      } else {
        _message('Layanan untuk kode promo ini belum tersedia.');
      }
    } catch (_) {
      if (mounted) _message('Tidak dapat memeriksa kode promo. Coba lagi.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final code = (promo.voucherCode ?? '').trim().toUpperCase();
    final remainingQuota = promo.quota > 0
        ? (promo.quota - promo.usedCount).clamp(0, promo.quota)
        : null;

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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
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
                                  'KODE PROMO',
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
                            onPressed: () async {
                              try {
                                await Clipboard.setData(
                                  ClipboardData(text: code),
                                );
                                if (mounted) {
                                  _message('Kode promo $code disalin.');
                                }
                              } catch (_) {
                                if (mounted) {
                                  _message('Kode promo belum disalin.');
                                }
                              }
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
                            'Sisa Kuota Saat Dimuat',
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
          const Text('Promo dan diskon belum tersedia untuk pesanan baru.'),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  key: const Key('btn_use_promo_now'),
                  onPressed: code.isEmpty || _checking ? null : _handleUsePromo,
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
                        ? 'Lihat ${promo.storeName} tanpa promo'
                        : 'Lihat layanan tanpa promo',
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
