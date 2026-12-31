import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/bank_va_widgets.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';
import 'package:url_launcher/url_launcher.dart';

class DompetScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final int refreshTick;

  const DompetScreen({
    super.key,
    this.onBack,
    this.refreshTick = 0,
  });

  @override
  State<DompetScreen> createState() => _DompetScreenState();
}

class _DompetScreenState extends State<DompetScreen> {
  int _balance = 0;
  List<Map<String, dynamic>> _transactions = const [];
  bool _isLoading = false;
  String _activeFilter = 'Semua';

  @override
  void initState() {
    super.initState();
    _loadWallet();
  }

  @override
  void didUpdateWidget(covariant DompetScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadWallet();
    }
  }

  String _formatRp(int amount) {
    final absVal = amount.abs();
    final formatted = absVal.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
    return amount < 0 ? '-Rp $formatted' : 'Rp $formatted';
  }

  Future<void> _loadWallet() async {
    final api = CustomerApiService();
    if (CustomerApiService.enableLocalFallback) return;
    if (!api.hasSession) {
      await api.getToken();
    }
    if (!api.hasSession) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final data = await api.getCustomerWallet();
      if (!mounted) return;
      final wallet = data['wallet'] is Map
          ? Map<String, dynamic>.from(data['wallet'] as Map)
          : data;
      final txRaw = (wallet['transactions'] as List?) ??
          (data['transactions'] as List?) ??
          const [];
      setState(() {
        _balance = (wallet['balance'] as num?)?.toInt() ?? 0;
        _transactions = txRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showTopUpQrisSheet() {
    final presets = [10000, 20000, 50000, 100000, 200000];
    int selectedAmount = 50000;
    String selectedChannel = 'QRIS';
    String? selectedBankCode;
    final customController = TextEditingController();
    bool creating = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(ctx).viewInsets.bottom +
                  MediaQuery.of(ctx).viewPadding.bottom +
                  24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Top Up Saldo Dompet RideOn',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  Text(
                    'Pilih nominal atau masukkan jumlah top up Dompet RideOn.',
                    style: GoogleFonts.roboto(
                      fontSize: 12,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((amt) {
                      final isSel = selectedAmount == amt &&
                          customController.text.trim().isEmpty;
                      return ChoiceChip(
                        label: Text(_formatRp(amt)),
                        selected: isSel,
                        selectedColor: const Color(0xFF6B48FC),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isSel ? Colors.white : const Color(0xFF17152B),
                        ),
                        onSelected: (_) {
                          setSheetState(() {
                            selectedAmount = amt;
                            customController.clear();
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: customController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Nominal lain (min. Rp 10.000)',
                      prefixText: 'Rp ',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (v) {
                      final parsed = int.tryParse(v.trim());
                      if (parsed != null && parsed > 0) {
                        setSheetState(() => selectedAmount = parsed);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Metode Pembayaran (Midtrans)',
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          avatar: Icon(
                            Icons.qr_code_2_rounded,
                            size: 16,
                            color: selectedChannel == 'QRIS'
                                ? Colors.white
                                : const Color(0xFF6B48FC),
                          ),
                          label: const Text('QRIS'),
                          selected: selectedChannel == 'QRIS',
                          selectedColor: const Color(0xFF6B48FC),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selectedChannel == 'QRIS'
                                ? Colors.white
                                : const Color(0xFF17152B),
                          ),
                          onSelected: (_) =>
                              setSheetState(() => selectedChannel = 'QRIS'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          avatar: Icon(
                            Icons.account_balance_rounded,
                            size: 16,
                            color: selectedChannel == 'BANK_TRANSFER'
                                ? Colors.white
                                : const Color(0xFF2563EB),
                          ),
                          label: const Text('Transfer Bank'),
                          selected: selectedChannel == 'BANK_TRANSFER',
                          selectedColor: const Color(0xFF6B48FC),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selectedChannel == 'BANK_TRANSFER'
                                ? Colors.white
                                : const Color(0xFF17152B),
                          ),
                          onSelected: (_) => setSheetState(
                            () => selectedChannel = 'BANK_TRANSFER',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (selectedChannel == 'BANK_TRANSFER') ...[
                    const SizedBox(height: 12),
                    VaBankSelector(
                      selectedBankCode: selectedBankCode,
                      onSelectBank: (bankCode) =>
                          setSheetState(() => selectedBankCode = bankCode),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const ValueKey('btn_customer_generate_qris'),
                      onPressed: (creating ||
                              (selectedChannel == 'BANK_TRANSFER' &&
                                  (selectedBankCode ?? '').isEmpty))
                          ? null
                          : () async {
                              if (selectedAmount < 10000) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Minimal top up Rp 10.000'),
                                  ),
                                );
                                return;
                              }
                              setSheetState(() => creating = true);
                              try {
                                final qris = await CustomerApiService()
                                    .generateCustomerTopUpQris(
                                  baseAmount: selectedAmount,
                                  channel: selectedChannel,
                                  bankCode: selectedChannel == 'BANK_TRANSFER'
                                      ? selectedBankCode
                                      : null,
                                );
                                if (!sheetCtx.mounted || !mounted) return;
                                Navigator.pop(sheetCtx);
                                _showQrisDialog(qris);
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setSheetState(() => creating = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal membuat Top Up: $e'),
                                  ),
                                );
                              }
                            },
                      icon: creating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              selectedChannel == 'BANK_TRANSFER'
                                  ? Icons.account_balance_rounded
                                  : Icons.qr_code_2_rounded,
                            ),
                      label: Text(
                        creating
                            ? 'Menyiapkan Pembayaran...'
                            : (selectedChannel == 'BANK_TRANSFER'
                                ? 'Lanjut Transfer Bank (VA)'
                                : 'Lanjut Bayar QRIS'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6B48FC),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showQrisDialog(QrisPaymentResult initialQris) {
    var currentQris = initialQris;
    var checking = false;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              currentQris.hasVirtualAccount
                  ? 'Top Up Virtual Account'
                  : (currentQris.hasMidtransSnap
                      ? (currentQris.isSandbox
                          ? 'Top Up via Midtrans (Sandbox)'
                          : 'Top Up via Midtrans')
                      : 'Top Up QRIS Dinamis'),
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nominal Dasar: ${_formatRp(currentQris.baseAmount)}'),
                  if (currentQris.uniqueCode > 0)
                    Text('Kode Unik: +${currentQris.uniqueCode}'),
                  const SizedBox(height: 6),
                  Text(
                    'Total Pembayaran: ${_formatRp(currentQris.payableAmount)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Status: ${currentQris.status}'),
                  if (currentQris.hasVirtualAccount) ...[
                    const SizedBox(height: 12),
                    VaPaymentDetailBox(payment: currentQris),
                  ] else ...[
                    if (currentQris.hasMidtransSnap) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () async {
                            final uri = Uri.tryParse(currentQris.snapRedirectUrl);
                            if (uri == null) return;
                            final opened = await launchUrl(
                              uri,
                              mode: LaunchMode.inAppBrowserView,
                            );
                            if (!opened) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          icon: const Icon(Icons.payment_rounded, size: 18),
                          label: Text(
                            currentQris.isSandbox
                                ? 'Bayar via Midtrans (Sandbox)'
                                : 'Bayar via Midtrans',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF6B48FC),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Center(
                      child: QrisMatrixImage(
                        qrPngBase64: currentQris.qrPngBase64,
                        qrSvg: currentQris.qrSvg,
                        size: 190,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: currentQris.qrisPayload),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Payload QRIS disalin')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Salin Payload QRIS'),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Tutup'),
              ),
              ElevatedButton(
                onPressed: checking
                    ? null
                    : () async {
                        setDialogState(() => checking = true);
                        try {
                          final latest = await CustomerApiService()
                              .getQrisStatus(currentQris.referenceId);
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            currentQris = latest;
                            checking = false;
                          });
                          if (latest.status.toUpperCase() == 'PAID') {
                            Navigator.of(dialogCtx).pop();
                            await _loadWallet();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Top Up ${_formatRp(latest.payableAmount)} berhasil masuk!',
                                ),
                              ),
                            );
                          }
                        } catch (_) {
                          if (ctx.mounted) {
                            setDialogState(() => checking = false);
                          }
                        }
                      },
                child: Text(checking ? 'Memeriksa...' : 'Cek Status'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showWithdrawSheet() {
    final amountCtrl = TextEditingController(
      text: _balance >= 10000 ? _balance.toString() : '',
    );
    final accNumCtrl = TextEditingController();
    final accNameCtrl = TextEditingController();
    String selectedBank = 'DANA';
    bool submitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(ctx).viewInsets.bottom +
                  MediaQuery.of(ctx).viewPadding.bottom +
                  24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Tarik Saldo Dompet',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  Text(
                    'Saldo tersedia: ${_formatRp(_balance)}',
                    style: GoogleFonts.roboto(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
                  if (_balance < 10000) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Minimal saldo untuk penarikan adalah Rp 10.000.',
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedBank,
                    decoration: InputDecoration(
                      labelText: 'Bank / E-Wallet Tujuan',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'DANA', child: Text('DANA')),
                      DropdownMenuItem(value: 'BSI', child: Text('BSI (Bank Syariah Indonesia)')),
                      DropdownMenuItem(value: 'Bank Aceh Syariah', child: Text('Bank Aceh Syariah')),
                      DropdownMenuItem(value: 'BRI', child: Text('BRI')),
                      DropdownMenuItem(value: 'BCA', child: Text('BCA')),
                      DropdownMenuItem(value: 'Mandiri', child: Text('Bank Mandiri')),
                      DropdownMenuItem(value: 'OVO', child: Text('OVO')),
                      DropdownMenuItem(value: 'GoPay', child: Text('GoPay')),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => selectedBank = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: accNumCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Nomor Rekening / No. HP E-Wallet',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: accNameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nama Pemilik Rekening',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Nominal Penarikan (Rp)',
                      prefixText: 'Rp ',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: (submitting || _balance < 10000)
                          ? null
                          : () async {
                              final amt = int.tryParse(amountCtrl.text.trim()) ?? 0;
                              if (amt < 10000 || amt > _balance) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Nominal minimal Rp 10.000 dan tidak melebihi saldo.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              if (accNumCtrl.text.trim().isEmpty ||
                                  accNameCtrl.text.trim().isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Lengkapi nomor rekening & nama pemilik.'),
                                  ),
                                );
                                return;
                              }
                              setSheetState(() => submitting = true);
                              try {
                                await CustomerApiService()
                                    .requestCustomerWithdrawal(
                                  amount: amt,
                                  bankName: selectedBank,
                                  accountNumber: accNumCtrl.text.trim(),
                                  accountHolder: accNameCtrl.text.trim(),
                                );
                                if (!sheetCtx.mounted || !mounted) return;
                                Navigator.pop(sheetCtx);
                                await _loadWallet();
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Pengajuan tarik saldo berhasil dikirim ke Admin.',
                                    ),
                                  ),
                                );
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setSheetState(() => submitting = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal tarik saldo: $e'),
                                  ),
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6B48FC),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        submitting ? 'Memproses...' : 'Ajukan Tarik Saldo',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  (String, Color, Color) _withdrawalStatusStyle(String status) {
    switch (status.toUpperCase()) {
      case 'APPROVED':
        return ('Berhasil', const Color(0xFFDCFCE7), const Color(0xFF15803D));
      case 'REJECTED':
        return ('Ditolak', const Color(0xFFFEE2E2), const Color(0xFFB91C1C));
      default:
        return ('Diproses', const Color(0xFFFEF3C7), const Color(0xFFB45309));
    }
  }

  void _showWithdrawalDetailSheet(Map<String, dynamic> tx) {
    final status = (tx['withdrawal_status'] ?? 'PENDING').toString().toUpperCase();
    final (statusLabel, badgeBg, badgeFg) = _withdrawalStatusStyle(status);
    final amt = (tx['amount'] as num?)?.toInt() ?? 0;
    final bank = (tx['bank_name'] ?? '').toString();
    final acc = (tx['bank_account_number'] ?? '').toString();
    final created = (tx['created_at'] ?? '').toString();
    final processed = (tx['processed_at'] ?? '').toString();
    final notes = (tx['admin_notes'] ?? '').toString();
    final proofUrl = (tx['transfer_proof_url'] ?? '').toString().trim();

    String fmtDate(String raw) =>
        raw.length >= 16 ? raw.substring(0, 16).replaceFirst('T', ' • ') : raw;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.of(ctx).padding.bottom + 20,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2DCFE),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Detail Penarikan Saldo',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    statusLabel,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: badgeFg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F8FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEFEAFF)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _formatRp(amt),
                    style: GoogleFonts.poppins(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  if (bank.isNotEmpty || acc.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Tujuan: $bank${acc.isNotEmpty ? ' • $acc' : ''}',
                      style: GoogleFonts.roboto(
                        fontSize: 12.5,
                        color: const Color(0xFF5A527A),
                      ),
                    ),
                  ],
                  if (created.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Diajukan: ${fmtDate(created)}',
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                  if (processed.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Dikonfirmasi: ${fmtDate(processed)}',
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ],
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Catatan admin: $notes',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        color: const Color(0xFF3E3859),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (proofUrl.isNotEmpty &&
                (proofUrl.startsWith('http://') ||
                    proofUrl.startsWith('https://'))) ...[
              const SizedBox(height: 12),
              Text(
                'Bukti Transfer',
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF17152B),
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  proofUrl,
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Text(
                    proofUrl,
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6B48FC),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('Tutup'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _transactions.where((tx) {
      final amt = (tx['amount'] as num?)?.toInt() ?? 0;
      if (_activeFilter == 'Masuk') return amt >= 0;
      if (_activeFilter == 'Keluar') return amt < 0;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF9F8FF),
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
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(28),
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 63,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: 16,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onBack ??
                            () => Navigator.of(context).maybePop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Image.asset(
                        AppAssets.logoWhite,
                        width: 95,
                        height: 63,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadWallet,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.dark,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.dark.withValues(alpha: 0.22),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Saldo Aktif RideOn',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.roboto(
                                  fontSize: 12.5,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'QRIS & Refund',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _formatRp(_balance),
                          style: GoogleFonts.poppins(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                key: const ValueKey('btn_dompet_topup'),
                                onPressed: _showTopUpQrisSheet,
                                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                                label: const Text(
                                  'Top Up QRIS',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF6B48FC),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('btn_dompet_withdraw'),
                                onPressed: _showWithdrawSheet,
                                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                                label: const Text(
                                  'Tarik Saldo',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.35),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F0FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2DCFE)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_user_rounded,
                          color: Color(0xFF6B48FC),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Dana refund pembatalan QRIS otomatis masuk ke Dompet ini. Fitur bayar 1-klik pakai saldo segera hadir.',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              color: const Color(0xFF3E3859),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Riwayat Transaksi',
                          style: GoogleFonts.poppins(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                      if (filtered.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF2EFFF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${filtered.length} transaksi',
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF6B48FC),
                            ),
                          ),
                        ),
                      Material(
                        color: const Color(0xFFF2EFFF),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: _isLoading ? null : _loadWallet,
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.all(7),
                            child: _isLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF6B48FC),
                                    ),
                                  )
                                : const Icon(
                                    Icons.refresh_rounded,
                                    size: 16,
                                    color: Color(0xFF6B48FC),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2EFFF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFDDD5FE),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        ('Semua', Icons.receipt_long_rounded),
                        ('Masuk', Icons.arrow_downward_rounded),
                        ('Keluar', Icons.arrow_upward_rounded),
                      ].map((item) {
                        final label = item.$1;
                        final icon = item.$2;
                        final sel = _activeFilter == label;
                        return Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _activeFilter = label),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: sel
                                    ? const Color(0xFF6B48FC)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: sel
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFF6B48FC)
                                              .withValues(alpha: 0.28),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    icon,
                                    size: 14,
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF5A527A),
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.poppins(
                                        fontSize: 12,
                                        fontWeight: sel
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: sel
                                            ? Colors.white
                                            : const Color(0xFF5A527A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_isLoading && _transactions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: CircularProgressIndicator(color: Color(0xFF6B48FC)),
                      ),
                    )
                  else if (filtered.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE7E2FF)),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 36,
                            color: Color(0xFFB5A5FE),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Belum ada transaksi dompet',
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Top up QRIS dan pengembalian dana (refund) akan tampil di sini.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.roboto(
                              fontSize: 11.5,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...filtered.map((tx) {
                      final amt = (tx['amount'] as num?)?.toInt() ?? 0;
                      final isNeg = amt < 0;
                      final wdStatus = (tx['withdrawal_status'] ?? '')
                          .toString()
                          .toUpperCase();
                      final isWithdrawalDebit = isNeg && wdStatus.isNotEmpty;
                      final desc = (tx['description'] ?? tx['tx_type'] ?? 'Transaksi').toString();
                      final displayDesc = isWithdrawalDebit && wdStatus == 'APPROVED'
                          ? desc.replaceFirst('Pengajuan Tarik Saldo', 'Tarik Saldo Berhasil')
                          : isWithdrawalDebit && wdStatus == 'REJECTED'
                              ? desc.replaceFirst('Pengajuan Tarik Saldo', 'Tarik Saldo Ditolak')
                              : desc;
                      final created = (tx['created_at'] ?? '').toString();
                      final shortDate = created.length >= 16
                          ? created.substring(0, 16).replaceFirst('T', ' • ')
                          : created;
                      final badgeStyle = isWithdrawalDebit
                          ? _withdrawalStatusStyle(wdStatus)
                          : null;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEFEAFF)),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: isWithdrawalDebit
                                ? () => _showWithdrawalDetailSheet(tx)
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: isNeg
                                          ? const Color(0xFFFEE2E2)
                                          : const Color(0xFFDCFCE7),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      isNeg
                                          ? Icons.arrow_upward_rounded
                                          : Icons.arrow_downward_rounded,
                                      color: isNeg
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF16A34A),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          displayDesc,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF17152B),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            if (shortDate.isNotEmpty)
                                              Text(
                                                shortDate,
                                                style: GoogleFonts.roboto(
                                                  fontSize: 11,
                                                  color: const Color(0xFF6B6680),
                                                ),
                                              ),
                                            if (badgeStyle != null)
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: badgeStyle.$2,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  badgeStyle.$1,
                                                  style: GoogleFonts.poppins(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: badgeStyle.$3,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${isNeg ? '' : '+'}${_formatRp(amt)}',
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isNeg
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF16A34A),
                                    ),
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
            ),
          ),
        ],
      ),
    );
  }
}
