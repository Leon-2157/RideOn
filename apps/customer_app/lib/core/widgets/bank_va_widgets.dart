import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';

class VaBankOption {
  final String code;
  final String name;
  final String subtitle;
  final Color badgeColor;

  const VaBankOption({
    required this.code,
    required this.name,
    required this.subtitle,
    required this.badgeColor,
  });
}

const List<VaBankOption> kSupportedVaBanks = [
  VaBankOption(
    code: 'bca',
    name: 'Bank BCA',
    subtitle: 'Virtual Account (Dicek Otomatis)',
    badgeColor: Color(0xFF005FAF),
  ),
  VaBankOption(
    code: 'bni',
    name: 'Bank BNI',
    subtitle: 'Virtual Account (Dicek Otomatis)',
    badgeColor: Color(0xFFE55300),
  ),
  VaBankOption(
    code: 'bri',
    name: 'Bank BRI',
    subtitle: 'BRIVA Virtual Account (Dicek Otomatis)',
    badgeColor: Color(0xFF00529C),
  ),
  VaBankOption(
    code: 'mandiri',
    name: 'Bank Mandiri',
    subtitle: 'Mandiri Bill Payment / VA (Dicek Otomatis)',
    badgeColor: Color(0xFF003D79),
  ),
  VaBankOption(
    code: 'permata',
    name: 'Bank Permata',
    subtitle: 'Permata Virtual Account (Dicek Otomatis)',
    badgeColor: Color(0xFF008A5E),
  ),
];

VaBankOption? findVaBankOption(String? code) {
  final norm = (code ?? '').trim().toLowerCase();
  for (final b in kSupportedVaBanks) {
    if (b.code == norm) return b;
  }
  return null;
}

class VaBankSelector extends StatelessWidget {
  final String? selectedBankCode;
  final bool disabled;
  final ValueChanged<String> onSelectBank;

  const VaBankSelector({
    super.key,
    required this.selectedBankCode,
    required this.onSelectBank,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pilih Bank Tujuan (Virtual Account)',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 8),
          ...kSupportedVaBanks.map((bank) {
            final isSelected =
                (selectedBankCode ?? '').toLowerCase() == bank.code;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Opacity(
                opacity: disabled ? 0.55 : 1.0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: disabled ? null : () => onSelectBank(bank.code),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFF3F0FF)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF6B48FC)
                            : const Color(0xFFE5E7EB),
                        width: isSelected ? 1.4 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 60,
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: bank.badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              bank.code.toUpperCase(),
                              maxLines: 1,
                              style: GoogleFonts.poppins(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: bank.badgeColor,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bank.name,
                                style: GoogleFonts.poppins(
                                  fontSize: 11.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              Text(
                                bank.subtitle,
                                style: GoogleFonts.roboto(
                                  fontSize: 9.5,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 18,
                          color: isSelected
                              ? const Color(0xFF6B48FC)
                              : const Color(0xFFC6BCFF),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class VaPaymentDetailBox extends StatelessWidget {
  final QrisPaymentResult payment;
  final String? selectedBankCode;

  const VaPaymentDetailBox({
    super.key,
    required this.payment,
    this.selectedBankCode,
  });

  void _copyText(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label disalin: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bankCode = payment.vaBank.isNotEmpty
        ? payment.vaBank.toLowerCase()
        : (selectedBankCode ?? '').toLowerCase();
    final bankInfo = findVaBankOption(bankCode);
    final bankTitle = bankInfo != null
        ? '${bankInfo.name} (Virtual Account)'
        : '${bankCode.toUpperCase()} Virtual Account';
    final badgeColor = bankInfo?.badgeColor ?? const Color(0xFF2563EB);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2DCFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  bankCode.toUpperCase(),
                  style: GoogleFonts.poppins(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  bankTitle,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
            ],
          ),
          if (payment.billerCode.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Kode Perusahaan (Biller Code)',
              style: GoogleFonts.roboto(
                fontSize: 10,
                color: const Color(0xFF6B6680),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    payment.billerCode,
                    style: GoogleFonts.robotoMono(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _copyText(
                    context,
                    'Kode Perusahaan',
                    payment.billerCode,
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('Salin'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF6B48FC),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            payment.billerCode.trim().isNotEmpty
                ? 'Nomor Virtual Account / Kode Bayar'
                : 'Nomor Virtual Account',
            style: GoogleFonts.roboto(
              fontSize: 10,
              color: const Color(0xFF6B6680),
            ),
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F5FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFDCD3FF)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    payment.vaNumber,
                    style: GoogleFonts.robotoMono(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _copyText(
                    context,
                    'Nomor VA',
                    payment.vaNumber,
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: Text(
                    'Salin',
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF6B48FC),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                ),
              ],
            ),
          ),
          if (payment.referenceId.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Ref: ${payment.referenceId}',
              style: GoogleFonts.roboto(
                fontSize: 10,
                color: const Color(0xFF6B6680),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Cara bayar: Buka m-Banking / ATM ${bankCode.toUpperCase()} → pilih menu Virtual Account / Pembayaran → masukkan nomor di atas → konfirmasi nominal.',
            style: GoogleFonts.roboto(
              fontSize: 10,
              height: 1.35,
              color: const Color(0xFF4B4763),
            ),
          ),
        ],
      ),
    );
  }
}
