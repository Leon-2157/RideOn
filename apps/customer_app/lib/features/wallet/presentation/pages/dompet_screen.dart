import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';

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
              MediaQuery.of(ctx).viewInsets.bottom + 24,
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
                        'Top Up Saldo via QRIS',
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
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const ValueKey('btn_customer_generate_qris'),
                      onPressed: creating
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
                                );
                                if (!sheetCtx.mounted || !mounted) return;
                                Navigator.pop(sheetCtx);
                                _showQrisDialog(qris);
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setSheetState(() => creating = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal membuat QRIS Top Up: $e'),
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
                          : const Icon(Icons.qr_code_2_rounded),
                      label: Text(
                        creating ? 'Membuat QRIS...' : 'Buat Kode QRIS',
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
              'Top Up QRIS Dinamis',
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
                  Text('Kode Unik: +${currentQris.uniqueCode}'),
                  const SizedBox(height: 6),
                  Text(
                    'Total Transfer Tepat: ${_formatRp(currentQris.payableAmount)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Color(0xFF6B48FC),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Status: ${currentQris.status}'),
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
              MediaQuery.of(ctx).viewInsets.bottom + 24,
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
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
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
                      onPressed: submitting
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
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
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
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: widget.onBack,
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Dompet RideOn',
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _loadWallet,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: Color(0xFF17152B),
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
                            Text(
                              'Saldo Aktif RideOn',
                              style: GoogleFonts.roboto(
                                fontSize: 12.5,
                                color: Colors.white.withValues(alpha: 0.78),
                              ),
                            ),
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Riwayat Transaksi',
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      Row(
                        children: ['Semua', 'Masuk', 'Keluar'].map((f) {
                          final sel = _activeFilter == f;
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              label: Text(
                                f,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: sel ? Colors.white : const Color(0xFF17152B),
                                ),
                              ),
                              selected: sel,
                              selectedColor: const Color(0xFF6B48FC),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setState(() => _activeFilter = f),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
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
                      final desc = (tx['description'] ?? tx['tx_type'] ?? 'Transaksi').toString();
                      final created = (tx['created_at'] ?? '').toString();
                      final shortDate = created.length >= 16
                          ? created.substring(0, 16).replaceFirst('T', ' • ')
                          : created;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEFEAFF)),
                        ),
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
                                    desc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.poppins(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF17152B),
                                    ),
                                  ),
                                  if (shortDate.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      shortDate,
                                      style: GoogleFonts.roboto(
                                        fontSize: 11,
                                        color: const Color(0xFF6B6680),
                                      ),
                                    ),
                                  ],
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
