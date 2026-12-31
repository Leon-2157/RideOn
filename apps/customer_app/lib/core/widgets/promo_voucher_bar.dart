import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Reusable voucher / promo code input and selector bar for Checkout
/// across FlexFood, FlexRide, and FlexSend.
class PromoVoucherBar extends StatefulWidget {
  final String serviceType;
  final String? storeId;
  final String appliedCode;
  final int discountAmount;
  final String? feedbackMessage;
  final bool isLoading;
  final ValueChanged<String> onApplyCode;
  final VoidCallback onRemoveCode;

  const PromoVoucherBar({
    super.key,
    required this.serviceType,
    this.storeId,
    required this.appliedCode,
    required this.discountAmount,
    this.feedbackMessage,
    this.isLoading = false,
    required this.onApplyCode,
    required this.onRemoveCode,
  });

  @override
  State<PromoVoucherBar> createState() => _PromoVoucherBarState();
}

class _PromoVoucherBarState extends State<PromoVoucherBar> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.appliedCode);
  }

  @override
  void didUpdateWidget(covariant PromoVoucherBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appliedCode != widget.appliedCode &&
        _controller.text.trim().toUpperCase() !=
            widget.appliedCode.trim().toUpperCase()) {
      _controller.text = widget.appliedCode;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatRp(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return 'Rp $buf';
  }

  bool _promoMatchesService(PromotionItem p) {
    if (!p.isActive || (widget.serviceType=='FLEX_FOOD' && !p.inWindow)) return false;
    if (p.quota > 0 && p.usedCount >= p.quota) return false;
    if (p.endAt.trim().isNotEmpty) {
      final parsedEnd = DateTime.tryParse(p.endAt.trim());
      if (parsedEnd != null && parsedEnd.isBefore(DateTime.now())) return false;
    }
    final promoStoreId = p.storeId.trim();
    if (promoStoreId.isNotEmpty &&
        (widget.storeId ?? '').trim() != promoStoreId) {
      return false;
    }
    final st = p.serviceType.trim().toUpperCase();
    if (st == 'ALL' || st.isEmpty) return true;
    final target = widget.serviceType.trim().toUpperCase();
    if (st == 'FLEX_RIDE') {
      return target == 'RIDE_MOTOR' ||
          target == 'RIDE_MOBIL' ||
          target == 'FLEX_RIDE';
    }
    return st == target;
  }

  Future<void> _openPromoPicker() async {
    List<PromotionItem> promos = [];
    bool failed = false;
    try {
      final fetched = await CustomerApiService().getPromotions();
      promos = fetched.where(_promoMatchesService).toList();
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCD7FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Pilih Promo Tersedia',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
              const SizedBox(height: 12),
              if (failed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Gagal memuat daftar promo dari server.',
                      style: GoogleFonts.roboto(
                        fontSize: 13,
                        color: const Color(0xFF6B6880),
                      ),
                    ),
                  ),
                )
              else if (promos.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Belum ada promo aktif untuk layanan ini.',
                      style: GoogleFonts.roboto(
                        fontSize: 13,
                        color: const Color(0xFF6B6880),
                      ),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: promos.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final p = promos[idx];
                      final badge = p.discountType == 'PERCENTAGE'
                          ? 'Diskon ${p.discountValue}%'
                          : 'Potongan ${_formatRp(p.discountValue)}';
                      return InkWell(
                        onTap: () {
                          Navigator.pop(ctx);
                          _controller.text = p.code;
                          widget.onApplyCode(p.code);
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF9FF),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFDCD7FF),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEEAFF),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.local_offer_rounded,
                                  color: Color(0xFF6B48FC),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.title,
                                      style: GoogleFonts.poppins(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF17152B),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$badge • Kode: ${p.code}',
                                      style: GoogleFonts.roboto(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF6B48FC),
                                      ),
                                    ),
                                    if (p.minOrderAmount > 0)
                                      Text(
                                        'Min. transaksi ${_formatRp(p.minOrderAmount)}',
                                        style: GoogleFonts.roboto(
                                          fontSize: 11,
                                          color: const Color(0xFF6B6880),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF6B48FC),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasApplied =
        widget.appliedCode.trim().isNotEmpty && widget.discountAmount > 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasApplied ? const Color(0xFF6B48FC) : const Color(0xFFDCD7FF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.confirmation_number_rounded,
                size: 18,
                color: Color(0xFF6B48FC),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Kode Promo / Voucher',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.isLoading ? null : _openPromoPicker,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Pilih Promo',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B48FC),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (hasApplied)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF3EFFF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF6B48FC),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Voucher ${widget.appliedCode.toUpperCase()} aktif',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        Text(
                          'Hemat ${_formatRp(widget.discountAmount)}',
                          style: GoogleFonts.roboto(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onRemoveCode,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: const Color(0xFF6B6880),
                    tooltip: 'Hapus promo',
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                  ),
                ],
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textCapitalization: TextCapitalization.characters,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF17152B),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Masukkan kode voucher',
                      hintStyle: GoogleFonts.roboto(
                        fontSize: 12.5,
                        color: const Color(0xFF9E9BB2),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      filled: true,
                      fillColor: const Color(0xFFFAF9FF),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFDCD7FF)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFDCD7FF)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: Color(0xFF6B48FC),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: widget.isLoading
                      ? null
                      : () {
                          final code = _controller.text.trim().toUpperCase();
                          if (code.isNotEmpty) {
                            widget.onApplyCode(code);
                          } else {
                            widget.onRemoveCode();
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6B48FC),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(76, 42),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: widget.isLoading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Pakai',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ],
            ),
          if (widget.feedbackMessage != null &&
              widget.feedbackMessage!.trim().isNotEmpty &&
              !hasApplied) ...[
            const SizedBox(height: 6),
            Text(
              widget.feedbackMessage!,
              style: GoogleFonts.roboto(
                fontSize: 11.5,
                color: const Color(0xFFD93025),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
